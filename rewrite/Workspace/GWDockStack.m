/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockStack.h"
#import "GWDragEscape.h"
#import "GWLayoutHost.h"
#import "GWLocalization.h"
#import "GWOpenAnimation.h"
#import "GWOperations.h"
#import <GNUstepGUI/GSDisplayServer.h>
#import <GWCore/GWCore.h>

static const NSUInteger FanLimit = 15;
static const NSUInteger ListLimit = 60;
static const NSUInteger AutomaticFanLimit = 12;
/* Cells in points: a fan row, a grid cell and the icons in them; a fan
 * name stands in a pill left of its icon. */
static const CGFloat FanRow = 56;
static const CGFloat FanIcon = 48;
static const CGFloat FanMargin = 6;
static const CGFloat FanEdge = 4;
static const CGFloat FanGap = 7;
static const CGFloat PillPad = 8;
static const CGFloat PillHeight = 20;
static const CGFloat PillWidest = 220;
static const CGFloat GridCellWidth = 92;
static const CGFloat GridCellHeight = 84;
static const CGFloat GridIcon = 48;
static const CGFloat Margin = 10;
static const CGFloat FooterHeight = 28;
static const CGFloat DragThreshold = 4;
/* How often, and how long, holding the pointer is tried while the window
 * manager has not mapped the window yet: two seconds in all. */
static const NSTimeInterval HoldRetryDelay = 0.05;
static const NSUInteger HoldTries = 40;

GWDockStackView GWDockStackResolvedView(GWDockStackView view, NSUInteger count, GWScreenEdge edge)
{
  BOOL bottom = edge == GWScreenEdgeBottom;
  switch (view) {
    case GWDockStackFan:
      /* Beside a Dock on a side a fan would run off the screen. */
      return bottom ? GWDockStackFan : GWDockStackGrid;
    case GWDockStackGrid:
    case GWDockStackList:
      return view;
    default:
      return bottom && count <= AutomaticFanLimit ? GWDockStackFan : GWDockStackGrid;
  }
}

NSUInteger GWDockStackLimit(GWDockStackView view)
{
  switch (view) {
    case GWDockStackFan:
      return FanLimit;
    case GWDockStackList:
      /* A menu longer than the screen cannot scroll. */
      return ListLimit;
    default:
      return NSUIntegerMax;
  }
}

NSArray *GWDockStackItems(NSString *folder, GWDockStackSort sort)
{
  /* The model applies the hidden-file rules of folder windows. */
  return GWDockStackSortedItems([[GWFolderModel modelForPath:folder] items] ?: @[], sort);
}

const NSUInteger GWDockStackPileCount = 3;

/* The pile is drawn at this size, the icons a little smaller. */
static const CGFloat PileSide = 128;
static const CGFloat PileIcon = 100;
/* How far and how much each icon below the top one is moved and turned. */
static const CGFloat PileRise = 7;
static const CGFloat PileTurn = 5;

NSImage *GWDockStackPicture(NSArray *icons)
{
  NSUInteger count = MIN([icons count], GWDockStackPileCount);
  if (count == 0) {
    return nil;
  }
  NSImage *picture = [[NSImage alloc] initWithSize:NSMakeSize(PileSide, PileSide)];
  [picture lockFocus];
  /* The last one first, so the first item lies on top. */
  for (NSUInteger i = count; i-- > 0;) {
    NSImage *icon = [icons objectAtIndex:i];
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    [context saveGraphicsState];
    NSAffineTransform *turn = [NSAffineTransform transform];
    [turn translateXBy:PileSide / 2 yBy:PileIcon / 2 + 2];
    [turn rotateByDegrees:(i % 2 == 0 ? 1 : -1) * PileTurn * i];
    [turn concat];
    [icon drawInRect:NSMakeRect(-PileIcon / 2, -PileIcon / 2 + PileRise * i, PileIcon, PileIcon)
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:1.0];
    [context restoreGraphicsState];
  }
  [picture unlockFocus];
  return picture;
}

