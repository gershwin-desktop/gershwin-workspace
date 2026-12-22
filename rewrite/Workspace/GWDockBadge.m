/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockBadge.h"
#import "GWImageDrawing.h"
#import <GWPlatform/GWPlatform.h>

@interface GWDockBadgePanel : NSPanel
@end

@implementation GWDockBadgePanel

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

@end

@interface GWDockBadgeView : NSView
@property (nonatomic, strong) NSImage *image;
@end

@implementation GWDockBadgeView

- (BOOL)isOpaque
{
  return NO;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor clearColor] set];
  NSRectFill(dirty);
  GWDrawImage(_image, [self bounds], NSMakeRect(0, 0, [_image size].width, [_image size].height),
              NSCompositeSourceOver, 1.0);
}

@end

@implementation GWDockBadge {
  GWDockBadgePanel *_panel;
  GWDockBadgeView *_view;
}

- (void)makePanel
{
  _panel = [[GWDockBadgePanel alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  [_panel setReleasedWhenClosed:NO];
  [_panel setTitle:@"DockBadge"];
  [_panel setHidesOnDeactivate:NO];
  [_panel setOpaque:NO];
  [_panel setHasShadow:NO];
  [_panel setBackgroundColor:[NSColor clearColor]];
  [_panel setLevel:NSDockWindowLevel];
  _view = [[GWDockBadgeView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
  [_panel setContentView:_view];
}

- (void)showImage:(NSImage *)image inRect:(NSRect)rect
{
  if (_panel == nil) {
    [self makePanel];
  }
  NSRect frame = NSIntegralRect(rect);
  BOOL moved = !NSEqualRects(frame, [_panel frame]);
  if (moved) {
    [_panel setFrame:frame display:NO];
  }
  if (moved || image != _view.image || ![_panel isVisible]) {
    _view.image = image;
    [_view setNeedsDisplay:YES];
  }
  if (![_panel isVisible]) {
    GWWindowServer *server = [GWWindowServer sharedServer];
    [_panel orderFront:nil];
    GWWindowID xid = [server windowIDForWindow:_panel];
    if (xid != 0) {
      [server setType:GWWindowTypeDock forWindow:xid];
      [server setShapeRects:@[ [NSValue valueWithRect:NSMakeRect(0, 0, 4096, 4096)] ]
                  forWindow:xid];
    }
  }
}

- (void)hide
{
  [_panel orderOut:nil];
}

- (void)dealloc
{
  [_panel orderOut:nil];
}

@end
