/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockStack.h"
#import "GWLayoutHost.h"
#import "GWOperations.h"
#import <GNUstepGUI/GSDisplayServer.h>
#import <GWCore/GWCore.h>

static const NSUInteger FanLimit = 15;
static const NSUInteger ListLimit = 60;
static const NSUInteger AutomaticFanLimit = 12;
/* Cells in points: a fan row, a grid cell and the icons in them. */
static const CGFloat FanRow = 46;
static const CGFloat FanIcon = 40;
static const CGFloat FanWidth = 280;
static const CGFloat GridCellWidth = 92;
static const CGFloat GridCellHeight = 84;
static const CGFloat GridIcon = 48;
static const CGFloat Margin = 10;
static const CGFloat FooterHeight = 28;
static const CGFloat DragThreshold = 4;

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
  /* The model applies the hidden-file rules of folder windows. */
  NSArray *items = [[GWFolderModel modelForPath:folder] items];
  return GWSortedItems(items ?: @[], key, YES);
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
    [_stack close];
    return;
  }
  [super sendEvent:event];
}

@end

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
  NSPoint _pressPoint;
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
    /* Rows from the tile upwards, bending away from the edge as they
     * rise. */
    NSUInteger fromTile = [_items count] - 1 - index;
    CGFloat shift = round(fromTile * fromTile * 0.6);
    return NSMakeRect(0, index * FanRow, NSWidth([self bounds]) - shift, FanRow);
  }
  NSUInteger column = index % _columns, row = index / _columns;
  return NSMakeRect(Margin + column * GridCellWidth, Margin + row * GridCellHeight, GridCellWidth,
                    GridCellHeight);
}

- (NSRect)iconRectInCell:(NSRect)cell
{
  if (_fan) {
    return NSMakeRect(NSMaxX(cell) - FanIcon - 6, NSMinY(cell) + (FanRow - FanIcon) / 2, FanIcon,
                      FanIcon);
  }
  return NSMakeRect(NSMidX(cell) - GridIcon / 2, NSMinY(cell) + 4, GridIcon, GridIcon);
}

- (void)drawRect:(NSRect)dirty
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setAlignment:_fan ? NSRightTextAlignment : NSCenterTextAlignment];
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
    GWItem *item = [_items objectAtIndex:i];
    NSRect icon = [self iconRectInCell:cell];
    /* Not by flipping the shared picture, which other views draw too. */
    GWDrawImageUpright([[NSWorkspace sharedWorkspace] iconForFile:item.path], icon, 1.0);
    NSRect label =
        _fan ? NSMakeRect(NSMinX(cell) + 4, NSMidY(cell) - 8, NSMinX(icon) - NSMinX(cell) - 12, 16)
             : NSMakeRect(NSMinX(cell) + 2, NSMaxY(icon) + 2, NSWidth(cell) - 4, 28);
    if (_fan) {
      /* The name in a dark box, so it reads over whatever is behind. */
      NSSize size = [item.displayName sizeWithAttributes:attributes];
      CGFloat width = MIN(size.width + 12, NSWidth(label));
      NSRect box = NSMakeRect(NSMaxX(label) - width, NSMinY(label) - 1, width, 18);
      [[NSColor colorWithCalibratedWhite:0.1 alpha:0.8] set];
      [[NSBezierPath bezierPathWithRoundedRect:box xRadius:9 yRadius:9] fill];
      label = NSInsetRect(box, 6, 1);
    }
    [item.displayName drawInRect:label withAttributes:attributes];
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
  GWItem *item = [_items objectAtIndex:(NSUInteger)_pressed];
  _pressed = -1;
  NSPasteboard *board = [NSPasteboard pasteboardWithName:NSDragPboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:@[ item.path ] forType:NSFilenamesPboardType];
  NSImage *image = [[[NSWorkspace sharedWorkspace] iconForFile:item.path] copy];
  [image setSize:NSMakeSize(GridIcon, GridIcon)];
  [self dragImage:image
               at:NSMakePoint(point.x - GridIcon / 2, point.y + GridIcon / 2)
           offset:NSZeroSize
            event:event
       pasteboard:board
           source:self
        slideBack:YES];
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
}

- (void)mouseUp:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  if (_pressed >= 0 && [self indexAt:point] == _pressed) {
    [_stack openPath:[[_items objectAtIndex:(NSUInteger)_pressed] path]];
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
  [icon drawInRect:NSMakeRect(0, 0, 16, 16)
          fromRect:NSZeroRect
         operation:NSCompositeSourceOver
          fraction:1.0];
  [small unlockFocus];
  return small;
}