NSArray *GWDockStackSortedItems(NSArray *items, GWDockStackSort sort)
{
  GWSortKey key;
  switch (sort) {
    case GWDockStackByDateAdded:
      /* The time an item was put in the folder is not kept by every file
       * system; its creation is the nearest date that is. */
      key = GWSortByDateCreated;
      break;
    case GWDockStackByDateModified:
      key = GWSortByDateModified;
      break;
    case GWDockStackByKind:
      key = GWSortByKind;
      break;
    default:
      key = GWSortByName;
      break;
  }
  return GWSortedItems(items, key, YES);
}

void GWDockPopUpMenu(NSMenu *menu, NSPoint point, NSView *view)
{
  NSWindow *window = [view window];
  NSPoint local = [view convertPoint:point toView:nil];
  NSEvent *current = [NSApp currentEvent];
  NSEvent *event = [NSEvent mouseEventWithType:NSRightMouseDown
                                      location:local
                                 modifierFlags:0
                                     timestamp:current != nil ? [current timestamp] : 0
                                  windowNumber:[window windowNumber]
                                       context:nil
                                   eventNumber:0
                                    clickCount:1
                                      pressure:1];
  NSMenuView *representation = [menu menuRepresentation];
  /* The toolkit's context menu opens at the pointer and its positioning
   * call shapes the menu after the whole view, so the transient menu is
   * shown, moved to the point and tracked here. */
  [menu displayTransient];
  NSWindow *menuWindow = [representation window];
  NSRect screen = [[window screen] frame];
  NSPoint corner = [window convertBaseToScreen:local];
  corner.x = MAX(NSMinX(screen), MIN(corner.x, NSMaxX(screen) - NSWidth([menuWindow frame])));
  corner.y = MAX(NSMinY(screen) + NSHeight([menuWindow frame]), MIN(corner.y, NSMaxY(screen)));
  [menuWindow setFrameTopLeftPoint:corner];
  [representation mouseDown:event];
  [menu closeTransient];
}

NSSize GWDockMenuSize(NSMenu *menu)
{
  [menu sizeToFit];
  return [[menu menuRepresentation] frame].size;
}

#pragma mark - Window and view

@interface GWDockStack ()
- (void)openPath:(NSString *)path;
- (void)openPath:(NSString *)path fromIcon:(NSRect)rect inView:(NSView *)view;
- (void)putAwayByPressAt:(NSPoint)point;
@end

/* Key while it is up, so Escape reaches it.  It holds the pointer, so every
 * press is passed on by this window: one outside it puts the stack away and
 * goes no further, so it cannot open something else or reopen the stack
 * (S-DOCK-047).  Loss of the keyboard is no sign of a press elsewhere: the
 * window manager may leave the application inactive. */
@interface GWDockStackPanel : NSPanel
@property (nonatomic, weak) GWDockStack *stack;
@end

@implementation GWDockStackPanel

- (BOOL)canBecomeKeyWindow
{
  return YES;
}

- (void)keyDown:(NSEvent *)event
{
  if ([[event characters] isEqualToString:@"\e"]) {
    [_stack close];
    return;
  }
  [super keyDown:event];
}

- (void)cancelOperation:(id)sender
{
  [_stack close];
}

- (void)sendEvent:(NSEvent *)event
{
  NSEventType type = [event type];
  if ((type == NSLeftMouseDown || type == NSRightMouseDown || type == NSOtherMouseDown) &&
      !NSPointInRect([event locationInWindow], [[self contentView] frame])) {
    /* The window holds the pointer, so the point is in its coordinates
     * wherever on the screen the press was. */
    [_stack putAwayByPressAt:[self convertBaseToScreen:[event locationInWindow]]];
    return;
  }
  [super sendEvent:event];
}

@end

/* How far right of the row at the tile the row fromTile rows above it
 * stands: the fan bends as it rises. */
static CGFloat FanShift(NSUInteger fromTile)
{
  return round(1.44 * fromTile * fromTile);
}

/* One thing a stack shows. */
static NSDictionary *Entry(NSString *path, NSString *name)
{
  return @{ @"path" : path, @"name" : name };
}

