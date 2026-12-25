/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLookInsidePanel.h"
#import "GWLauncher.h"
#import "GWLayoutHost.h"
#import "GWLookInsidePreview.h"
#import "GWViewerEffects.h"
#import "GWViewerWindowRules.h"
#import "GWWindowPlace.h"
#import <GWPlatform/GWPlatform.h>

static NSString *const FrameSizeKey = @"GWLookInsideFrameSize";
static const CGFloat StripHeight = 34;

static NSFont *StripFont(void)
{
  return [NSFont systemFontOfSize:11];
}

/* The selection of one folder window or the desktop as the panel's data
 * source (S-LOOK-300). */
@interface GWCollectionPreviewSource : NSObject <GWLookInsideDataSource>
@property (nonatomic, weak) GWItemCollectionController *collection;
@property (nonatomic, copy) NSArray *paths;
@end

@implementation GWCollectionPreviewSource
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(GWLookInsidePanel *)panel
{
  return (NSInteger)[_paths count];
}

- (id)previewPanel:(GWLookInsidePanel *)panel previewItemAtIndex:(NSInteger)index
{
  return index >= 0 && index < (NSInteger)[_paths count] ? [_paths objectAtIndex:(NSUInteger)index]
                                                         : nil;
}
@end

@interface GWLookInsidePanel ()
- (BOOL)handleKey:(NSEvent *)event;
- (void)pickOverviewCellAt:(NSPoint)point;
@end

/* Takes the keys typed in the panel and draws the overview. */
@interface GWLookInsideContentView : NSView
@property (nonatomic, weak) GWLookInsidePanel *panel;
@property (nonatomic, copy) NSArray *overviewPaths; /* nil: no overview */
@end

@implementation GWLookInsideContentView

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (void)keyDown:(NSEvent *)event
{
  if (![_panel handleKey:event]) {
    [super keyDown:event];
  }
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  /* Command-O, Command-Down and Command-Return belong to the panel while
   * it is key (S-LOOK-007, S-LOOK-008). */
  if ([[self window] firstResponder] == self && [_panel handleKey:event]) {
    return YES;
  }
  return [super performKeyEquivalent:event];
}

- (NSRect)overviewArea
{
  NSRect bounds = [self bounds];
  bounds.size.height -= StripHeight;
  return bounds;
}

- (void)drawRect:(NSRect)dirty
{
  /* The window's own light background, as the old application's: a dark
   * picture, or the transparent parts of one, would vanish into a dark one. */
  [[NSColor windowBackgroundColor] set];
  NSRectFill(dirty);
  if (_overviewPaths == nil) {
    return;
  }
  NSRect area = [self overviewArea];
  NSArray *cells = GWLookInsideOverviewCells([_overviewPaths count], area.size);
  for (NSUInteger i = 0; i < [cells count]; i++) {
    NSRect cell = NSInsetRect([[cells objectAtIndex:i] rectValue], 6, 6);
    GWItem *item = [GWItem itemAtPath:[_overviewPaths objectAtIndex:i]];
    CGFloat side = MIN(NSWidth(cell), NSHeight(cell) - 16);
    GWDrawImageUpright(GWIconForItem(item, side),
                       NSMakeRect(NSMidX(cell) - side / 2, NSMinY(cell), side, side), 1.0);
    NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
    [centred setAlignment:NSCenterTextAlignment];
    [centred setLineBreakMode:NSLineBreakByTruncatingMiddle];
    [item.displayName drawInRect:NSMakeRect(NSMinX(cell), NSMaxY(cell) - 14, NSWidth(cell), 14)
                  withAttributes:@{
                    NSFontAttributeName : StripFont(),
                    NSForegroundColorAttributeName : [NSColor controlTextColor],
                    NSParagraphStyleAttributeName : centred
                  }];
  }
}

- (void)mouseDown:(NSEvent *)event
{
  if (_overviewPaths != nil) {
    [_panel pickOverviewCellAt:[self convertPoint:[event locationInWindow] fromView:nil]];
  }
}

@end