@implementation GWDockStack {
  __weak id<GWDockStackOwner> _owner;
  NSArray *_items;
  NSUInteger _total;
  GWScreenEdge _edge;
  NSRect _tileRect;
  GWDockStackPanel *_panel;
  BOOL _closed;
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
  id<GWDockStackOwner> owner = _owner;
  [self close];
  [owner stack:self openPath:path];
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
  _panel.stack = nil;
  if (_panel != nil) {
    [GSCurrentServer() releasemouse];
  }
  [_panel orderOut:nil];
  [_owner stackDidClose:self];
}

- (void)showFromView:(NSView *)view
{
  if (_shownView == GWDockStackList) {
    [self showMenuFromView:view];
    return;
  }
  BOOL fan = _shownView == GWDockStackFan;
  NSUInteger count = [_items count];
  NSRect screen = [[NSScreen mainScreen] frame];
  NSUInteger columns = MAX(1, MIN(6, (NSUInteger)ceil(sqrt((double)MAX(count, 1)))));
  NSSize content =
      fan ? NSMakeSize(FanWidth, MAX(count, 1) * FanRow)
          : NSMakeSize(columns * GridCellWidth + 2 * Margin,
                       ((count + columns - 1) / columns) * GridCellHeight + 2 * Margin);
  /* A grid taller than most of the screen scrolls, with its scroller
   * always shown (S-DOCK-046). */
  CGFloat most = floor(NSHeight(screen) * 0.7) - FooterHeight;
  BOOL scrolls = !fan && content.height > most;
  CGFloat scrollerWidth = scrolls ? [NSScroller scrollerWidth] : 0;
  NSSize size = NSMakeSize(content.width + scrollerWidth,
                           MIN(content.height, scrolls ? most : content.height) + FooterHeight);

  _panel = [[GWDockStackPanel alloc] initWithContentRect:[self frameForSize:size screen:screen]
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
  /* A fan grows from the tile: its first item is the one nearest it. */
  cells.items = fan ? [[_items reverseObjectEnumerator] allObjects] : _items;
  NSView *root = [_panel contentView];
  NSRect area = NSMakeRect(0, fan ? 0 : FooterHeight, size.width, size.height - FooterHeight);
  if (fan) {
    area.origin.y = 0;
    [cells setFrameOrigin:NSMakePoint(0, 0)];
    [root addSubview:cells];
  }
  else {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:area];
    [scroll setHasVerticalScroller:scrolls];
    [scroll setAutohidesScrollers:NO];
    [scroll setDrawsBackground:NO];
    [scroll setDocumentView:cells];
    [root addSubview:scroll];
  }
  NSString *title = _total > [_items count]
                        ? [NSString stringWithFormat:@"%lu More in Workspace",
                                                     (unsigned long)(_total - [_items count])]
                        : @"Open in Workspace";
  NSButton *open = [[NSButton alloc]
      initWithFrame:NSMakeRect(fan ? FanWidth - 160 : 6, fan ? size.height - FooterHeight + 2 : 2,
                               fan ? 154 : size.width - 12, FooterHeight - 4)];
  [open setTitle:title];
  [open setTarget:self];
  [open setAction:@selector(openFolderItself:)];
  [root addSubview:open];

  [NSApp activateIgnoringOtherApps:YES];
  [_panel makeKeyAndOrderFront:nil];
  [GSCurrentServer() capturemouse:(int)[_panel windowNumber]];
}

/* Beside the tile, towards the middle of the screen, and on it. */
- (NSRect)frameForSize:(NSSize)size screen:(NSRect)screen
{
  NSRect frame = NSMakeRect(0, 0, size.width, size.height);
  switch (_edge) {
    case GWScreenEdgeLeft:
      frame.origin = NSMakePoint(NSMaxX(_tileRect) + 4, NSMidY(_tileRect) - size.height / 2);
      break;
    case GWScreenEdgeRight:
      frame.origin =
          NSMakePoint(NSMinX(_tileRect) - 4 - size.width, NSMidY(_tileRect) - size.height / 2);
      break;
    default:
      frame.origin = NSMakePoint(_shownView == GWDockStackFan ? NSMaxX(_tileRect) - size.width
                                                              : NSMidX(_tileRect) - size.width / 2,
                                 NSMaxY(_tileRect) + 4);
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
  NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"Open in Workspace"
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
  NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"Open in Workspace"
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