static NSDictionary *PillAttributes(BOOL highlighted)
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setLineBreakMode:NSLineBreakByTruncatingMiddle];
  return @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:12],
    NSForegroundColorAttributeName : highlighted ? [NSColor blackColor] : [NSColor whiteColor],
    NSParagraphStyleAttributeName : style
  };
}

static CGFloat PillWidth(NSString *name)
{
  return MIN(ceil([name sizeWithAttributes:PillAttributes(NO)].width) + 2 * PillPad, PillWidest);
}

/* The cells of a fan or a grid; a click opens an item, a drag carries it
 * out of the stack (S-DOCK-046). */
@interface GWDockStackCells : NSView
@property (nonatomic, weak) GWDockStack *stack;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) BOOL fan;
@property (nonatomic) NSUInteger columns;
@end

@implementation GWDockStackCells {
  NSInteger _pressed;
  NSInteger _under; /* the fan row under the pointer */
  NSPoint _pressPoint;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _under = -1;
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (NSRect)cellAtIndex:(NSUInteger)index
{
  if (_fan) {
    /* Rows from the tile upwards. */
    NSUInteger last = [_items count] - 1;
    CGFloat right = NSWidth([self bounds]) - FanShift(last) + FanShift(last - index);
    return NSMakeRect(0, index * FanRow, right, FanRow);
  }
  NSUInteger column = index % _columns, row = index / _columns;
  return NSMakeRect(Margin + column * GridCellWidth, Margin + row * GridCellHeight, GridCellWidth,
                    GridCellHeight);
}

- (NSRect)iconRectInCell:(NSRect)cell
{
  if (_fan) {
    return NSMakeRect(NSMaxX(cell) - FanIcon - FanEdge, NSMinY(cell) + (FanRow - FanIcon) / 2,
                      FanIcon, FanIcon);
  }
  return NSMakeRect(NSMidX(cell) - GridIcon / 2, NSMinY(cell) + 4, GridIcon, GridIcon);
}

/* The name in a pill, so it reads over whatever is behind; the row under
 * the pointer has a lit one. */
- (void)drawFanName:(NSString *)name besideIcon:(NSRect)icon lit:(BOOL)lit
{
  CGFloat width = PillWidth(name);
  NSRect pill =
      NSMakeRect(NSMinX(icon) - FanGap - width, NSMidY(icon) - PillHeight / 2, width, PillHeight);
  [(lit ? [NSColor colorWithCalibratedRed:72.0 / 255 green:148.0 / 255 blue:230.0 / 255 alpha:1]
        : [NSColor colorWithCalibratedWhite:0.2 alpha:1]) set];
  CGFloat radius = PillHeight / 2;
  [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:radius yRadius:radius] fill];
  NSDictionary *attributes = PillAttributes(lit);
  CGFloat line = ceil([name sizeWithAttributes:attributes].height);
  [name drawInRect:NSMakeRect(NSMinX(pill) + PillPad, NSMidY(pill) - line / 2, width - 2 * PillPad,
                              line)
      withAttributes:attributes];
}

- (void)drawRect:(NSRect)dirty
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setAlignment:NSCenterTextAlignment];
  [style setLineBreakMode:NSLineBreakByTruncatingMiddle];
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont systemFontOfSize:11],
    NSForegroundColorAttributeName : [NSColor whiteColor],
    NSParagraphStyleAttributeName : style
  };
  for (NSUInteger i = 0; i < [_items count]; i++) {
    NSRect cell = [self cellAtIndex:i];
    if (!NSIntersectsRect(cell, dirty)) {
      continue;
    }
    NSDictionary *item = [_items objectAtIndex:i];
    NSRect icon = [self iconRectInCell:cell];
    /* Not by flipping the shared picture, which other views draw too. */
    GWDrawImageUpright([[NSWorkspace sharedWorkspace] iconForFile:[item objectForKey:@"path"]],
                       icon, 1.0);
    if (_fan) {
      [self drawFanName:[item objectForKey:@"name"] besideIcon:icon lit:(NSInteger)i == _under];
    }
    else {
      [[item objectForKey:@"name"]
              drawInRect:NSMakeRect(NSMinX(cell) + 2, NSMaxY(icon) + 2, NSWidth(cell) - 4, 28)
          withAttributes:attributes];
    }
  }
}