@implementation GWLookInsidePanel {
  GWCollectionPreviewSource *_source;
  GWLookInsideContentView *_content;
  NSView *_preview;
  NSString *_shownPath;
  BOOL _open;
  BOOL _fullScreen;
  NSRect _frameBeforeFullScreen;
  /* The strip (S-LOOK-007). */
  NSButton *_previous, *_next, *_all, *_full, *_openWith;
  NSTextField *_position;
}

static GWLookInsidePanel *SharedPanel;

+ (instancetype)sharedPreviewPanel
{
  if (SharedPanel == nil) {
    SharedPanel = [[GWLookInsidePanel alloc] init];
  }
  return SharedPanel;
}

+ (BOOL)sharedPreviewPanelExists
{
  return SharedPanel != nil;
}

- (instancetype)init
{
  /* Not deferred: the birth animation is asked of the window manager on
   * the window before it first maps (S-LOOK-012). */
  NSWindow *window = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, 640, 480)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  self = [super initWithWindow:window];
  if (self == nil) {
    return nil;
  }
  [window setReleasedWhenClosed:NO];
  [window setDelegate:self];
  [window setMinSize:NSMakeSize(420, 300)];
  _content = [[GWLookInsideContentView alloc] initWithFrame:[[window contentView] frame]];
  _content.panel = self;
  [window setContentView:_content];
  _source = [[GWCollectionPreviewSource alloc] init];
  _dataSource = _source;
  [self buildStrip];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(selectionChanged:)
                                               name:GWItemCollectionSelectionDidChangeNotification
                                             object:nil];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSButton *)stripButton:(NSString *)title action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
  [button setTitle:title];
  [button setFont:StripFont()];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:self];
  [button setAction:action];
  [button sizeToFit];
  [button setFrameSize:NSMakeSize(MAX(NSWidth([button frame]), 28), 22)];
  /* Clicks must not take the keys from the panel. */
  [button setRefusesFirstResponder:YES];
  [_content addSubview:button];
  return button;
}

- (void)buildStrip
{
  _previous = [self stripButton:@"<" action:@selector(showPrevious:)];
  _next = [self stripButton:@">" action:@selector(showNext:)];
  _all = [self stripButton:@"All Items" action:@selector(toggleOverview:)];
  _full = [self stripButton:@"Full Screen" action:@selector(toggleFullScreen:)];
  _openWith = [self stripButton:@"Open" action:@selector(openShownItem:)];
  _position = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 70, 18)];
  [_position setFont:StripFont()];
  [_position setEditable:NO];
  [_position setSelectable:NO];
  [_position setBordered:NO];
  [_position setDrawsBackground:NO];
  [_position setTextColor:[NSColor controlTextColor]];
  [_position setAlignment:NSCenterTextAlignment];
  [_content addSubview:_position];
}

#pragma mark - Data

- (BOOL)isOpen
{
  return _open && [[self window] isVisible];
}

- (NSInteger)itemCount
{
  return [_dataSource numberOfPreviewItemsInPreviewPanel:self];
}

- (NSString *)itemAtIndex:(NSInteger)index
{
  id item = [_dataSource previewPanel:self previewItemAtIndex:index];
  return [item isKindOfClass:[NSURL class]] ? [item path] : item;
}

- (void)reloadData
{
  NSInteger count = [self itemCount];
  if (_currentPreviewItemIndex >= count) {
    _currentPreviewItemIndex = 0;
  }
  if (_content.overviewPaths != nil) {
    NSMutableArray *paths = [NSMutableArray array];
    for (NSInteger i = 0; i < count; i++) {
      [paths addObject:[self itemAtIndex:i]];
    }
    _content.overviewPaths = paths;
  }
  [self showCurrent];
}

- (void)takeSelectionOf:(GWItemCollectionController *)collection
{
  _source.collection = collection;
  _source.paths = [[collection selectedItems] valueForKey:@"path"];
  /* The menu command with nothing selected shows the folder itself. */
  NSString *folder = [collection.owner collectionFolderPath];
  if ([_source.paths count] == 0 && folder != nil) {
    _source.paths = @[ folder ];
  }
  _dataSource = _source;
  _currentPreviewItemIndex = 0;
}

