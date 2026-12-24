/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockLabel.h"
#import "GWInteractionRules.h"
#import <GWPlatform/GWPlatform.h>

static const CGFloat Border = 4;
static const CGFloat Arrow = 6;
static const CGFloat BoxHeight = 20;
static const CGFloat TextPad = 8;

@interface GWDockLabelPanel : NSPanel
@end

@implementation GWDockLabelPanel

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

@end

@interface GWDockLabelView : NSView
@property (nonatomic, copy) NSString *text;
/* The box in the view, the tile's side and the arrow's place along it. */
@property (nonatomic) NSRect box;
@property (nonatomic) GWScreenEdge edge;
@property (nonatomic) CGFloat tip;
@end

@implementation GWDockLabelView

- (BOOL)isOpaque
{
  return NO;
}

- (NSView *)hitTest:(NSPoint)point
{
  return nil;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor clearColor] set];
  NSRectFill(dirty);
  NSRect box = _box;
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:box xRadius:6 yRadius:6];
  /* The arrow points from the box's tile side at the tile. */
  NSBezierPath *arrow = [NSBezierPath bezierPath];
  switch (_edge) {
    case GWScreenEdgeBottom:
      [arrow moveToPoint:NSMakePoint(_tip - Arrow, NSMinY(box))];
      [arrow lineToPoint:NSMakePoint(_tip, NSMinY(box) - Arrow)];
      [arrow lineToPoint:NSMakePoint(_tip + Arrow, NSMinY(box))];
      break;
    case GWScreenEdgeTop:
      [arrow moveToPoint:NSMakePoint(_tip - Arrow, NSMaxY(box))];
      [arrow lineToPoint:NSMakePoint(_tip, NSMaxY(box) + Arrow)];
      [arrow lineToPoint:NSMakePoint(_tip + Arrow, NSMaxY(box))];
      break;
    case GWScreenEdgeLeft:
      [arrow moveToPoint:NSMakePoint(NSMinX(box), _tip - Arrow)];
      [arrow lineToPoint:NSMakePoint(NSMinX(box) - Arrow, _tip)];
      [arrow lineToPoint:NSMakePoint(NSMinX(box), _tip + Arrow)];
      break;
    case GWScreenEdgeRight:
      [arrow moveToPoint:NSMakePoint(NSMaxX(box), _tip - Arrow)];
      [arrow lineToPoint:NSMakePoint(NSMaxX(box) + Arrow, _tip)];
      [arrow lineToPoint:NSMakePoint(NSMaxX(box), _tip + Arrow)];
      break;
  }
  [arrow closePath];
  [[NSColor colorWithCalibratedWhite:0.12 alpha:0.88] set];
  [path fill];
  [arrow fill];
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont systemFontOfSize:12],
    NSForegroundColorAttributeName : [NSColor whiteColor]
  };
  NSSize size = [_text sizeWithAttributes:attributes];
  [_text drawAtPoint:NSMakePoint(NSMidX(box) - size.width / 2, NSMidY(box) - size.height / 2)
      withAttributes:attributes];
}

@end

@implementation GWDockLabel {
  GWDockLabelPanel *_panel;
  GWDockLabelView *_view;
}

- (BOOL)visible
{
  return [_panel isVisible];
}

- (void)makePanel
{
  _panel = [[GWDockLabelPanel alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  [_panel setReleasedWhenClosed:NO];
  [_panel setHidesOnDeactivate:NO];
  [_panel setOpaque:NO];
  [_panel setHasShadow:NO];
  [_panel setBackgroundColor:[NSColor clearColor]];
  [_panel setIgnoresMouseEvents:YES];
  [_panel setLevel:NSPopUpMenuWindowLevel];
  /* Left out of the window manager's care before it is first shown: a
   * managed window got a drop shadow around its whole rectangle, clear
   * border included, on some maps (S-PLAT-313).  The attribute stays with
   * the window when it is hidden, moved and shown again. */
  GWWindowServer *server = [GWWindowServer sharedServer];
  [server setType:GWWindowTypeOverlay forWindow:[server windowIDForWindow:_panel]];
  _view = [[GWDockLabelView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
  [_panel setContentView:_view];
}

- (void)showText:(NSString *)text forTile:(NSRect)tile edge:(GWScreenEdge)edge screen:(NSRect)screen
{
  if (_panel == nil) {
    [self makePanel];
  }
  /* The label is laid out in points, the toolkit's screen divided by the
   * window's scale, and its frame is device pixels (S-PLAT-206). */
  CGFloat scale = [_panel userSpaceScaleFactor];
  tile = GWScaledRect(tile, 1 / scale);
  screen = GWScaledRect(screen, 1 / scale);
  NSSize textSize =
      [text sizeWithAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:12] }];
  NSSize size = NSMakeSize(ceil(textSize.width) + 2 * TextPad, BoxHeight);
  /* The window keeps room for the arrow and a clear border on every side,
   * and stays on the screen with them. */
  CGFloat margin = Border + Arrow;
  NSRect box = GWDockLabelBox(tile, size, edge, NSInsetRect(screen, margin, margin), Arrow + 2);
  NSRect frame = NSIntegralRect(NSInsetRect(box, -margin, -margin));
  BOOL along = edge == GWScreenEdgeBottom || edge == GWScreenEdgeTop;
  CGFloat tip = along ? NSMidX(tile) - NSMinX(frame) : NSMidY(tile) - NSMinY(frame);
  CGFloat low = along ? margin + Arrow + 4 : margin + Arrow;
  CGFloat high = (along ? NSWidth(frame) : NSHeight(frame)) - low;
  _view.text = text;
  _view.edge = edge;
  _view.box = NSOffsetRect(box, -NSMinX(frame), -NSMinY(frame));
  _view.tip = MIN(MAX(tip, low), high);
  NSRect pixels = NSIntegralRect(GWScaledRect(frame, scale));
  if (!NSEqualRects(pixels, [_panel frame])) {
    [_panel setFrame:pixels display:NO];
  }
  [_view setNeedsDisplay:YES];
  if (![_panel isVisible]) {
    [_panel orderFront:nil];
  }
}

- (void)hide
{
  [_panel orderOut:nil];
}

@end