- (void)mouseMoved:(NSEvent *)event
{
  NSInteger under = [self indexAt:[self convertPoint:[event locationInWindow] fromView:nil]];
  if (_fan && under != _under) {
    _under = under;
    [self setNeedsDisplay:YES];
  }
}

- (NSInteger)indexAt:(NSPoint)point
{
  for (NSUInteger i = 0; i < [_items count]; i++) {
    if (NSPointInRect(point, [self cellAtIndex:i])) {
      return (NSInteger)i;
    }
  }
  return -1;
}

- (void)mouseDown:(NSEvent *)event
{
  _pressPoint = [self convertPoint:[event locationInWindow] fromView:nil];
  _pressed = [self indexAt:_pressPoint];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  if (_pressed < 0 || hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) <= DragThreshold) {
    return;
  }
  NSString *path = [[_items objectAtIndex:(NSUInteger)_pressed] objectForKey:@"path"];
  _pressed = -1;
  NSPasteboard *board = [NSPasteboard pasteboardWithName:NSDragPboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:@[ path ] forType:NSFilenamesPboardType];
  NSImage *image = [[[NSWorkspace sharedWorkspace] iconForFile:path] copy];
  [image setSize:NSMakeSize(GridIcon, GridIcon)];
  GWDragImage(self, image, NSMakePoint(point.x - GridIcon / 2, point.y + GridIcon / 2), event,
              board, self);
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
}

- (void)mouseUp:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  if (_pressed >= 0 && [self indexAt:point] == _pressed) {
    [_stack openPath:[[_items objectAtIndex:(NSUInteger)_pressed] objectForKey:@"path"]
            fromIcon:[self iconRectInCell:[self cellAtIndex:(NSUInteger)_pressed]]
              inView:self];
  }
  _pressed = -1;
}

@end

#pragma mark - Stack

/* A menu sizes its rows by the image's representations, so the icon is
 * drawn into an image that only has the small one. */
static NSImage *SmallIcon(NSString *path)
{
  NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:path];
  NSImage *small = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
  [small lockFocus];
  GWDrawImageUpright(icon, NSMakeRect(0, 0, 16, 16), 1.0);
  [small unlockFocus];
  return small;
}

@implementation GWDockStack {
  __weak id<GWDockStackOwner> _owner;
  NSArray *_items;
  NSUInteger _total;
  GWScreenEdge _edge;
  NSRect _tileRect;
  /* The same in points, the toolkit's screen divided by the scale, where
   * the grid and the fan are laid out (S-PLAT-206). */
  NSRect _tilePoints;
  GWDockStackPanel *_panel;
  BOOL _closed;
  /* The panel stays up after the stack closed while an icon grows in it. */
  BOOL _lingers;
  NSUInteger _holdTries;
}

- (instancetype)initWithFolder:(NSString *)folder
                          view:(GWDockStackView)view
                          sort:(GWDockStackSort)sort
                          edge:(GWScreenEdge)edge
                      tileRect:(NSRect)tileRect
                         owner:(id<GWDockStackOwner>)owner
{
  self = [super init];
  if (self != nil) {
    _folder = [folder copy];
    _edge = edge;
    _tileRect = tileRect;
    _owner = owner;
    NSArray *items = GWDockStackItems(folder, sort);
    _total = [items count];
    _shownView = GWDockStackResolvedView(view, _total, edge);
    NSUInteger limit = GWDockStackLimit(_shownView);
    _items = _total > limit ? [items subarrayWithRange:NSMakeRange(0, limit)] : items;
  }
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [_panel orderOut:nil];
}

- (void)openPath:(NSString *)path
{
  [self openPath:path fromIcon:NSZeroRect inView:nil];
}