- (void)selectionChanged:(NSNotification *)note
{
  if (![self isOpen] || _dataSource != _source) {
    return;
  }
  GWItemCollectionController *collection = [note object];
  /* An empty selection keeps the last preview (S-LOOK-005). */
  if ([[collection selectedItems] count] == 0) {
    return;
  }
  [self takeSelectionOf:collection];
  [self reloadData];
}

#pragma mark - Toggle

- (void)toggleForCollection:(GWItemCollectionController *)collection
{
  switch (GWLookInsideToggleFor([self isOpen], [[collection selectedItems] count])) {
    case GWLookInsideToggleClose:
      [[self window] close];
      break;
    case GWLookInsideToggleOpen:
      [self takeSelectionOf:collection];
      [self open];
      break;
    case GWLookInsideToggleNothing:
      break;
  }
}

- (BOOL)canToggleFromMenuForCollection:(GWItemCollectionController *)collection
{
  return collection != nil;
}

- (void)toggleFromMenuForCollection:(GWItemCollectionController *)collection
{
  switch (GWLookInsideMenuToggleFor([self isOpen])) {
    case GWLookInsideToggleClose:
      [[self window] close];
      break;
    case GWLookInsideToggleOpen:
      [self takeSelectionOf:collection];
      [self open];
      break;
    case GWLookInsideToggleNothing:
      break;
  }
}

- (void)toggleForCollection:(GWItemCollectionController *)collection sender:(id)sender
{
  if ([sender isKindOfClass:[GWItemCollectionController class]]) {
    [self toggleForCollection:collection];
  }
  else {
    [self toggleFromMenuForCollection:collection];
  }
}

- (void)fullScreenForCollection:(GWItemCollectionController *)collection
{
  if ([self isOpen]) {
    [self toggleFullScreen:nil];
    return;
  }
  if ([[collection selectedItems] count] == 0) {
    return;
  }
  [self takeSelectionOf:collection];
  [self open];
  /* On the next pass, once the window manager has the window: a frame set
   * before it is mapped is replaced by the manager's placement. */
  [self performSelector:@selector(enterFullScreen) withObject:nil afterDelay:0.1];
}

- (void)enterFullScreen
{
  if ([self isOpen] && !_fullScreen) {
    [self toggleFullScreen:nil];
  }
}

- (void)open
{
  NSWindow *window = [self window];
  NSSize stored =
      NSSizeFromString([[NSUserDefaults standardUserDefaults] stringForKey:FrameSizeKey] ?: @"");
  NSRect usable = [[NSScreen mainScreen] visibleFrame];
  CGFloat scale = [window userSpaceScaleFactor];
  /* The screen is device pixels, the stored size points, as the toolkit
   * reports a content size (S-LOOK-009). */
  NSRect content = GWLookInsidePanelFrame(usable, stored, scale);
  /* The toolkit multiplies the size by the scale factor and leaves the
   * origin alone (Q-C-0203). */
  content = GWWindowPlaceScaled(content, scale);
  [window setFrame:[window frameRectForContentRect:content] display:NO];
  _open = YES;
  _fullScreen = NO;
  [self reloadData];
  /* Grown out of the icon of the item it opens on (S-LOOK-012), asked
   * before the window maps; drawn at once once mapped, as the window
   * manager zooms the live window. */
  BOOL animated = [GWViewerEffects prepareBirthOfWindow:window fromScreenRect:[self zoomRect]];
  [window makeKeyAndOrderFront:nil];
  if (animated) {
    [window display];
  }
  [window makeFirstResponder:_content];
}

/* The icon of the shown item in the window the panel follows; empty when
 * it is out of sight or gone, or that window is (S-LOOK-012). */
- (NSRect)zoomRect
{
  GWItemCollectionController *collection = _source.collection;
  return GWLookInsideIconRect(_dataSource == _source ? _shownPath : nil, collection.owner);
}

#pragma mark - Showing

- (void)showCurrent
{
  NSInteger count = [self itemCount];
  NSString *path = count > 0 ? [self itemAtIndex:_currentPreviewItemIndex] : nil;
  if (path != nil) {
    _shownPath = [path copy];
    [[self window] setTitle:[path lastPathComponent]];
  }
  [self layOut];
}