/* The item's icon grows from its place in the stack as with any other open
 * of a document or an application (S-PLAT-311); a folder's window has its
 * own birth instead.  The stack lets go of the pointer at once, and its
 * panel goes once the icon has grown. */
- (void)openPath:(NSString *)path fromIcon:(NSRect)rect inView:(NSView *)view
{
  id<GWDockStackOwner> owner = _owner;
  BOOL folder = NO;
  [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
  folder = folder && ![GWOperations isPackage:path];
  NSPanel *panel = _panel;
  _lingers = view != nil && !folder && !GWReducedMotion();
  [self close];
  BOOL committed = [owner stack:self openPath:path];
  if (!_lingers) {
    return;
  }
  if (GWOpenAnimationPlays(folder, committed)) {
    GWAnimateOpening([[NSWorkspace sharedWorkspace] iconForFile:path], rect, view);
    [panel performSelector:@selector(orderOut:) withObject:nil afterDelay:GWOpenAnimationDuration];
  }
  else {
    [panel orderOut:nil];
  }
}

- (void)putAwayByPressAt:(NSPoint)point
{
  id<GWDockStackOwner> owner = _owner;
  [self close];
  [owner stack:self putAwayByPressAt:point];
}

- (void)openFolderItself:(id)sender
{
  [self openPath:_folder];
}

- (void)close
{
  if (_closed) {
    return;
  }
  _closed = YES;
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(holdPointer)
                                             object:nil];
  _panel.stack = nil;
  if (_panel != nil) {
    [GSCurrentServer() releasemouse];
  }
  if (!_lingers) {
    [_panel orderOut:nil];
  }
  _panel = nil;
  [_owner stackDidClose:self];
}

/* The entries of the shown view.  A fan ends, farthest from the tile,
 * with the way into the folder, and stays on the screen. */
- (NSArray *)entriesForFan:(BOOL)fan screen:(NSRect)screen
{
  NSUInteger count = [_items count];
  if (fan) {
    CGFloat rows = floor((NSMaxY(screen) - NSMaxY(_tilePoints) - 4) / FanRow) - 1;
    count = MIN(count, (NSUInteger)MAX(rows, 1));
  }
  NSMutableArray *entries = [NSMutableArray array];
  for (GWItem *item in [_items subarrayWithRange:NSMakeRange(0, count)]) {
    [entries addObject:Entry(item.path, item.displayName)];
  }
  if (!fan) {
    return entries;
  }
  /* A fan grows from the tile: its first item is the one nearest it. */
  NSMutableArray *rows =
      [NSMutableArray arrayWithObject:Entry(_folder, [self openTitleShowing:count])];
  [rows addObjectsFromArray:[[entries reverseObjectEnumerator] allObjects]];
  return rows;
}

- (NSString *)openTitleShowing:(NSUInteger)count
{
  return _total > count
             ? [NSString stringWithFormat:GWLocalized(@"%lu More in Workspace", @"Dock stack item"),
                                          (unsigned long)(_total - count)]
             : GWLocalized(@"Open in Workspace", @"Dock stack item");
}

- (void)showFromView:(NSView *)view
{
  if (_shownView == GWDockStackList) {
    [self showMenuFromView:view];
    return;
  }
  BOOL fan = _shownView == GWDockStackFan;
  CGFloat scale = [[NSScreen mainScreen] userSpaceScaleFactor];
  NSRect screen = GWScaledRect([[NSScreen mainScreen] frame], 1 / scale);
  _tilePoints = GWScaledRect(_tileRect, 1 / scale);
  NSArray *entries = [self entriesForFan:fan screen:screen];
  NSUInteger count = [entries count];
  NSUInteger columns = MAX(1, MIN(6, (NSUInteger)ceil(sqrt((double)MAX(count, 1)))));
  CGFloat widest = 0;
  for (NSDictionary *entry in entries) {
    widest = MAX(widest, PillWidth([entry objectForKey:@"name"]));
  }
  NSSize content =
      fan ? NSMakeSize(FanMargin + widest + FanGap + FanIcon + FanEdge + FanShift(count - 1),
                       count * FanRow)
          : NSMakeSize(columns * GridCellWidth + 2 * Margin,
                       ((count + columns - 1) / columns) * GridCellHeight + 2 * Margin);
  CGFloat footer = fan ? 0 : FooterHeight;
  /* A grid taller than most of the screen scrolls, with its scroller
   * always shown (S-DOCK-046). */
  CGFloat most = floor(NSHeight(screen) * 0.7) - FooterHeight;
  BOOL scrolls = !fan && content.height > most;
  CGFloat scrollerWidth = scrolls ? [NSScroller scrollerWidth] : 0;
  NSSize size = NSMakeSize(content.width + scrollerWidth,
                           MIN(content.height, scrolls ? most : content.height) + footer);
  NSRect frame = [self frameForSize:size screen:screen];
  if (fan) {
    /* The row at the tile has its icon over the tile. */
    CGFloat x = NSMidX(_tilePoints) - (size.width - FanShift(count - 1) - FanEdge - FanIcon / 2);
    frame.origin.x = MAX(NSMinX(screen), MIN(x, NSMaxX(screen) - size.width));
  }

  /* A content rectangle has its place in device pixels and its size in
   * points. */
  NSRect contentRect =
      NSMakeRect(NSMinX(frame) * scale, NSMinY(frame) * scale, NSWidth(frame), NSHeight(frame));
  _panel = [[GWDockStackPanel alloc] initWithContentRect:contentRect
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  _panel.stack = self;
  [_panel setReleasedWhenClosed:NO];
  [_panel setTitle:[_folder lastPathComponent]];
  [_panel setHidesOnDeactivate:NO];
  /* A fan floats free only where a compositing manager draws the clear
   * parts; elsewhere they would be black. */
  BOOL clear = fan && [[GWWindowServer sharedServer] hasCompositingManager];
  [_panel setOpaque:!clear];
  [_panel setBackgroundColor:clear ? [NSColor clearColor]
                                   : [NSColor colorWithCalibratedWhite:0.2 alpha:1]];
  [_panel setLevel:NSPopUpMenuWindowLevel];

  GWDockStackCells *cells =
      [[GWDockStackCells alloc] initWithFrame:NSMakeRect(0, 0, content.width, content.height)];
  cells.stack = self;
  cells.fan = fan;
  cells.columns = columns;
  cells.items = entries;
  NSView *root = [_panel contentView];
  if (fan) {
    [root addSubview:cells];
  }
  else {
    NSScrollView *scroll = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(0, FooterHeight, size.width, size.height - FooterHeight)];
    [scroll setHasVerticalScroller:scrolls];
    [scroll setAutohidesScrollers:NO];
    [scroll setDrawsBackground:NO];
    [scroll setDocumentView:cells];
    [root addSubview:scroll];
    NSButton *open =
        [[NSButton alloc] initWithFrame:NSMakeRect(6, 2, size.width - 12, FooterHeight - 4)];
    [open setTitle:[self openTitleShowing:count]];
    [open setTarget:self];
    [open setAction:@selector(openFolderItself:)];
    [root addSubview:open];
  }
  [_panel setAcceptsMouseMovedEvents:YES];

  [NSApp activateIgnoringOtherApps:YES];
  [_panel makeKeyAndOrderFront:nil];
  [self holdPointer];
}

/* The window manager maps the window in its own time, and the X server
 * lets a window hold the pointer only once it is on the screen: right
 * after it is ordered front the hold is refused, and every press would go
 * past the stack to the window under it (S-DOCK-047).  So it is tried
 * again until it takes. */
- (void)holdPointer
{
  if (_closed) {
    return;
  }
  if ([GSCurrentServer() capturemouse:(int)[_panel windowNumber]]) {
    return;
  }
  _holdTries++;
  if (_holdTries < HoldTries) {
    [self performSelector:@selector(holdPointer) withObject:nil afterDelay:HoldRetryDelay];
  }
}