- (void)layOut
{
  NSRect bounds = [_content bounds];
  NSRect area = NSMakeRect(0, 0, NSWidth(bounds), NSHeight(bounds) - StripHeight);
  [_preview removeFromSuperview];
  _preview = nil;
  if (_content.overviewPaths == nil && _shownPath != nil) {
    _preview = [GWLookInsidePreview viewForPath:_shownPath
                                          frame:NSInsetRect(area, 12, 12)
                                          style:GWPreviewStyleFull];
    if (_preview != nil) {
      [_content addSubview:_preview];
    }
  }
  NSInteger count = [self itemCount];
  BOOL several = count > 1;
  CGFloat y = NSHeight(bounds) - StripHeight + 6;
  CGFloat x = 10;
  for (NSView *view in @[ _previous, _next ]) {
    [view setHidden:!several];
    [view setFrameOrigin:NSMakePoint(x, y)];
    x += NSWidth([view frame]) + 4;
  }
  [_position setHidden:!several];
  [_position
      setStringValue:[NSString stringWithFormat:@"%ld of %ld", (long)_currentPreviewItemIndex + 1,
                                                (long)count]];
  [_position setFrameOrigin:NSMakePoint(x, y + 3)];
  x += NSWidth([_position frame]) + 4;
  [_all setHidden:!several];
  [_all setFrameOrigin:NSMakePoint(x, y)];
  NSString *application = nil;
  // GNUstep stores through both out pointers unchecked, so type cannot be NULL.
  NSString *type = nil;
  [[NSWorkspace sharedWorkspace] getInfoForFile:_shownPath application:&application type:&type];
  [_openWith
      setTitle:[application length] > 0
                   ? [NSString stringWithFormat:@"Open with %@", [[application lastPathComponent]
                                                                     stringByDeletingPathExtension]]
                   : @"Open"];
  [_openWith sizeToFit];
  [_openWith setFrameSize:NSMakeSize(NSWidth([_openWith frame]), 22)];
  [_full setTitle:_fullScreen ? @"Exit Full Screen" : @"Full Screen"];
  [_full sizeToFit];
  [_full setFrameSize:NSMakeSize(NSWidth([_full frame]), 22)];
  CGFloat right = NSWidth(bounds) - 10;
  for (NSView *view in @[ _openWith, _full ]) {
    right -= NSWidth([view frame]);
    [view setFrameOrigin:NSMakePoint(right, y)];
    right -= 4;
  }
  [_content setNeedsDisplay:YES];
}

#pragma mark - Commands

- (void)step:(NSInteger)step
{
  _currentPreviewItemIndex = (NSInteger)GWLookInsideStep((NSUInteger)_currentPreviewItemIndex, step,
                                                         (NSUInteger)[self itemCount]);
  [self showCurrent];
}

- (void)showPrevious:(id)sender
{
  [self step:-1];
}

- (void)showNext:(id)sender
{
  [self step:1];
}

- (void)toggleOverview:(id)sender
{
  if (_content.overviewPaths != nil) {
    _content.overviewPaths = nil;
  }
  else {
    _content.overviewPaths = @[];
  }
  [self reloadData];
}

- (void)pickOverviewCellAt:(NSPoint)point
{
  NSArray *cells =
      GWLookInsideOverviewCells([_content.overviewPaths count], [_content overviewArea].size);
  for (NSUInteger i = 0; i < [cells count]; i++) {
    if (NSPointInRect(point, [[cells objectAtIndex:i] rectValue])) {
      _currentPreviewItemIndex = (NSInteger)i;
      _content.overviewPaths = nil;
      [self showCurrent];
      return;
    }
  }
  /* A gap picks nothing. */
}

- (void)toggleFullScreen:(id)sender
{
  NSWindow *window = [self window];
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:window];
  /* S-LOOK-003: the window manager's full screen state, so the title bar,
   * menu bar and Dock step aside; the frame is set too for a manager that
   * does not know the state. */
  if (_fullScreen) {
    if (xid != 0) {
      [server setFullScreen:NO forWindow:xid];
    }
    [window setFrame:_frameBeforeFullScreen display:YES];
  }
  else {
    _frameBeforeFullScreen = [window frame];
    [window setFrame:[([window screen] ?: [NSScreen mainScreen]) frame] display:YES];
    if (xid != 0) {
      [server setFullScreen:YES forWindow:xid];
    }
  }
  _fullScreen = !_fullScreen;
  [self layOut];
}