/* Beside the tile, towards the middle of the screen, and on it. */
- (NSRect)frameForSize:(NSSize)size screen:(NSRect)screen
{
  NSRect frame = NSMakeRect(0, 0, size.width, size.height);
  switch (_edge) {
    case GWScreenEdgeLeft:
      frame.origin = NSMakePoint(NSMaxX(_tilePoints) + 4, NSMidY(_tilePoints) - size.height / 2);
      break;
    case GWScreenEdgeRight:
      frame.origin =
          NSMakePoint(NSMinX(_tilePoints) - 4 - size.width, NSMidY(_tilePoints) - size.height / 2);
      break;
    default:
      frame.origin = NSMakePoint(NSMidX(_tilePoints) - size.width / 2, NSMaxY(_tilePoints) + 4);
      break;
  }
  frame.origin.x = MAX(NSMinX(screen), MIN(NSMinX(frame), NSMaxX(screen) - size.width));
  frame.origin.y = MAX(NSMinY(screen), MIN(NSMinY(frame), NSMaxY(screen) - size.height));
  return frame;
}

#pragma mark - List

- (void)fillMenu:(NSMenu *)menu withItems:(NSArray *)items
{
  for (GWItem *item in items) {
    NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:item.displayName
                                                   action:@selector(chooseEntry:)
                                            keyEquivalent:@""];
    [entry setTarget:self];
    [entry setRepresentedObject:item.path];
    [entry setImage:SmallIcon(item.path)];
    [menu addItem:entry];
    if (item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path]) {
      /* Attached after the item is in the menu, as adding an item
       * changes its action (S-DOCK-047); filled when it opens. */
      NSMenu *submenu = [[NSMenu alloc] initWithTitle:item.displayName];
      [submenu setDelegate:(id<NSMenuDelegate>)self];
      [menu setSubmenu:submenu forItem:entry];
    }
  }
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
  NSString *folder = nil;
  for (NSMenuItem *entry in [[menu supermenu] itemArray]) {
    if ([entry submenu] == menu) {
      folder = [entry representedObject];
    }
  }
  if (folder == nil || [menu numberOfItems] > 0) {
    return;
  }
  NSArray *items = GWDockStackItems(folder, GWDockStackByName);
  if ([items count] > ListLimit) {
    items = [items subarrayWithRange:NSMakeRange(0, ListLimit)];
  }
  [self fillMenu:menu withItems:items];
  NSMenuItem *open =
      [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Open in Workspace", @"Dock stack item")
                                 action:@selector(chooseEntry:)
                          keyEquivalent:@""];
  [open setTarget:self];
  [open setRepresentedObject:folder];
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  [menu addItem:open];
}

- (void)chooseEntry:(NSMenuItem *)sender
{
  [self openPath:[sender representedObject]];
}

/* The menu runs until it is done; the next click is then the user's own,
 * not a put-away of a stack that is gone (S-DOCK-047). */
- (void)showMenuFromView:(NSView *)view
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:[_folder lastPathComponent]];
  [menu setAutoenablesItems:NO];
  [self fillMenu:menu withItems:_items];
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  NSMenuItem *open =
      [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Open in Workspace", @"Dock stack item")
                                 action:@selector(openFolderItself:)
                          keyEquivalent:@""];
  [open setTarget:self];
  [menu addItem:open];
  NSRect local = [view convertRect:[[view window] convertRectFromScreen:_tileRect] fromView:nil];
  /* The top left corner goes at the point, so the menu is moved by its
   * own size to stand beside the tile without covering it. */
  NSSize size = GWDockMenuSize(menu);
  NSPoint at;
  switch (_edge) {
    case GWScreenEdgeLeft:
      at = NSMakePoint(NSMaxX(local) + 4, NSMaxY(local));
      break;
    case GWScreenEdgeRight:
      at = NSMakePoint(NSMinX(local) - 4 - size.width, NSMaxY(local));
      break;
    default:
      at = NSMakePoint(NSMinX(local), NSMaxY(local) + 4 + size.height);
      break;
  }
  GWDockPopUpMenu(menu, at, view);
  [self close];
}

@end