- (void)openShownItem:(id)sender
{
  NSString *path = _shownPath;
  [[self window] close];
  if (path != nil) {
    [GWLauncher openFile:path];
  }
}

- (BOOL)handleKey:(NSEvent *)event
{
  NSString *characters = [event charactersIgnoringModifiers];
  if ([characters length] == 0) {
    return NO;
  }
  unichar key = [characters characterAtIndex:0];
  NSUInteger modifiers = [event modifierFlags];
  BOOL command = (modifiers & NSCommandKeyMask) != 0;
  BOOL option = (modifiers & NSAlternateKeyMask) != 0;
  if (command) {
    if (key == 'o' || key == NSDownArrowFunctionKey) {
      [self openShownItem:nil];
      return YES;
    }
    if (key == '\r') {
      [self toggleOverview:nil];
      return YES;
    }
    if (key == 'y') {
      [[self window] close];
      return YES;
    }
    return NO;
  }
  switch (key) {
    case 0x1b:
      [[self window] close];
      return YES;
    case ' ':
      if (option) {
        [self toggleFullScreen:nil];
      }
      else {
        [[self window] close];
      }
      return YES;
    case '\r':
      if (_content.overviewPaths != nil) {
        [self toggleOverview:nil];
      }
      return YES;
    case NSLeftArrowFunctionKey:
    case NSRightArrowFunctionKey:
    case NSUpArrowFunctionKey:
    case NSDownArrowFunctionKey:
      if ([self itemCount] > 1) {
        BOOL back = key == NSLeftArrowFunctionKey || key == NSUpArrowFunctionKey;
        [self step:back ? -1 : 1];
        return YES;
      }
      /* One item: the source window moves its own selection and the panel
       * follows it (S-LOOK-006). */
      return [self forwardArrow:key event:event];
    default:
      return NO;
  }
}

- (BOOL)forwardArrow:(unichar)key event:(NSEvent *)event
{
  GWItemCollectionController *collection = _source.collection;
  NSArray *before = [collection selectedItems];
  BOOL handled = [collection handleKeyDown:event];
  if (!handled || [[collection selectedItems] count] != 1 ||
      ![[collection selectedItems] isEqual:before]) {
    return handled;
  }
  /* Free placement such as the Desktop's column can have no neighbor in the
   * arrow's direction; step in name order then, so the key never goes dead. */
  NSArray *ordered =
      [[collection items] sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
        return GWCompareNames(a.displayName, b.displayName);
      }];
  NSUInteger index = [ordered indexOfObject:[before firstObject]];
  if (index == NSNotFound) {
    return handled;
  }
  BOOL back = key == NSLeftArrowFunctionKey || key == NSUpArrowFunctionKey;
  if (back && index > 0) {
    [collection selectItems:@[ [ordered objectAtIndex:index - 1] ]];
  }
  else if (!back && index + 1 < [ordered count]) {
    [collection selectItems:@[ [ordered objectAtIndex:index + 1] ]];
  }
  return handled;
}

#pragma mark - Window delegate

- (void)windowDidResize:(NSNotification *)note
{
  /* A preview is built again on every size change (S-LOOK-110). */
  if (_open) {
    [self layOut];
  }
}

- (void)windowWillClose:(NSNotification *)note
{
  /* Shrinks back into the icon of the item it shows, or fades when that
   * is gone, while the window is still mapped (S-LOOK-012).  The window
   * keeps its size until it is ordered out. */
  if (_open) {
    [GWViewerEffects closeWindow:[self window] intoScreenRect:[self zoomRect]];
  }
  if (!_fullScreen) {
    NSRect content = [[self window] contentRectForFrameRect:[[self window] frame]];
    [[NSUserDefaults standardUserDefaults] setObject:NSStringFromSize(content.size)
                                              forKey:FrameSizeKey];
  }
  /* Closing stops the background work and releases the views (S-LOOK-010). */
  [_preview removeFromSuperview];
  _preview = nil;
  _content.overviewPaths = nil;
  _open = NO;
  _fullScreen = NO;
}

@end
