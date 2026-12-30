/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerWindowController.h"
#import "GWAliasCommands.h"
#import "GWArrangeLogically.h" /* (T-037) */
#import "GWClassicOpen.h"
#import "GWColumnLayout.h"
#import "GWCommandTable.h"
#import "GWDesktopWindowController.h"
#import "GWDiskImageOpen.h"
#import "GWExtensionsManager.h"
#import "GWFlowPane.h"
#import "GWFlowSplit.h"
#import "GWFolderBackground.h"
#import "GWIconLayout.h"
#import "GWKeyHandover.h"
#import "GWLauncher.h"
#import "GWListLayout.h"
#import "GWLocalization.h"
#import "GWLookInsidePanel.h"
#import "GWNetworkCommands.h"
#import "GWNetworkHeader.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWRecentFolders.h"
#import "GWSavedSearchCommands.h"
#import "GWSearchController.h"
#import "GWSidebar.h"
#import "GWSpringLoader.h"
#import "GWTopSeparator.h"
#import "GWViewOptionsPanel.h"
#import "GWViewerEffects.h"
#import "GWViewerWindowRules.h"
#import "GWWindowPlace.h"
#import <GWCore/GWStallGuard.h>
#import <GWPlatform/GWGeometry.h>
#import <GWPlatform/GWIdleHeapTrim.h>
#import <GWPlatform/GWMonitors.h>
#import <GWPlatform/GWShellPaths.h>
#import <GWPlatform/GWWindowServer.h>

#include <sys/stat.h>

NSString *const GWViewTypeIcon = @"icon";
NSString *const GWViewTypeList = @"list";
NSString *const GWViewTypeColumn = @"column";
NSString *const GWViewTypeFlow = @"flow";

/* The global bar settings (S-VIEW-314, S-VIEW-315). */
static NSString *const ShowPathBarKey = @"GWShowPathBar";
static NSString *const ShowStatusBarKey = @"GWShowStatusBar";
static NSString *const ShowSidebarKey = @"GWShowSidebar";
static NSString *const BarsChangedNotification = @"GWViewerBarsChanged";

static const CGFloat StatusHeight = 17;
/* The viewer window's style, shared by its creation and its fit to the screen. */
static const NSUInteger ViewerStyleMask =
    NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask | NSResizableWindowMask;
static const CGFloat PathBarHeight = 30;
static const CGFloat SidebarWidth = 166;
static const CGFloat PreviewWidth = 288; /* (T-035) S-LOOK-200 */
static const CGFloat CascadeStep = 24;
static const CGFloat SpatialCascadeStep = 100;
/* The content size of a window with no stored place (S-VIEW-323). */
static const NSSize BrowsingContentSize = { 860, 600 };
static const NSSize SpatialContentSize = { 516, 300 };
/* Moves the window manager makes right after mapping are no user change. */
static const NSTimeInterval SettleTime = 1.0;

/* The run loop modes in which what was put off for the end of the turn is
 * done: also while a menu or a drag tracks and under a panel. */
static NSArray *LaterModes(void)
{
  return @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ];
}

static BOOL GlobalFlag(NSString *key)
{
  id value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
  return value == nil || [value boolValue];
}

@interface GWViewerWindowController () <
    GWCollectionOwner, GWIconLayoutDelegate, GWListLayoutDelegate, GWColumnLayoutDelegate,
    GWToolbarValidator, GWPathTarget, GWFolderModelObserver, GWSearchHost, GWFlowPaneDelegate>
@end

static NSString *StoreStamp(NSString *folder)
{
  struct stat st;
  NSString *store = [folder stringByAppendingPathComponent:@".DS_Store"];
  if (stat([store fileSystemRepresentation], &st) != 0) {
    return @"";
  }
  return [NSString stringWithFormat:@"%llu:%lld:%lld", (unsigned long long)st.st_ino,
                                    (long long)st.st_size, (long long)st.st_mtime];
}

/* StoreStamp on the main thread: nil when the folder's share does not
 * answer.  The store poll then finds a stamp that differs once the share
 * answers, and reads the positions the window could not read before. */
static NSString *MainThreadStoreStamp(NSString *folder)
{
  NSString *stamp = nil;
  if (![GWStallGuard
          performWork:^id {
            return StoreStamp(folder);
          }
              forPath:folder
               result:&stamp
                 late:nil]) {
    return nil;
  }
  return stamp;
}

@implementation GWViewerWindowController {
  GWFolderModel *_model;
  NSArray *_wantedNames; /* to select once the listing has them */
  GWFolderViewState *_state;
  GWNavigationHistory *_history;
  GWIconLayout *_iconLayout;
  GWListLayout *_listLayout;
  GWColumnLayout *_columnLayout;
  NSDictionary *_appliedColumnOptions;
  NSScrollView *_scroll;
  GWToolbar *_toolbar;
  GWPathBar *_pathBar;
  GWStatusBar *_statusBar;
  GWTrashHeader *_trashHeader;
  GWSidebar *_sidebar;
  /* S-NET-113: whom a server's window is connected as. */
  GWNetworkHeader *_networkHeader;
  GWPreviewPane *_preview;
  GWFlowPane *_flowPane; /* only while the window shows Item Flow */
  CGFloat _flowArea;     /* the height the pane and the list share */
  NSDate *_shownAt;
  BOOL _frameChanged;
  BOOL _positionsChanged;
  BOOL _listChanged;
  NSPoint _restoredScroll;
  NSString *_storeStamp;
  /* The watch that tells when the folder's store was written (S-VIEW-332). */
  id _storeWatch;
  NSString *_storeWatchPath;
  BOOL _polling;
  BOOL _pollAgain;
  /* The window is being put on screen: what the folder reports meanwhile
   * waits until it is (S-VIEW-431). */
  BOOL _mapping;
  BOOL _changeDeferred;
  /* The bars follow at the end of the run loop's turn, once for all that
   * happened in it (S-VIEW-432). */
  BOOL _chromePending;
  BOOL _previewPending;
  /* The model's items the collection was last given, in whatever order. */
  NSArray *_shownModelItems;
  /* The window's own order of them, when it keeps one (S-VIEW-016). */
  NSArray *_arrangedItems;
  /* The first screen of a folder was held back for the whole folder. */
  BOOL _heldBack;
  NSInteger _arrangedKey;
  BOOL _closing;
  /* A search shown in this window, and the view it replaced (S-SRCH-002). */
  GWSearchController *_search;
  NSString *_viewTypeBeforeSearch;
  /* Folder sizes of the list (S-VIEW-122, S-VIEW-123). */
  GWFolderSizeCalculator *_sizer;
  NSMutableDictionary *_folderSizes;
  NSArray *_sizedPaths;
  /* The path property and the window manager's navigation (S-VIEW-340). */
  GWViewerEffects *_effects;
}

- (instancetype)initWithPath:(NSString *)path
                     spatial:(BOOL)spatial
                       state:(GWFolderViewState *)state
                       frame:(NSValue *)frame
                    viewType:(NSString *)viewType
                 cascadeFrom:(NSWindow *)cascadeFrom
{
  self = [super initWithWindow:nil];
  if (self == nil) {
    return nil;
  }
  _spatial = spatial;
  _path = [path copy];
  _history = [[GWNavigationHistory alloc] init];
  _collection = [[GWItemCollectionController alloc] init];
  _collection.owner = self;
  _lastActivity = [NSDate date];
  _state = state ?: [[GWFolderViewState alloc] initWithFolder:path spatial:spatial defaults:nil];

  NSRect rect;
  if (frame != nil) {
    rect = [frame rectValue];
  }
  else if ([self getStoredFrame:&rect]) {
    rect = [self frameClearOfOtherWindows:rect step:CascadeStep];
  }
  else {
    rect = [self frameClearOfOtherWindows:[self cascadedFrameFrom:cascadeFrom]
                                     step:_spatial ? SpatialCascadeStep : CascadeStep];
  }
  NSWindow *window =
      [[GWViewerWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                  styleMask:ViewerStyleMask
                                    backing:NSBackingStoreBuffered
                                      defer:NO];
  /* ARC owns the window; closing must not release it a second time. */
  [window setReleasedWhenClosed:NO];
  /* Small enough that a stored size is never raised, a spatial window as
   * narrow as its count line needs (S-VIEW-319). */
  [window setMinSize:NSMakeSize(spatial ? 344 : 240, 160)];
  if (!spatial) {
    /* Before the frame: the toolbar takes its place inside the frame
     * only when it is there first (S-VIEW-347). */
    _toolbar = [[GWToolbar alloc] init];
    _toolbar.validator = self;
    [window setToolbar:[_toolbar toolbar]];
  }
  /* The frame is final before the window first appears (Q-C-0073). */
  [window setFrame:[self frameOnScreen:rect] display:NO];
  [window setDelegate:self];
  [self setWindow:window];
  [self buildChrome];
  [_history addItem:_path maxCount:[[GWSettings sharedSettings] navigationHistoryLimit]];
  [self loadFolder:_path selecting:nil];
  /* A replacement window keeps the view of the one it replaces. */
  NSString *shown = viewType
                        ?: [GWFolderViewState viewTypeForStoredStyle:_state.storedViewStyle
                                                       shownViewType:nil
                                                  rememberedViewType:_state.viewType];
  [self applyViewType:shown store:NO];
  [self arrangeOnFirstOpen]; /* (T-037) */
  [self restoreScroll];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(barsChanged:)
                                               name:BarsChangedNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(columnOptionsChanged:)
                                               name:GWColumnViewOptionsDidChangeNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(columnOptionsChanged:)
                                               name:NSUserDefaultsDidChangeNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(settingChanged:)
                                               name:GWSettingsDidChangeNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(followAppIconSize:)
                                               name:NSUserDefaultsDidChangeNotification
                                             object:nil];
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_model removeObserver:self];
  [self stopWatchingStore];
}

- (void)showWindow:(id)sender
{
  /* Grown from the icon the user opened, asked before the window maps
   * (S-VIEW-339); a window already shown is reused and takes none. */
  BOOL animated = [GWViewerEffects prepareBirthOfWindow:[self window]];
  /* The window comes up with what is known; a big folder that answers
   * while the window manager places the window fills it right after, not
   * before the window is there (S-VIEW-431). */
  _mapping = YES;
  [[self window] makeKeyAndOrderFront:sender];
  [self waitForWindowManagerFrame];
  _mapping = NO;
  if (_changeDeferred) {
    [self performSelector:@selector(applyDeferredChange)
               withObject:nil
               afterDelay:0
                  inModes:LaterModes()];
  }
  if (animated) {
    [[self window] display];
  }
  [self publishPath];
  /* A new window gives the keyboard to its items (S-VIEW-318). */
  [[self window] makeFirstResponder:[[self layout] documentView]];
  _shownAt = [NSDate date];
  [self touch];
}

#pragma mark - Frames

- (GWMonitors *)monitors
{
  return [[GWMonitors alloc] initWithWindowServer:[GWWindowServer sharedServer]];
}

/* The window manager frames a new window and puts it in its place a moment
 * after it maps, and the toolkit reports the places in between and catches
 * up later. Waiting until the toolkit's frame is the one the window manager
 * gave means the frame seen once the window is shown is the one it keeps
 * (Q-C-0073). */
- (void)waitForWindowManagerFrame
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:[self window]];
  NSDate *giveUp = [NSDate dateWithTimeIntervalSinceNow:SettleTime];
  GWFrameExtents extents;
  NSRect content;

  if (xid == 0) {
    return;
  }
  while ([giveUp timeIntervalSinceNow] > 0) {
    /* The extents appear once the window manager has framed the window. */
    if ([server getContentRect:&content ofWindow:xid] && [server getFrameExtents:&extents
                                                                        ofWindow:xid
                                                                        attempts:1]) {
      NSRect placed = [[self monitors]
          screenRectForRootRect:NSMakeRect(NSMinX(content) - extents.left,
                                           NSMinY(content) - extents.top,
                                           NSWidth(content) + extents.left + extents.right,
                                           NSHeight(content) + extents.top + extents.bottom)];
      NSRect now = [[self window] frame];
      if (fabs(NSMinX(now) - NSMinX(placed)) < 1 && fabs(NSMinY(now) - NSMinY(placed)) < 1) {
        return;
      }
    }
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
  }
}

- (NSRect)frameOnScreen:(NSRect)rect
{
  /* Moved in from edges it hangs over, shrunk only when larger than the
   * screen (S-VIEW-330, Q-C-0104).  The rectangle is always a frame here:
   * a stored content rectangle was given the real frame extents by
   * getStoredFrame:, so no title bar is taken off a second time
   * (S-VIEW-348). */
  return GWWindowPlaceFit(rect, [self freeArea], 0);
}

/* The screen without the menu bar and the Dock's edge, which the window
 * manager's work area leaves out (S-VIEW-348).  A window larger than that
 * is taken by the window manager for one too large for the screen. */
- (NSRect)freeArea
{
  NSRect screen = [[NSScreen mainScreen] visibleFrame];
  NSRect work;
  if ([[GWWindowServer sharedServer] getWorkArea:&work]) {
    NSRect shared = NSIntersectionRect(screen, [[self monitors] screenRectForRootRect:work]);
    if (!NSIsEmptyRect(shared)) {
      return shared;
    }
  }
  return screen;
}

/* The scale the stored points are multiplied by to get this application's
 * frames (S-VIEW-329). */
- (CGFloat)storeScale
{
  double scale = [[GWSettings sharedSettings] scaleFactor];
  return scale > 0 ? scale : 1.0;
}

/* The window frame the stored record asks for: the content rectangle of
 * the `bwsp` WindowBounds, else of the legacy `fwi0`, converted by one rule
 * (S-VIEW-329) and given the real frame extents of the window manager, so
 * closing and reopening never drifts (S-VIEW-330).  Measured on the class:
 * before setWindow: there is no window to ask, and -window would try to
 * load one. */
- (BOOL)getStoredFrame:(NSRect *)frame
{
  return [self getStoredFrame:frame ofState:_state];
}

- (BOOL)getStoredFrame:(NSRect *)frame ofState:(GWFolderViewState *)state
{
  NSRect stored;
  NSRect content;
  if ([state getWindowFrame:&stored]) {
    content = GWContentRectFromStoredBounds(stored, [self storeScale]);
  }
  else if ([state getLegacyWindowRect:&stored]) {
    content = GWContentRectFromLegacyRect(stored, NSHeight([[NSScreen mainScreen] frame]),
                                          [self storeScale]);
  }
  else {
    return NO;
  }
  *frame = [NSWindow frameRectForContentRect:content styleMask:ViewerStyleMask];
  return YES;
}

- (NSRect)cascadedFrameFrom:(NSWindow *)window
{
  return [self cascadedFrameFrom:window spatial:_spatial];
}

- (NSRect)cascadedFrameFrom:(NSWindow *)window spatial:(BOOL)spatial
{
  NSRect free = [self freeArea];
  NSSize content = spatial ? SpatialContentSize : BrowsingContentSize;
  NSSize size = [NSWindow frameRectForContentRect:NSMakeRect(0, 0, content.width, content.height)
                                        styleMask:ViewerStyleMask]
                    .size;
  /* The first window sits near the top left, each later one down and to
   * the right of the key window (S-VIEW-323). */
  return GWNewViewerFrame(size, spatial, window != nil ? [window frame] : NSZeroRect, window != nil,
                          [[NSScreen mainScreen] frame], free);
}

/* Past any viewer already at that corner (S-VIEW-323, Q-C-0088). */
- (NSRect)frameClearOfOtherWindows:(NSRect)rect step:(CGFloat)step
{
  NSMutableArray *taken = [NSMutableArray array];
  for (NSWindow *other in [NSApp windows]) {
    if ([other isVisible] && [[other delegate] isKindOfClass:[GWViewerWindowController class]]) {
      [taken addObject:[NSValue valueWithRect:[other frame]]];
    }
  }
  return GWFramePastTakenCorners(rect, taken, step, [self freeArea]);
}

/* Where the window that takes this one's place when the toolbar goes or
 * comes back opens: the place the folder's record held when the switch began
 * (this window has not written its own yet), else the first-window place of
 * that kind.  Never this window's live frame (S-VIEW-304). */
- (NSValue *)placeForReplacementState:(GWFolderViewState *)state spatial:(BOOL)spatial
{
  NSRect rect;
  if (![self getStoredFrame:&rect ofState:state]) {
    rect = [self cascadedFrameFrom:nil spatial:spatial];
  }
  return [NSValue valueWithRect:rect];
}

- (void)noteUserFrameChange
{
  _frameChanged = YES;
}

- (void)noteKindChosen
{
  [_state noteKindChosen];
}

#pragma mark - Chrome

- (BOOL)toolbarShown
{
  return !_spatial;
}

/* Without a toolbar the window is spatial, which has no sidebar or path
 * bar either (S-VIEW-301). */
- (BOOL)sidebarShown
{
  return [self toolbarShown] && GlobalFlag(ShowSidebarKey);
}

- (BOOL)pathBarShown
{
  return [self toolbarShown] && GlobalFlag(ShowPathBarKey);
}

- (BOOL)statusBarShown
{
  /* A spatial window always shows its count line (S-VIEW-301). */
  return _spatial || GlobalFlag(ShowStatusBarKey);
}

- (BOOL)previewShown
{
  return [[GWSettings sharedSettings] showsPreviewForViewType:_viewType ?: GWViewTypeIcon];
}

- (void)buildChrome
{
  NSView *content = [[self window] contentView];
  _scroll = [[NSScrollView alloc] initWithFrame:[content bounds]];
  [_scroll setHasVerticalScroller:YES];
  [_scroll setHasHorizontalScroller:YES];
  [_scroll setAutohidesScrollers:YES];
  [[_scroll contentView] setCopiesOnScroll:NO];
  [content addSubview:_scroll];
  NSRect zero = NSMakeRect(0, 0, 100, 100);
  _iconLayout = [[GWFolderIconLayout alloc] initWithFrame:zero];
  _iconLayout.delegate = self;
  _listLayout = [[GWListLayout alloc] initWithFrame:zero];
  _listLayout.delegate = self;
  _columnLayout = [[GWColumnLayout alloc] initWithFrame:zero];
  _columnLayout.delegate = self;
  [self applyColumnOptions];
  for (id<GWLayoutView> layout in @[ _iconLayout, _listLayout, _columnLayout ]) {
    layout.collection = _collection;
  }
  _statusBar = [[GWStatusBar alloc] initWithFrame:NSMakeRect(0, 0, 100, StatusHeight)];
  [content addSubview:_statusBar];
  _trashHeader = [[GWTrashHeader alloc] initWithFrame:NSMakeRect(0, 0, 100, GWTrashHeaderHeight)];
  [content addSubview:_trashHeader];
  _networkHeader =
      [[GWNetworkHeader alloc] initWithFrame:NSMakeRect(0, 0, 100, GWNetworkHeaderHeight)];
  [content addSubview:_networkHeader];
  if (!_spatial) {
    _pathBar = [[GWPathBar alloc] initWithFrame:NSMakeRect(0, 0, 100, PathBarHeight)];
    _pathBar.target = self;
    [content addSubview:_pathBar];
    _sidebar = [[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, SidebarWidth, 300)];
    _sidebar.target = self;
    [content addSubview:_sidebar];
  }
  _preview = [[GWPreviewPane alloc] initWithFrame:NSMakeRect(0, 0, PreviewWidth, 100)];
  [content addSubview:_preview];
  if (_spatial) {
    /* Last, so it lies over the items (S-VIEW-320). */
    NSRect bounds = [content bounds];
    [content addSubview:[[GWTopSeparator alloc]
                            initWithFrame:NSMakeRect(0, NSMaxY(bounds) - 1, NSWidth(bounds), 1)]];
  }
}

/* Content and panes are laid out explicitly on every change (S-VIEW-317). */
- (void)tile
{
  /* The toolkit keeps the toolbar above the content, so the content
   * is measured once it is placed. */
  [_toolbar setShown:[self toolbarShown]];
  NSRect area = [[[self window] contentView] bounds];
  /* The sidebar runs down to the window's bottom edge; the path bar and
   * the status bar sit beside it, under the items, as in the old app
   * (S-VIEW-348).  The search bar sits beside it too, above the items. */
  [_sidebar setHidden:![self sidebarShown]];
  NSRect sidebarFrame, barFrame;
  area = GWSplitSidebarAndSearchBar(area, _sidebar != nil && [self sidebarShown] ? SidebarWidth : 0,
                                    [_search isActive] ? [_search barHeight] : 0, &sidebarFrame,
                                    &barFrame);
  if (_sidebar != nil && [self sidebarShown]) {
    [_sidebar setFrame:sidebarFrame];
  }
  if ([_search isActive]) {
    [_search.bar setFrame:barFrame];
  }
  [_statusBar setHidden:![self statusBarShown]];
  if ([self statusBarShown]) {
    if (_spatial) {
      /* Without a toolbar the count line sits under the title bar (S-VIEW-315). */
      [_statusBar setFrame:NSMakeRect(0, NSMaxY(area) - StatusHeight, NSWidth(area), StatusHeight)];
      area.size.height -= StatusHeight;
    }
    else {
      [_statusBar setFrame:NSMakeRect(NSMinX(area), 0, NSWidth(area), StatusHeight)];
      area.origin.y += StatusHeight;
      area.size.height -= StatusHeight;
    }
  }
  [_pathBar setHidden:![self pathBarShown]];
  if ([self pathBarShown]) {
    [_pathBar setFrame:NSMakeRect(NSMinX(area), NSMinY(area), NSWidth(area), PathBarHeight)];
    area.origin.y += PathBarHeight;
    area.size.height -= PathBarHeight;
  }
  BOOL trash = [self showsTrashFolder];
  [_trashHeader setHidden:!trash];
  if (trash) {
    [_trashHeader setFrame:NSMakeRect(NSMinX(area), NSMaxY(area) - GWTrashHeaderHeight,
                                      NSWidth(area), GWTrashHeaderHeight)];
    area.size.height -= GWTrashHeaderHeight;
  }
  BOOL server = [GWNetworkCommands isServerFolder:_path];
  [_networkHeader setHidden:!server];
  if (server) {
    [_networkHeader setHost:_path];
    [_networkHeader setFrame:NSMakeRect(NSMinX(area), NSMaxY(area) - GWNetworkHeaderHeight,
                                        NSWidth(area), GWNetworkHeaderHeight)];
    area.size.height -= GWNetworkHeaderHeight;
  }
  [_preview setHidden:![self previewShown]];
  if ([self previewShown]) {
    [_preview setFrame:NSMakeRect(NSMaxX(area) - PreviewWidth, NSMinY(area), PreviewWidth,
                                  NSHeight(area))];
    area.size.width -= PreviewWidth;
  }
  if (_flowPane != nil) {
    /* The pane keeps its share of the area as the window is resized
     * (S-VIEW-380), the share the divider left (S-VIEW-381). */
    _flowArea = NSHeight(area);
    CGFloat height = GWFlowPaneHeight(_flowArea, GWFlowStoredShare(_state));
    [_flowPane setFrame:NSMakeRect(NSMinX(area), NSMaxY(area) - height, NSWidth(area), height)];
    area.size.height -= height;
  }
  [_scroll setFrame:area];
  /* Tiling the icon view lays it out already; a second pass would measure
   * and place every icon of a big folder again. */
  [_iconLayout tileForVisibleSize:[_scroll contentSize]];
  if ([self layout] != (id)_iconLayout) {
    [[self layout] reloadItems];
  }
}

- (void)barsChanged:(NSNotification *)note
{
  [self tile];
}

/* The bars say what the window shows.  Asked for wherever something they
 * show may have changed; done once, when the run loop's turn ends, however
 * often it was asked for in it (S-VIEW-432). */
- (void)updateChrome
{
  if (_chromePending || _closing) {
    return;
  }
  _chromePending = YES;
  [self performSelector:@selector(updateChromeNow)
             withObject:nil
             afterDelay:0
                inModes:LaterModes()];
}

- (void)updateChromeNow
{
  if (!_chromePending) {
    return;
  }
  _chromePending = NO;
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(updateChromeNow)
                                             object:nil];
  if (_closing) {
    return;
  }
  /* Only the count is asked where only the count shows: the selected
   * items of a big selection are not gathered for the bars. */
  NSUInteger count = [_collection selectedCount];
  GWItem *only = count == 1 ? [[_collection selectedItems] firstObject] : nil;
  if ([_search isActive]) {
    [_statusBar showResultCount:[_collection.items count] selected:count];
  }
  else if (_model.listing && ([_collection.items count] == 0 || _model.partial)) {
    [_statusBar showLoading];
  }
  else {
    [_statusBar showCount:[_collection.items count] selected:count folder:_path];
  }
  [_pathBar setPath:_path selectedItem:only];
  if ([self showsTrashFolder]) {
    [_trashHeader setEmptyEnabled:[[GWOperations sharedOperations] trashHasItems]];
  }
  /* Results highlight no place (S-SRCH-005). */
  [_sidebar setHighlightedPath:[_search isActive] ? nil : _path];
  if (_preview != nil && ![_preview isHidden]) {
    /* What the pane shows is read and drawn for the selection that stays:
     * while an arrow key repeats, the pane waits (S-VIEW-436). */
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(showSelectionInPreview)
                                               object:nil];
    _previewPending = YES;
    [self performSelector:@selector(showSelectionInPreview)
               withObject:nil
               afterDelay:GWSelectionRest
                  inModes:LaterModes()];
  }
  if (_flowPane != nil) {
    /* The first of the selection is in front, as in the earlier Workspace. */
    [_flowPane setItems:[[self layout] displayedItems]
              frontItem:[[_collection selectedItemsUpTo:1] firstObject]];
  }
  [_toolbar validateItems];
  [_toolbar selectViewAction:[self actionOfViewType:_viewType]];
}

- (void)showSelectionInPreview
{
  _previewPending = NO;
  if (_closing || _preview == nil || [_preview isHidden]) {
    return;
  }
  [_preview setItems:[_collection selectedItems]]; /* (T-035) a count for several (S-LOOK-200) */
  [self touch];
}

- (void)touch
{
  _lastActivity = [NSDate date];
}

#pragma mark - Folder

- (BOOL)showsTrashFolder
{
  return GWIsTrashFolder(_path);
}

- (NSString *)titleForPath:(NSString *)path
{
  if ([path isEqualToString:@"/"]) {
    return GWSystemDiskTitle();
  }
  /* Never the hidden folder that holds the Trash (S-VIEW-306). */
  if ([path isEqualToString:[[[GWOperations sharedOperations] queue] trash].path]) {
    return GWLocalized(@"Trash", @"title of the Trash window");
  }
  return [[NSFileManager defaultManager] displayNameAtPath:path];
}

/* The sort keys by the names the options store them under. */
static NSDictionary *SortKeyNames(void)
{
  return @{
    @"name" : @(GWSortByName),
    @"kind" : @(GWSortByKind),
    @"dateModified" : @(GWSortByDateModified),
    @"dateCreated" : @(GWSortByDateCreated),
    @"size" : @(GWSortBySize),
    @"label" : @(GWSortByLabel)
  };
}

/* The key the icons are kept arranged by, or -1 (S-VIEW-016). */
- (NSInteger)arrangementKey
{
  NSNumber *key =
      [SortKeyNames() objectForKey:[_state option:@"arrangeBy" ofRecord:GWViewRecordIcons] ?: @""];
  return key != nil ? [key integerValue] : -1;
}

/* The Sort By item that carries the check mark: in the list the column it
 * is sorted by, in the column view its sort key, else the arrangement
 * (S-VIEW-016, S-VIEW-109). */
- (NSInteger)checkedSortTag
{
  if ([_viewType isEqualToString:GWViewTypeList]) {
    /* A column that is no sort key (Version, say) checks nothing. */
    NSNumber *key = [SortKeyNames() objectForKey:_listLayout.sortColumn ?: @""];
    return key != nil ? [key integerValue] : -2;
  }
  if ([_viewType isEqualToString:GWViewTypeColumn]) {
    return _columnLayout.sortKey;
  }
  NSInteger arrangement = [self arrangementKey];
  return arrangement >= 0 ? arrangement : GWCommandTagNone;
}

- (NSArray *)filteredItems
{
  return [self filteredItemsAfterChange:nil];
}

/* What the window shows of the folder; change is what the folder just
 * reported, nil for anything else. */
- (NSArray *)filteredItemsAfterChange:(GWFolderChange *)change
{
  if ([_search isActive]) {
    _arrangedItems = nil;
    return [_search resultItems] ?: @[];
  }
  NSArray *items = _model.items ?: @[];
  /* A kept arrangement is this window's order, whatever order other
   * windows of the folder keep; new and changed items fall into place.
   * The folder's own order is taken as it is when it is that order, and
   * what came or went is put into the order kept, which is not made
   * again for it. */
  NSInteger arrangement = [self arrangementKey];
  _heldBack = NO;
  if (arrangement < 0 || (_model.sortKey == (GWSortKey)arrangement && _model.ascending)) {
    _arrangedItems = nil;
    return items;
  }
  if (_model.partial) {
    /* The first screen of a listing still being read is the start of the
     * order by name (S-CORE-141): another order waits for the whole folder. */
    _arrangedItems = nil;
    _heldBack = YES;
    return @[];
  }
  NSArray *arranged = nil;
  if (_arrangedItems != nil && _arrangedKey == arrangement) {
    if (_shownModelItems == items) {
      return _arrangedItems;
    }
    if (change.previousItems == _shownModelItems) {
      arranged = GWSortedItemsAfterChange(_arrangedItems, change, (GWSortKey)arrangement, YES);
    }
  }
  _arrangedItems = arranged ?: GWSortedItems(items, (GWSortKey)arrangement, YES);
  _arrangedKey = arrangement;
  return _arrangedItems;
}

/* Gives the collection the folder's items as the window shows them. */
- (void)showModelItemsAfterChange:(GWFolderChange *)change
{
  NSArray *known = _shownModelItems;
  NSArray *items = [self filteredItemsAfterChange:change];
  BOOL search = [_search isActive];
  /* Items held back are not what the next change starts from. */
  _shownModelItems = search || _heldBack ? nil : (_model.items ?: @[]);
  if (search) {
    _collection.items = items;
    return;
  }
  /* The change says what differs only from the items it started from. */
  BOOL follows = change != nil && known != nil && change.previousItems == known;
  [_collection setItems:items ofModel:_model change:follows ? change : nil];
}

- (void)loadFolder:(NSString *)path selecting:(NSArray *)names
{
  [_model removeObserver:self];
  _path = [path copy];
  _model = [GWFolderModel modelShownForPath:path];
  [_model addObserver:self];
  [[self window] setTitle:[self titleForPath:path]];
  [[GWRecentFolders sharedRecentFolders] noteFolder:path];
  [_listLayout collapseAll];
  [_listLayout forgetSortDirections];
  [self forgetFolderSizes];
  _shownModelItems = nil;
  _arrangedItems = nil;
  _changeDeferred = NO;
  [self showModelItemsAfterChange:nil];
  [self applyIconOptions];
  [self applyListOptions];
  _columnLayout.folderPath = path;
  [self publishPath];
  /* S-NET-112: a server's window lists its shares. */
  [GWNetworkCommands folderShown:path];
  _storeStamp = MainThreadStoreStamp(_path);
  [self watchStore];
  _wantedNames =
      _model.listing && ([_model.items count] == 0 || _model.partial) ? [names copy] : nil;
  NSMutableArray *chosen = [NSMutableArray array];
  for (NSString *name in names) {
    GWItem *item = [_collection itemNamed:name];
    if (item != nil) {
      [chosen addObject:item];
    }
  }
  [_collection selectItems:chosen];
}

- (void)showFolder:(NSString *)path selecting:(NSArray *)names
{
  [self showFolder:path selecting:names followingStyle:YES];
}

/* following: whether the folder's own view style applies; moving within the
 * column view's own columns keeps the columns. */
- (void)showFolder:(NSString *)path selecting:(NSArray *)names followingStyle:(BOOL)following
{
  [self leaveSearch];
  if (_spatial || [path isEqualToString:_path]) {
    /* A file written a moment ago may not be listed yet. */
    if (names != nil && [self selectItemsNamed:names] != nil) {
      _wantedNames = [names copy];
      [_model reload];
    }
    return;
  }
  [self saveState];
  _state = [[GWFolderViewState alloc] initWithFolder:path
                                             spatial:NO
                                        uniqueNumber:_state.uniqueNumber
                                            defaults:nil];
  _frameChanged = _positionsChanged = _listChanged = NO;
  [self loadFolder:path selecting:names];
  if (![[_history currentItem] isEqual:path]) {
    [_history addItem:path maxCount:[[GWSettings sharedSettings] navigationHistoryLimit]];
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:GWHistoryDidChangeNotification
                                                      object:self];
  /* A browsing window keeps its view while it moves from folder to folder,
   * unless the folder has a style of its own (S-VIEW-373). */
  NSString *style = following ? _state.storedViewStyle : nil;
  [self applyViewType:[GWFolderViewState viewTypeForStoredStyle:style
                                                  shownViewType:_viewType
                                             rememberedViewType:nil]
                store:NO];
  [self restoreScroll];
  [self touch];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  if (model != _model) {
    return;
  }
  if (_mapping) {
    _changeDeferred = YES;
    [self touch];
    return;
  }
  if (_changeDeferred) {
    /* What waited is not what this change started from. */
    change = nil;
  }
  [self applyModelChange:change];
}

- (void)applyDeferredChange
{
  if (_changeDeferred && !_closing) {
    [self applyModelChange:nil];
  }
}

/* The folder changed as change says; nil for all of it. */
- (void)applyModelChange:(GWFolderChange *)change
{
  _changeDeferred = NO;
  BOOL follows = change != nil && _shownModelItems != nil &&
                 (change.previousItems == _shownModelItems ||
                  (change.previousItems == nil && _model.items == _shownModelItems));
  BOOL looksOnly = follows && change.previousItems == nil;
  if (!looksOnly) {
    [self showModelItemsAfterChange:change];
  }
  id<GWLayoutView> layout = [self layout];
  if (follows && ![_search isActive] && [layout respondsToSelector:@selector(itemsDidChange:)]) {
    [layout itemsDidChange:change];
  }
  else {
    [layout reloadItems];
  }
  if (_wantedNames != nil && !_model.listing) {
    /* Before selecting, which scrolls on from there to the item. */
    [self restoreScroll];
    /* A listing begun before the file was written lacks it; the next one
     * has it. */
    if ([self selectItemsNamed:_wantedNames] == nil) {
      _wantedNames = nil;
    }
  }
  if (!looksOnly) {
    [self refreshFolderSizes];
  }
  [self watchStore];
  [self updateChrome];
  [self touch];
}

/* A window whose own folder is gone closes, a browsing window as well as a
 * spatial one (S-CORE-043, S-CORE-044): it does not wander off to a folder
 * the user did not open.  Only a presentation of a folder below the
 * window's own (an expanded row, a column) moves to what still exists. */
- (void)folderModelDidVanish:(GWFolderModel *)model
{
  if (model != _model) {
    return;
  }
  [[self window] close];
}

- (void)folderModel:(GWFolderModel *)model didMoveFromPath:(NSString *)oldPath
{
  _path = [model.path copy];
  [[self window] setTitle:[self titleForPath:_path]];
  [self publishPath];
  [self watchStore];
  [self updateChrome];
  [self touch];
}

#pragma mark - Stored state

- (void)applyIconOptions
{
  NSString *icons = GWViewRecordIcons;
  /* A folder with no icon size of its own takes the app's (S-VIEW-349). */
  _iconLayout.iconSize = [_state iconSizeWithDefault:[[GWSettings sharedSettings] iconSize]];
  _iconLayout.textSize = MAX(8, [[_state option:@"textSize" ofRecord:icons] doubleValue]);
  _iconLayout.gridSpacing = [[_state option:@"gridSpacing" ofRecord:icons] doubleValue];
  _iconLayout.labelOnRight = ![[_state option:@"labelOnBottom" ofRecord:icons] boolValue];
  _iconLayout.showItemInfo = [[_state option:@"showItemInfo" ofRecord:icons] boolValue];
  /* (T-036) S-PREF-301 */
  _iconLayout.showsIconPreview = [[_state option:@"showIconPreview" ofRecord:icons] boolValue];
  NSString *arrange = [_state option:@"arrangeBy" ofRecord:icons];
  _iconLayout.snapToGrid = [arrange isEqual:@"grid"];
  _iconLayout.arranged =
      [arrange length] > 0 && ![arrange isEqual:@"none"] && ![arrange isEqual:@"grid"];
  _iconLayout.storedPlaces = _state.iconPositions;
  GWFolderIconLayout *folderLayout = (GWFolderIconLayout *)_iconLayout;
  folderLayout.backgroundType =
      (GWFolderBackgroundType)[[_state option:@"backgroundType" ofRecord:icons] integerValue];
  folderLayout.backgroundColor = [NSColor
      colorWithCalibratedRed:[[_state option:@"backgroundColorRed" ofRecord:icons] doubleValue]
                       green:[[_state option:@"backgroundColorGreen" ofRecord:icons] doubleValue]
                        blue:[[_state option:@"backgroundColorBlue" ofRecord:icons] doubleValue]
                       alpha:1];
  folderLayout.backgroundPicturePath = _state.backgroundPicture;
}

- (void)applyListOptions
{
  NSString *list = GWViewRecordList;
  _listLayout.textSize = GWListTextSize([[_state option:@"textSize" ofRecord:list] doubleValue]);
  _listLayout.iconSize = [[_state option:@"iconSize" ofRecord:list] doubleValue] >= 32 ? 32 : 16;
  _listLayout.useRelativeDates = [[_state option:@"useRelativeDates" ofRecord:list] boolValue];
  /* Columns another application stored by default would bring its widths;
   * a folder with no columns of its own shows the list's (S-VIEW-105). */
  _listLayout.columns = [_state hasStoredOption:@"columns" ofRecord:list]
                            ? ([_state option:@"columns" ofRecord:list] ?: @{})
                            : @{};
  _listLayout.sortColumn = [_state option:@"sortColumn" ofRecord:list] ?: @"name";
}

- (NSString *)scrollRecord
{
  return [_viewType isEqualToString:GWViewTypeIcon] ? GWViewRecordIcons : GWViewRecordList;
}

/* After the first layout, by one path (Q-C-0094). */
- (void)restoreScroll
{
  NSString *record = [self scrollRecord];
  NSPoint offset = NSMakePoint([[_state option:@"scrollPositionX" ofRecord:record] doubleValue],
                               [[_state option:@"scrollPositionY" ofRecord:record] doubleValue]);
  [self scrollToOffset:offset];
  _restoredScroll = [self scrollOffset];
}

- (id)viewOption:(NSString *)key ofRecord:(NSString *)code
{
  /* The panel shows the size the window draws, not the record's default (S-VIEW-349). */
  if ([code isEqualToString:GWViewRecordIcons] && [key isEqualToString:@"iconSize"]) {
    return @([_state iconSizeWithDefault:[[GWSettings sharedSettings] iconSize]]);
  }
  return [_state option:key ofRecord:code];
}

/* A record is written whole, so what the folder shows from the app's own
 * defaults rather than the stored ones is pinned first and the look is
 * kept (S-VIEW-349). */
/* A record is written whole: what the window shows goes in with the first
 * change, so the size and columns stored are the ones the user sees. */
- (void)prepareStateRecord:(NSString *)code
{
  if ([code isEqualToString:GWViewRecordIcons] && ![_state hasStoredOption:@"iconSize"
                                                                  ofRecord:code]) {
    [_state setOption:@(_iconLayout.iconSize) forKey:@"iconSize" ofRecord:code];
  }
  if ([code isEqualToString:GWViewRecordList] && ![_state hasStoredOption:@"columns"
                                                                 ofRecord:code]) {
    [_state setOption:[_listLayout effectiveColumns] forKey:@"columns" ofRecord:code];
  }
}

- (void)setStateOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code
{
  [self prepareStateRecord:code];
  [_state setOption:value forKey:key ofRecord:code];
}

- (void)setViewOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code
{
  [self setStateOption:value forKey:key ofRecord:code];
  if ([code isEqualToString:GWViewRecordIcons]) {
    [self applyIconOptions];
    if ([key isEqualToString:@"arrangeBy"]) {
      [self showModelItemsAfterChange:nil];
    }
  }
  else {
    [self applyListOptions];
  }
  [self tile];
  [self refreshFolderSizes];
  [self updateChrome];
  [self touch];
}

#pragma mark - Folder sizes

/* Packages are sized as one thing always; other folders only with
 * Calculate All Sizes (S-VIEW-122).  Only a list shows sizes. */
- (void)refreshFolderSizes
{
  BOOL list = [self layout] == (id<GWLayoutView>)_listLayout && ![_search isActive];
  if (!list && _sizedPaths == nil && _sizer == nil) {
    /* No list, no sizes: nothing to look through. */
    return;
  }
  NSMutableArray *paths = [NSMutableArray array];
  BOOL all = [[_state option:@"calculateAllSizes" ofRecord:GWViewRecordList] boolValue];
  if (list) {
    for (GWItem *item in [_listLayout displayedItems]) {
      if (item.kind == GWItemKindFolder && (all || [GWOperations isPackage:item.path])) {
        [paths addObject:item.path];
      }
    }
  }
  if ([paths isEqualToArray:_sizedPaths ?: @[]]) {
    return;
  }
  if (!all) {
    /* Turned off: the sizes are forgotten (S-VIEW-123). */
    for (NSString *path in [_folderSizes allKeys]) {
      if (![paths containsObject:path]) {
        [_folderSizes removeObjectForKey:path];
      }
    }
    _listLayout.folderSizes = _folderSizes;
  }
  _sizedPaths = [paths copy];
  if ([paths count] == 0) {
    [_sizer cancel];
    [_listLayout sortWhenSettled];
    return;
  }
  if (_folderSizes == nil) {
    _folderSizes = [NSMutableDictionary dictionary];
  }
  if (_sizer == nil) {
    __weak GWViewerWindowController *weakSelf = self;
    _sizer = [[GWFolderSizeCalculator alloc]
        initWithSizeHandler:^(NSString *path, unsigned long long size) {
          [weakSelf folderSized:path size:size];
        }
        completion:^{
          [weakSelf folderSizesDone];
        }];
  }
  [_sizer calculatePaths:paths];
  [self touch];
}

- (void)folderSized:(NSString *)path size:(unsigned long long)size
{
  [_folderSizes setObject:@(size) forKey:path];
  /* The cell shows it at once; the rows keep their order (S-CORE-024). */
  _listLayout.folderSizes = _folderSizes;
  [self touch];
}

- (void)folderSizesDone
{
  /* The order is redone once the walk is over (S-VIEW-123). */
  [_listLayout sortWhenSettled];
  [self touch];
}

- (void)forgetFolderSizes
{
  [_sizer cancel];
  _sizedPaths = nil;
  [_folderSizes removeAllObjects];
  _listLayout.folderSizes = nil;
}

- (NSUInteger)uniqueNumber
{
  return _state.uniqueNumber;
}

@synthesize lastActivity = _lastActivity;

/* A walk still running is no idle window, as a folder still loading or
 * bars that have yet to follow. */
- (NSDate *)lastActivity
{
  return _sizer.running || _chromePending || _changeDeferred || _previewPending ? [NSDate date]
                                                                                : _lastActivity;
}

- (void)setListSortColumn:(NSString *)column
{
  if (![column isEqualToString:_listLayout.sortColumn]) {
    [_listLayout sortByColumn:column];
  }
}

- (NSInteger)listLevelOfItem:(GWItem *)item
{
  return [_listLayout levelOfItem:item];
}

- (NSDictionary *)listCellsOfItem:(GWItem *)item
{
  return [_listLayout cellsOfItem:item];
}

#pragma mark - Window manager

- (void)publishPath
{
  if (_effects == nil) {
    __weak GWViewerWindowController *weakSelf = self;
    _effects = [[GWViewerEffects alloc] initWithWindow:[self window]
                                     navigationHandler:^(NSString *path) {
                                       [weakSelf navigateTo:path];
                                     }];
  }
  if ([[self window] isVisible]) {
    [_effects publishPath:_path];
  }
}

/* The window manager's path popup asks for another folder (S-VIEW-340). */
- (void)navigateTo:(NSString *)path
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || !folder) {
    return;
  }
  if (_spatial) {
    [_viewerOwner viewer:self openFolder:path];
  }
  else {
    [self showFolder:path selecting:nil];
  }
}

/* The icon of this window's folder in a shown window that has it in sight,
 * in screen coordinates; empty when there is none to shrink into
 * (S-VIEW-338). */
- (NSRect)closeTarget
{
  /* The desktop's icon is preferred, then the folder windows front to back
   * (the key one first), as the old application chose it. */
  NSMutableArray *desktops = [NSMutableArray array];
  NSMutableArray *viewers = [NSMutableArray array];
  for (NSWindow *window in [NSApp orderedWindows]) {
    id controller = [window delegate];
    if (window == [self window]) {
      continue;
    }
    if ([controller isKindOfClass:[GWDesktopWindowController class]]) {
      [desktops addObject:controller];
    }
    else if ([controller isKindOfClass:[GWViewerWindowController class]]) {
      [viewers addObject:controller];
    }
  }
  return GWViewerCloseTarget(_path, [desktops arrayByAddingObjectsFromArray:viewers]);
}

#pragma mark - View options panel

- (BOOL)alwaysOpensInViewType
{
  return _state.alwaysOpensInViewType;
}

- (void)setAlwaysOpensInViewType:(BOOL)always
{
  if (always) {
    /* The style written is the one shown. */
    _state.viewType = _viewType;
  }
  _state.alwaysOpensInViewType = always;
  [self touch];
}

- (NSArray *)visibleListColumns
{
  NSMutableArray *names = [[_listLayout visibleColumnNames] mutableCopy];
  [names removeObject:@"name"];
  return names;
}

- (void)setVisibleListColumns:(NSArray *)names
{
  /* Every column is written as shown, so the others keep their look. */
  NSMutableDictionary *columns = [[_listLayout effectiveColumns] mutableCopy];
  for (NSString *column in [columns allKeys]) {
    if ([column isEqualToString:@"name"] || [column isEqualToString:@"where"]) {
      continue;
    }
    NSMutableDictionary *settings = [[columns objectForKey:column] mutableCopy];
    [settings setObject:@([names containsObject:column]) forKey:@"visible"];
    [columns setObject:settings forKey:column];
  }
  [self setViewOption:columns forKey:@"columns" ofRecord:GWViewRecordList];
}

- (void)setBackgroundPicture:(NSString *)path
{
  [self prepareStateRecord:GWViewRecordIcons];
  _state.backgroundPicture = path;
  [self applyIconOptions];
  [self touch];
}

- (NSString *)backgroundPicture
{
  return _state.backgroundPicture;
}

/* One set for every column view, followed at once (S-PREF-303). */
- (void)applyColumnOptions
{
  NSDictionary *options = GWColumnViewOptions();
  _appliedColumnOptions = options;
  _columnLayout.textSize = [[options objectForKey:@"textSize"] doubleValue];
  _columnLayout.columnWidth = [[options objectForKey:@"columnWidth"] doubleValue];
  _columnLayout.showsIcons = [[options objectForKey:@"showsIcons"] boolValue];
  _columnLayout.showsIconPreview = [[options objectForKey:@"showsIconPreview"] boolValue];
  _columnLayout.showsPreviewColumn = [[options objectForKey:@"showsPreviewColumn"] boolValue];
  _columnLayout.sortKey = [[options objectForKey:@"sortKey"] integerValue];
}

/* The app's icon size, set in the Preferences window, shows at once in
 * every folder that has no size of its own (S-PREF-104, S-VIEW-349). */
- (void)settingChanged:(NSNotification *)note
{
  NSString *key = [[note userInfo] objectForKey:GWSettingsKeyKey];
  /* A lower History limit drops the oldest folders at once (S-PREF-109). */
  if ([key isEqual:@"history_cache"]) {
    [_history limitTo:[[GWSettings sharedSettings] navigationHistoryLimit]];
    [[NSNotificationCenter defaultCenter] postNotificationName:GWHistoryDidChangeNotification
                                                        object:self];
    return;
  }
  if ([key isEqual:@"iconsize"]) {
    [self followAppIconSize:nil];
  }
}

/* Also when another tool writes the size, which only the defaults notice
 * tells; a size that did not change is left alone. */
- (void)followAppIconSize:(NSNotification *)note
{
  if (_iconLayout.iconSize == [_state iconSizeWithDefault:[[GWSettings sharedSettings] iconSize]]) {
    return;
  }
  [self applyIconOptions];
  [self tile];
  [self touch];
}

/* Also follows a change made in the defaults from outside; the setter's own
 * notice and the defaults notice together apply once. */
- (void)columnOptionsChanged:(NSNotification *)note
{
  NSDictionary *options = GWColumnViewOptions();
  if ([options isEqualToDictionary:_appliedColumnOptions]) {
    return;
  }
  [self applyColumnOptions];
  if ([self layout] == (id<GWLayoutView>)_columnLayout) {
    [_columnLayout reloadItems];
  }
  [self touch];
}

/* Another program replaced the folder's store: its positions show
 * (S-VIEW-332).  The folder is watched for it, so a window that nothing
 * happens to does nothing (S-VIEW-433); the store is looked at off the
 * main thread, so a disk that stops answering leaves the window usable. */
- (void)watchStore
{
  if ([_storeWatchPath isEqualToString:_path] || _closing) {
    return;
  }
  [self stopWatchingStore];
  /* Asking for a watch looks the folder up: only one that has answered
   * is asked about. */
  if (_model.listing) {
    return;
  }
  __weak GWViewerWindowController *weakSelf = self;
  _storeWatchPath = [_path copy];
  _storeWatch = [[GWFolderModel changeSource] watchPath:_path
                                                handler:^(NSSet *names) {
                                                  [weakSelf storeFolderChanged:names];
                                                }];
  /* What was written since the store was read, before the watch began. */
  [self pollStore];
}

- (void)stopWatchingStore
{
  if (_storeWatch != nil) {
    [[GWFolderModel changeSource] unwatch:_storeWatch];
  }
  _storeWatch = nil;
  _storeWatchPath = nil;
}

- (void)storeFolderChanged:(NSSet *)names
{
  /* No names means anything may have changed. */
  if ([names count] == 0 || [names containsObject:@".DS_Store"]) {
    [self pollStore];
  }
}

- (void)pollStore
{
  if (_closing) {
    return;
  }
  if (_polling) {
    _pollAgain = YES;
    return;
  }
  _polling = YES;
  NSArray *asked = @[ _path, _storeStamp ?: @"" ];
  NSMutableArray *read = [asked mutableCopy];
  __weak GWViewerWindowController *weakSelf = self;
  GWDetach(
      ^{
        [read addObject:StoreStamp([asked firstObject])];
      },
      ^{
        [weakSelf storeStampRead:read];
      });
}

- (void)storeStampRead:(NSArray *)result
{
  _polling = NO;
  if (_pollAgain) {
    /* Written again while it was looked at. */
    _pollAgain = NO;
    [self performSelector:@selector(pollStore) withObject:nil afterDelay:0];
  }
  NSString *stamp = [result objectAtIndex:2];
  /* The window may meanwhile show another folder or have saved its own. */
  if (_closing || ![[result objectAtIndex:0] isEqualToString:_path] ||
      ![[result objectAtIndex:1] isEqualToString:_storeStamp ?: @""] ||
      [stamp isEqualToString:_storeStamp]) {
    return;
  }
  _storeStamp = stamp;
  GWFolderViewState *fresh = [[GWFolderViewState alloc] initWithFolder:_path
                                                               spatial:_spatial
                                                              defaults:nil];
  _iconLayout.storedPlaces = fresh.iconPositions;
  _positionsChanged = NO;
  [_iconLayout reloadItems];
  [self touch];
}

/* What the record holds for this window: the content rectangle measured
 * from the real geometry, converted by the one rule of S-VIEW-329.  The
 * toolbar belongs to it, so the class method is asked: the window's own
 * leaves the toolbar out. */
- (NSRect)storedBounds
{
  NSWindow *window = [self window];
  return GWStoredBoundsFromContentRect([NSWindow contentRectForFrameRect:[window frame]
                                                               styleMask:ViewerStyleMask],
                                       [self storeScale]);
}

- (void)saveState
{
  if (_state == nil) {
    return;
  }
  if (_frameChanged) {
    [_state setWindowFrame:[self storedBounds]];
  }
  NSPoint offset = [self scrollOffset];
  if (fabs(offset.x - _restoredScroll.x) > 1 || fabs(offset.y - _restoredScroll.y) > 1) {
    NSString *record = [self scrollRecord];
    [self setStateOption:@(offset.x) forKey:@"scrollPositionX" ofRecord:record];
    [self setStateOption:@(offset.y) forKey:@"scrollPositionY" ofRecord:record];
    _restoredScroll = offset;
  }
  if (_positionsChanged) {
    [_state setIconPositions:[_iconLayout shownPlaces]];
    _positionsChanged = NO;
  }
  if (!_state.dirty) {
    return;
  }
  /* A record without a frame is not written, so the frame goes with any
   * change (S-VIEW-328); the remainder keeps the selection (S-VIEW-326). */
  [_state setWindowFrame:[self storedBounds]];
  [_state setRemainderValue:[[_collection selectedItems] valueForKey:@"name"]
                     forKey:@"lastselection"];
  [_state saveWithBarSnapshot:@{
    @"ShowPathbar" : @(GlobalFlag(ShowPathBarKey)),
    @"ShowStatusBar" : @(GlobalFlag(ShowStatusBarKey)),
    @"ShowSidebar" : @(!_spatial)
  }];
  _storeStamp = MainThreadStoreStamp(_path);
  _frameChanged = NO;
}

#pragma mark - View type

/* Item Flow is an optional part (S-VIEW-344): the GNUmakefile builds it in
 * when the ItemFlow framework is installed. */
static BOOL ItemFlowBuiltIn(void)
{
#ifdef GW_HAVE_ITEMFLOW
  return YES;
#else
  return NO;
#endif
}

/* The pane exists only while the window shows Item Flow: the framework
 * draws in a subwindow of its own, which would cover the other views. */
- (void)showFlowPane:(BOOL)shown
{
  if (shown == (_flowPane != nil)) {
    return;
  }
  if (!shown) {
    [_flowPane removeFromSuperview];
    _flowPane = nil;
    return;
  }
#ifdef GW_HAVE_ITEMFLOW
  _flowPane = [[GWFlowPane alloc] initWithFrame:NSMakeRect(0, 0, 100, GWFlowMinimumHeight)];
  _flowPane.delegate = self;
  [[[self window] contentView] addSubview:_flowPane];
#endif
}

- (id<GWLayoutView>)layout
{
  if ([_viewType isEqualToString:GWViewTypeList] || [_viewType isEqualToString:GWViewTypeFlow]) {
    return _listLayout;
  }
  if ([_viewType isEqualToString:GWViewTypeColumn]) {
    return _columnLayout;
  }
  return _iconLayout;
}

- (void)applyViewType:(NSString *)type store:(BOOL)store
{
  /* A spatial window, and a build without the ItemFlow framework, show
   * a stored flow view as a list (S-VIEW-344). */
  if ((_spatial || !ItemFlowBuiltIn()) && [type isEqualToString:GWViewTypeFlow]) {
    type = GWViewTypeList;
  }
  if (![@[ GWViewTypeIcon, GWViewTypeList, GWViewTypeColumn, GWViewTypeFlow ]
          containsObject:type]) {
    type = GWViewTypeIcon;
  }
  /* A view the user chose, even the one shown, becomes the folder's style
   * (S-VIEW-373); a search shown in the window is no folder. */
  if (store && ![_search isActive]) {
    [_state chooseViewType:type];
  }
  BOOL focused = [[self window] firstResponder] == [[self layout] documentView];
  _viewType = [type copy];
  _collection.layout = [self layout];
  if ([type isEqualToString:GWViewTypeColumn] && _columnLayout.rootPath == nil) {
    _columnLayout.rootPath = _path;
  }
  [_scroll setDocumentView:[[self layout] documentView]];
  [_scroll setHasHorizontalScroller:![type isEqualToString:GWViewTypeIcon]];
  _collection.shownItems = nil;
  [self showFlowPane:[type isEqualToString:GWViewTypeFlow]];
  [self tile];
  [self refreshFolderSizes];
  if (focused || store) {
    [[self window] makeFirstResponder:[[self layout] documentView]];
  }
  [self updateChrome];
  GWViewOptionsPanel *panel = [GWViewOptionsPanel sharedPanel];
  if ([panel isVisible] && ([[self window] isKeyWindow] || panel.viewer == self)) {
    [panel followViewer:self];
  }
  [self touch];
}

- (BOOL)setViewTypeNamed:(NSString *)name
{
  if (![@[ GWViewTypeIcon, GWViewTypeList, GWViewTypeColumn, GWViewTypeFlow ]
          containsObject:name]) {
    return NO;
  }
  if ([name isEqualToString:GWViewTypeFlow] && (_spatial || !ItemFlowBuiltIn())) {
    return NO;
  }
  [self applyViewType:name store:YES];
  return YES;
}

#pragma mark - Selection and geometry

- (NSArray *)selectedPaths
{
  return [[_collection selectedItems] valueForKey:@"path"];
}

- (BOOL)hasSelectedPaths
{
  return [_collection hasSelectedItems];
}

- (NSString *)selectItemsNamed:(NSArray *)names
{
  NSString *missing = nil;
  NSArray *items = [_collection itemsNamed:names missing:&missing];
  if (items == nil) {
    return missing;
  }
  [_collection selectItems:items];
  if ([items count] > 0) {
    [[self layout] scrollItemToVisible:[items lastObject]];
  }
  return nil;
}

- (void)selectResultNames:(NSArray *)names
{
  [_model reload];
  [self showModelItemsAfterChange:nil];
  [[self layout] reloadItems];
  [self selectItemsNamed:names];
}

- (NSArray *)protocolItems
{
  if ([_viewType isEqualToString:GWViewTypeColumn]) {
    return [_columnLayout lastListingItems];
  }
  return [[self layout] displayedItems];
}

- (NSScrollView *)itemScrollView
{
  return _scroll;
}

- (GWFlowPane *)flowPane
{
  return _flowPane;
}

- (NSRect)screenRectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSView *document = [[self layout] documentView];
  NSRect local = [[self layout] rectOfPart:part forItem:item];
  if (NSIsEmptyRect(local)) {
    return NSZeroRect;
  }
  return [[self window] convertRectToScreen:[document convertRect:local toView:nil]];
}

- (BOOL)closeTargetWindowIsShown
{
  return [[self window] isVisible] && ![[self window] isMiniaturized];
}

- (NSRect)iconScreenRectOfItem:(GWItem *)item
{
  return [self screenRectOfPart:GWItemPartIcon forItem:item];
}

- (BOOL)itemIsVisible:(GWItem *)item
{
  NSView *document = [[self layout] documentView];
  return NSIntersectsRect([[self layout] rectOfPart:GWItemPartWhole forItem:item],
                          [document visibleRect]);
}

- (NSPoint)scrollOffset
{
  return [[_scroll contentView] bounds].origin;
}

- (void)scrollToOffset:(NSPoint)offset
{
  NSView *document = [[self layout] documentView];
  NSSize visible = [_scroll contentSize];
  offset.x = MAX(0, MIN(offset.x, NSWidth([document frame]) - visible.width));
  offset.y = MAX(0, MIN(offset.y, NSHeight([document frame]) - visible.height));
  [[_scroll contentView] scrollToPoint:offset];
  [_scroll reflectScrolledClipView:[_scroll contentView]];
  [self touch];
}

- (NSPoint)documentPointForScreenPoint:(NSPoint)point
{
  NSPoint inWindow = [[self window] convertScreenToBase:point];
  return [[[self layout] documentView] convertPoint:inWindow fromView:nil];
}

- (NSArray *)sidebarRowDescriptions
{
  return [_sidebar isHidden] || [_sidebar superview] == nil ? @[] : [_sidebar rowDescriptions];
}

- (NSArray *)columnDescriptions
{
  if (![_viewType isEqualToString:GWViewTypeColumn]) {
    return @[];
  }
  NSMutableArray *columns = [NSMutableArray array];
  for (NSDictionary *column in [_columnLayout columnDescriptions]) {
    NSRect local = [[column objectForKey:@"frame"] rectValue];
    local = NSIntersectionRect(local, [_columnLayout visibleRect]);
    NSRect screen = [[self window] convertRectToScreen:[_columnLayout convertRect:local
                                                                           toView:nil]];
    NSMutableDictionary *d = [column mutableCopy];
    [d setObject:[NSValue valueWithRect:screen] forKey:@"frame"];
    [columns addObject:d];
  }
  return columns;
}

- (NSArray *)toolbarItemDescriptions
{
  NSMutableArray *items = [NSMutableArray array];
  [_toolbar validateItems];
  for (NSDictionary *item in [_toolbar itemDescriptions]) {
    NSRect screen = [[self window] convertRectToScreen:[[item objectForKey:@"frame"] rectValue]];
    NSMutableDictionary *d = [item mutableCopy];
    [d setObject:[NSValue valueWithRect:screen] forKey:@"frame"];
    [items addObject:d];
  }
  return items;
}

- (void)typeIntoSearchField:(NSString *)text
{
  NSTextField *field = [_toolbar searchField];
  [field setStringValue:text];
  /* As a user typing there, the field holds the keyboard. */
  if ([field currentEditor] == nil) {
    [[self window] makeFirstResponder:field];
  }
  [self searchFieldChanged:text];
}

/* Typing in the field searches the folder, as File > Find does; it never
 * filters the folder's own items in place (S-SRCH-001). */
- (void)searchFieldChanged:(NSString *)text
{
  if (![_search isActive]) {
    if ([text length] == 0) {
      return;
    }
    [self beginSearch];
  }
  [_search fieldTextChanged:text];
}

- (void)searchFieldCancelled
{
  [[_toolbar searchField] setStringValue:@""];
  [self searchFieldChanged:@""];
}

#pragma mark - Collection owner

- (BOOL)collectionOpenItems:(NSArray *)items
{
  BOOL committed = YES;
  /* An alias opens its original (S-ALIAS-204). */
  items = GWItemsOpeningAliases(items);
  for (GWItem *item in items) {
    /* A saved search opens as a search (S-SRCH-007). */
    if (GWOpenSavedSearchItem(item)) {
      continue;
    }
    /* (T-035) A disk image is attached and opened (S-PLAT-609). */
    if (GWOpenDiskImageItem(item)) {
      continue;
    }
    /* Classic archives, fork files and applications. */
    if (item.kind == GWItemKindFile && GWOpenClassicPath(item.path)) {
      continue;
    }
    /* An archive is extracted beside itself (S-OPS-702). */
    if (GWOpenArchiveItem(item)) {
      continue;
    }
    /* A server of the Network folder is connected to (S-NET-103). */
    if ([GWNetworkCommands openNetworkEntry:item.path fromWindow:[self window]]) {
      continue;
    }
    /* A document package goes to the application that claims it; one
     * nobody claims comes back as a folder in a window of its own, so the
     * window it was opened from keeps its folder (Q-B-0243, Q-B-0197). */
    if (item.kind == GWItemKindFolder && GWHasPackageLayout(item.path)) {
      if ([[NSWorkspace sharedWorkspace] getBestAppInRole:nil
                                             forExtension:[item.path pathExtension]] != nil) {
        [GWLauncher openFile:item.path];
      }
      else {
        [_viewerOwner viewer:self openFolder:item.path];
      }
      continue;
    }
    if (item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path]) {
      if (_spatial) {
        /* The window grows from the icon acted on, for this open only. */
        [GWViewerEffects armBirthFromScreenRect:[self screenRectOfPart:GWItemPartIcon
                                                               forItem:item]];
        [_viewerOwner viewer:self openFolder:item.path];
        [GWViewerEffects disarmBirth];
      }
      else {
        [self showFolder:item.path selecting:nil];
        return YES;
      }
    }
    /* Its own binding, its kind's application, then ask (S-PREF-401, T-034). */
    else if (![GWOpenWith openPath:item.path]) {
      committed = NO;
    }
  }
  return committed;
}

- (void)collectionSelectionDidChange
{
  [_effects takeNavigationRequest];
  [self updateChrome];
  [self touch];
}

/* The toolbar's Action menu, each command enabled by what the window has
 * (S-VIEW-311).  Look Inside is always there, since it only toggles the
 * panel (S-LOOK-001). */
- (NSMenu *)actionMenu
{
  NSMenu *menu = [GWCommandTable
      actionMenuForSelectionCount:_collection.selection.count
                        firstName:[[[_collection selectedItemsUpTo:1] firstObject] name]];
  for (NSMenuItem *item in [menu itemArray]) {
    [item setTarget:self];
    if (sel_isEqual([item action], @selector(lookInside:))) {
      [item setAction:@selector(lookInsideFromActionMenu:)];
    }
  }
  return menu;
}

- (void)lookInsideFromActionMenu:(id)sender
{
  [self lookInside:sender];
}

- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  NSArray *paths;
  if (items == nil) {
    paths = @[
      @"File > New Folder", @"File > Open in Terminal", @"File > Get Info", @"-", @"Edit > Paste",
      @"-", @"View > Clean Up", @"View > Clean Up By", @"View > Arrange Logically" /* (T-037) */,
      @"View > Sort By", @"-", @"View > Show View Options"
    ];
  }
  else {
    GWItem *first = [items firstObject];
    NSMutableArray *list = [NSMutableArray arrayWithArray:@[
      @"File > Open", @"Open With", @"File > Open as Folder", @"File > Open in Terminal", @"-",
      @"File > Move to Trash", @"-", @"File > Get Info", @"File > Duplicate", @"File > Make Alias",
      @"File > Show Original", @"File > Look Inside", @"-", @"Edit > Copy", @"Edit > Cut", @"-",
      @"File > Label"
    ]];
    [list replaceObjectsInRange:NSMakeRange([list indexOfObject:@"File > Duplicate"], 0)
           withObjectsFromArray:GWArchiveMenuPaths(items, first.name)];
    paths = list;
  }
  for (NSString *path in paths) {
    if ([path isEqualToString:@"-"]) {
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      continue;
    }
    /* The applications of the items, built for them (T-034). */
    if ([path isEqualToString:@"Open With"]) {
      NSMenuItem *openWith = [GWOpenWith menuItemForPaths:[items valueForKey:@"path"]];
      if (openWith != nil) {
        [menu addItem:openWith];
      }
      continue;
    }
    NSMenuItem *item = [path hasPrefix:@"Compress"]
                           ? [GWCommandTable itemForPath:@"File > Compress" title:path]
                           : [GWCommandTable itemForPath:path title:nil];
    if (item == nil) {
      continue;
    }
    if (sel_isEqual([item action], @selector(openAsFolder:)) &&
        !([items count] == 1 && [GWOperations isPackage:[[items firstObject] path]])) {
      continue;
    }
    /* Only an alias or a link has an original to show (S-ALIAS-205). */
    if (sel_isEqual([item action], @selector(showOriginal:)) &&
        ![self validateAction:[item action]]) {
      continue;
    }
    [item setTarget:self];
    for (NSMenuItem *sub in [[item submenu] itemArray]) {
      [sub setTarget:self];
    }
    [menu addItem:item];
  }
  /* Extensions add to the menu of a selection (S-EXT-020). */
  if (items != nil) {
    [[GWExtensionsManager sharedManager] appendItemsToMenu:menu
                                                  forPaths:[items valueForKey:@"path"]];
  }
  return menu;
}

- (NSString *)collectionFolderPath
{
  return _path;
}

/* (T-035) A list of results is not a folder (S-SRCH-402). */
- (BOOL)collectionRefusesDrops
{
  return [_search isActive];
}

- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
  [_iconLayout moveItems:items by:offset];
}

- (void)collectionShowFolder:(NSString *)path
{
  [self showFolder:path selecting:nil];
}

- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point
{
  if ([_viewType isEqualToString:GWViewTypeIcon]) {
    [_iconLayout expectNames:names atPoint:point];
    _positionsChanged = YES;
  }
}

- (void)iconLayoutDidMoveItems
{
  /* While kept arranged the icon goes back to its place and the stored
   * positions stay, so turning the arrangement off brings them back. */
  if ([self arrangementKey] >= 0) {
    _iconLayout.storedPlaces = _state.iconPositions;
    [_iconLayout reloadItems];
    return;
  }
  [self positionsMoved];
}

/* After a drag or a Clean Up the new positions are written as one batch
 * once the event is over (S-VIEW-035 a), not only when the window closes,
 * so other programs and a crash see them. */
- (void)positionsMoved
{
  _positionsChanged = YES;
  [self touch];
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(saveMovedPositions)
                                             object:nil];
  [self performSelector:@selector(saveMovedPositions) withObject:nil afterDelay:0];
}

- (void)saveMovedPositions
{
  if (!_closing) {
    [self saveState];
  }
}

- (void)listLayoutDidChangeSort:(GWListLayout *)list
{
  /* A search sorts on its own; the folder's columns stay (S-SRCH-403). */
  if ([_state storeListSortColumn:list.sortColumn
                          columns:[list effectiveColumns]
                   whileSearching:[_search isActive]]) {
    [self updateChrome];
  }
  [self touch];
}

- (void)listLayoutDidChangeRows:(GWListLayout *)list
{
  [self refreshFolderSizes];
  [self updateChrome];
  [self touch];
}

- (void)columnLayout:(GWColumnLayout *)layout
          showFolder:(NSString *)folder
           selecting:(NSString *)name
{
  if (_spatial) {
    /* A spatial window keeps its folder; the column view only selects. */
    return;
  }
  [self showFolder:folder selecting:name != nil ? @[ name ] : @[] followingStyle:NO];
}

- (NSDragOperation)dragFromChrome:(id<NSDraggingInfo>)info
                       overFolder:(NSString *)path
                           inView:(NSView *)view
                             rect:(NSRect)rect
{
  [[GWSpringLoader sharedLoader]
      dragOverCollection:_collection
                   place:[GWItem itemAtPath:path]
                   paths:[[info draggingPasteboard] propertyListForType:NSFilenamesPboardType]
                    view:view
                    rect:rect];
  return [_collection operationForDrag:info ontoFolder:path];
}

- (BOOL)dropFromChrome:(id<NSDraggingInfo>)info intoFolder:(NSString *)path
{
  return [_collection performDrag:info ontoFolder:path];
}

- (void)showFolderFromChrome:(NSString *)path
{
  [self showFolder:path selecting:nil];
}

/* (T-036) The built-in searches look through the home folder (S-SRCH-505),
 * so the window shows it first and the search leaves back to it. */
- (void)showSearchFromChrome:(GWSearchSpec *)spec title:(NSString *)title
{
  [self leaveSearch];
  [self showFolder:spec.scope selecting:nil];
  [self showSavedSearch:spec title:title];
}

#pragma mark - Validation

- (BOOL)validateAction:(SEL)action
{
  /* Every menu item is validated on every event: each answer reads only
   * what it needs, and never the whole selection of a large folder. */
  /* Nothing in the Trash is opened, duplicated or given an alias, and no
   * folder is made there, as in the old application. */
  if ((sel_isEqual(action, @selector(openSelection:)) ||
       sel_isEqual(action, @selector(duplicate:)) || sel_isEqual(action, @selector(makeAlias:)) ||
       sel_isEqual(action, @selector(newFolder:)) || sel_isEqual(action, @selector(extract:)) ||
       sel_isEqual(action, @selector(mountArchive:))) &&
      [[GWOperations sharedOperations] isInTrash:_path]) {
    return NO;
  }
  if (sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(copy:)) ||
      sel_isEqual(action, @selector(duplicate:)) || sel_isEqual(action, @selector(moveToTrash:)) ||
      sel_isEqual(action, @selector(compress:)) || sel_isEqual(action, @selector(setLabel:)) ||
      sel_isEqual(action, @selector(openSelection:)) ||
      sel_isEqual(action, @selector(deleteImmediately:))) {
    return [_collection hasSelectedItems];
  }
  /* One archive, read from the selection's first item only (S-OPS-702). */
  if (sel_isEqual(action, @selector(extract:)) || sel_isEqual(action, @selector(mountArchive:))) {
    GWItem *only =
        _collection.selection.count == 1 ? [[_collection selectedItemsUpTo:1] firstObject] : nil;
    return GWIsExtractableItem(only) &&
           (sel_isEqual(action, @selector(extract:)) || GWIsMountableArchivePath(only.path));
  }
  if (sel_isEqual(action, @selector(lookInside:))) {
    /* The menu item is always on offer, and shows the folder itself with
     * nothing selected (S-LOOK-011). */
    return YES;
  }
  if (sel_isEqual(action, @selector(openAsFolder:))) {
    /* Any one folder, as in the old application; the context menu offers it
     * for a package only (see -collectionMenuForItems:). */
    return [_collection pathOfOnlySelectedFolder] != nil;
  }
  if (sel_isEqual(action, @selector(paste:))) {
    return [GWOperations hasPasteContent] && _model.takesItems;
  }
  if (sel_isEqual(action, @selector(newFolder:))) {
    return _model.takesItems;
  }
  if (sel_isEqual(action, @selector(goBack:))) {
    return [_search isActive] || (!_spatial && [_history canStep:-1 searchActive:NO]);
  }
  if (sel_isEqual(action, @selector(goForward:))) {
    return !_spatial && [_history canStep:1 searchActive:[_search isActive]];
  }
  if (sel_isEqual(action, @selector(goToEnclosingFolder:))) {
    return ![_path isEqualToString:@"/"];
  }
  if (sel_isEqual(action, @selector(cleanUp:)) || sel_isEqual(action, @selector(cleanUpBy:)) ||
      sel_isEqual(action, @selector(arrangeLogically:)) /* (T-037) */) {
    return [_viewType isEqualToString:GWViewTypeIcon];
  }
  if (sel_isEqual(action, @selector(viewAsFlow:))) {
    return !_spatial && ItemFlowBuiltIn();
  }
  /* A spatial window has no sidebar to show or hide, nor a toolbar to
   * customize; the sidebar waits while the toolbar is hidden (S-VIEW-301).
   * Show Toolbar and Hide Toolbar are always there (S-VIEW-304). */
  if (sel_isEqual(action, @selector(toggleSidebar:)) ||
      sel_isEqual(action, @selector(customizeToolbar:))) {
    return [self toolbarShown];
  }
  if (sel_isEqual(action, @selector(ejectSelection:))) {
    return [_collection hasSelectedItems];
  }
  if (sel_isEqual(action, @selector(makeAlias:))) {
    return [_collection hasSelectedItems] && _model.takesItems;
  }
  if (sel_isEqual(action, @selector(showOriginal:))) {
    /* Not +[GWAlias canShowOriginalForPaths:], which reads the file. */
    NSArray *chosen = [_collection selectedItemsUpTo:2];
    return [chosen count] == 1 && [[chosen firstObject] isAlias];
  }
  return [self respondsToSelector:action];
}

- (BOOL)validateToolbarAction:(SEL)action
{
  /* The menu's Get Info also works on the folder itself; the toolbar's
   * button needs a selection (S-VIEW-311). */
  if (sel_isEqual(action, @selector(getInfo:))) {
    return [_collection hasSelectedItems];
  }
  /* The button needs a selection; closing always wins, whatever is
   * selected (S-LOOK-001). */
  if (sel_isEqual(action, @selector(lookInside:))) {
    return [_collection hasSelectedItems] || ([GWLookInsidePanel sharedPreviewPanelExists] &&
                                              [[GWLookInsidePanel sharedPreviewPanel] isOpen]);
  }
  return [self validateAction:action];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  SEL action = [item action];
  NSInteger state = NSOffState;
  if (sel_isEqual(action, @selector(viewAsIcons:))) {
    state = [_viewType isEqualToString:GWViewTypeIcon];
  }
  else if (sel_isEqual(action, @selector(viewAsList:))) {
    state = [_viewType isEqualToString:GWViewTypeList];
  }
  else if (sel_isEqual(action, @selector(viewAsColumns:))) {
    state = [_viewType isEqualToString:GWViewTypeColumn];
  }
  else if (sel_isEqual(action, @selector(viewAsFlow:))) {
    state = [_viewType isEqualToString:GWViewTypeFlow];
  }
  else if (sel_isEqual(action, @selector(togglePathBar:))) {
    state = GlobalFlag(ShowPathBarKey);
  }
  else if (sel_isEqual(action, @selector(toggleStatusBar:))) {
    state = GlobalFlag(ShowStatusBarKey);
  }
  else if (sel_isEqual(action, @selector(toggleSidebar:))) {
    state = GlobalFlag(ShowSidebarKey);
  }
  else if (sel_isEqual(action, @selector(compress:))) {
    [item setTitle:[GWCommandTable compressTitleForCount:_collection.selection.count
                                               firstName:[[[_collection selectedItemsUpTo:1]
                                                             firstObject] name]]];
  }
  else if (sel_isEqual(action, @selector(toggleToolbar:))) {
    [item setTitle:_spatial ? GWLocalized(@"Show Toolbar", @"menu item")
                            : GWLocalized(@"Hide Toolbar", @"menu item")];
  }
  else if (sel_isEqual(action, @selector(togglePreview:))) {
    state = [self previewShown];
  }
  else if (sel_isEqual(action, @selector(showViewOptions:))) {
    /* The same item puts the panel away (S-PREF-300). */
    [item setTitle:[[GWViewOptionsPanel sharedPanel] isVisible]
                       ? GWLocalized(@"Hide View Options", @"menu item")
                       : GWLocalized(@"Show View Options", @"menu item")];
  }
  else if (sel_isEqual(action, @selector(makeBrowsing:))) {
    state = !_spatial;
  }
  else if (sel_isEqual(action, @selector(makeSpatial:))) {
    state = _spatial;
  }
  else if (sel_isEqual(action, @selector(sortBy:))) {
    state = [item tag] == [self checkedSortTag];
  }
  else if (sel_isEqual(action, @selector(toggleViewerFullScreen:))) {
    [item setTitle:_fullScreen ? GWLocalized(@"Exit Full Screen", @"menu item")
                               : GWLocalized(@"Enter Full Screen", @"menu item")];
  }
  else if (sel_isEqual(action, @selector(moveToTrash:))) {
    /* Inside the Trash the command puts back, and only when every item
     * can go back (S-OPS-404). */
    GWOperations *operations = [GWOperations sharedOperations];
    NSString *first = [[[_collection selectedItemsUpTo:1] firstObject] path];
    BOOL inTrash = first != nil && [operations isInTrash:first] &&
                   ![first isEqual:[[operations queue] trash].path];
    [item setTitle:inTrash ? GWLocalized(@"Put Back", @"menu item")
                           : GWLocalized(@"Move to Trash", @"menu item")];
    if (inTrash) {
      return [operations canPutBackPaths:[self selectedPaths]];
    }
  }
  [item setState:state ? NSOnState : NSOffState];
  return [self validateAction:action];
}

#pragma mark - Item Flow

- (void)flowPane:(GWFlowPane *)pane didBringItemToFront:(GWItem *)item
{
  /* The list follows the carousel (S-VIEW-344). */
  [_collection selectItems:@[ item ]];
  [_listLayout scrollItemToVisible:item];
  [self touch];
}

- (void)flowPane:(GWFlowPane *)pane openItem:(GWItem *)item
{
  /* As a double click on its row would open it. */
  [_collection selectItems:@[ item ]];
  [self collectionOpenItems:@[ item ]];
}

- (void)flowPane:(GWFlowPane *)pane passKeyDown:(NSEvent *)event
{
  NSView *list = [_listLayout documentView];
  [[self window] makeFirstResponder:list];
  [list keyDown:event];
}

- (void)flowPane:(GWFlowPane *)pane dividerAskedForHeight:(CGFloat)height done:(BOOL)done
{
  /* The pane and the list share what the two had (S-VIEW-381). */
  GWFlowStoreShare(_state, GWFlowShareForHeight(height, _flowArea));
  [self tile];
  if (done) {
    [self saveState];
  }
}

#pragma mark - Commands

- (void)openSelection:(id)sender
{
  /* Open puts a folder in a window of its own; a double click and
   * Command-Down go into it in place (S-CORE-070). */
  NSMutableArray *others = [NSMutableArray array];
  for (GWItem *selected in [_collection selectedItems]) {
    GWItem *item = [GWItemsOpeningAliases(@[ selected ]) firstObject];
    if (item == nil) {
      continue;
    }
    if (!_spatial && item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path] &&
        !GWHasPackageLayout(item.path)) {
      [_viewerOwner viewer:self openFolder:item.path];
    }
    else {
      /* The item shown, an alias as it is: the open grows from its icon,
       * and the alias is followed again where the items are opened. */
      [others addObject:selected];
    }
  }
  if ([others count] > 0) {
    [_collection openItems:others];
  }
}

- (void)openAsFolder:(id)sender
{
  GWItem *item = [[_collection selectedItems] firstObject];
  if (item == nil) {
    return;
  }
  if (_spatial) {
    [_viewerOwner viewer:self openFolder:item.path];
  }
  else {
    [self showFolder:item.path selecting:nil];
  }
}

- (void)closeViewerWindow:(id)sender
{
  [GWCloseWindowTarget([NSApp keyWindow], [self window]) performClose:sender];
}

- (void)newFolder:(id)sender
{
  /* The folder is made by the engine; it is selected and its name opened
   * for editing once it exists. */
  __weak GWViewerWindowController *weakSelf = self;
  [[GWOperations sharedOperations] newFolderIn:_path
                                    completion:^(NSString *created) {
                                      [weakSelf selectNewFolder:created];
                                    }];
}

- (void)selectNewFolder:(NSString *)created
{
  if (![[created stringByDeletingLastPathComponent] isEqual:_path]) {
    return;
  }
  [_model reload];
  [self showModelItemsAfterChange:nil];
  [[self layout] reloadItems];
  GWItem *item = [_collection itemNamed:[created lastPathComponent]];
  if (item != nil) {
    [_collection selectItems:@[ item ]];
    [_collection beginRenameOfItem:item];
  }
}

- (void)duplicate:(id)sender
{
  [[GWOperations sharedOperations] duplicatePaths:[self selectedPaths]];
}

- (void)moveToTrash:(id)sender
{
  /* Items in the Trash go back where they came from (S-OPS-404). */
  [[GWOperations sharedOperations] trashPaths:[self selectedPaths]];
}

- (void)deleteImmediately:(id)sender
{
  [[GWOperations sharedOperations] deletePaths:[self selectedPaths]];
}

- (void)compress:(id)sender
{
  [GWOperations compressPaths:[self selectedPaths]];
}

- (void)extract:(id)sender
{
  [GWOperations extractPaths:[self selectedPaths]];
}

- (void)mountArchive:(id)sender
{
  GWMountArchiveAtPath([[self selectedPaths] firstObject]);
}

- (void)lookInside:(id)sender
{
  [[GWLookInsidePanel sharedPreviewPanel] toggleForCollection:_collection sender:sender];
}

- (void)setLabel:(id)sender
{
  for (GWItem *item in [_collection selectedItems]) {
    if ([GWOperations setLabel:(GWLabel)[sender tag] ofPath:item.path]) {
      item.label = (GWLabel)[sender tag];
    }
  }
  [[self layout] refreshSelection];
}

- (void)cut:(id)sender
{
  [[GWCutSet sharedCutSet] setPaths:[NSSet setWithArray:[self selectedPaths]]];
}

- (void)copy:(id)sender
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:[self selectedPaths] forType:NSFilenamesPboardType];
  [[GWCutSet sharedCutSet] clear];
}

- (void)paste:(id)sender
{
  /* Starting the paste clears the dimming (S-CORE-100). */
  NSArray *cut = [[GWCutSet sharedCutSet] takePathsForPasteInto:_path];
  if (cut != nil) {
    if ([cut count] > 0) {
      [[GWOperations sharedOperations] transferPaths:cut
                                            toFolder:_path
                                           operation:NSDragOperationMove
                                               error:NULL];
    }
    return;
  }
  NSArray *paths = [[NSPasteboard generalPasteboard] propertyListForType:NSFilenamesPboardType];
  [[GWOperations sharedOperations] transferPaths:paths
                                        toFolder:_path
                                       operation:NSDragOperationCopy
                                           error:NULL];
}

- (void)selectAll:(id)sender
{
  [_collection.selection selectAll];
}

/* The command that shows a view type, for the toolbar's view control. */
- (SEL)actionOfViewType:(NSString *)type
{
  NSDictionary *actions = @{
    GWViewTypeIcon : @"viewAsIcons:",
    GWViewTypeList : @"viewAsList:",
    GWViewTypeColumn : @"viewAsColumns:",
    GWViewTypeFlow : @"viewAsFlow:"
  };
  return NSSelectorFromString([actions objectForKey:type] ?: @"viewAsIcons:");
}

- (void)viewAsIcons:(id)sender
{
  [self applyViewType:GWViewTypeIcon store:YES];
}

- (void)viewAsList:(id)sender
{
  [self applyViewType:GWViewTypeList store:YES];
}

- (void)viewAsColumns:(id)sender
{
  [self applyViewType:GWViewTypeColumn store:YES];
}

- (void)viewAsFlow:(id)sender
{
  [self applyViewType:GWViewTypeFlow store:YES];
}

- (void)cleanUp:(id)sender
{
  /* To the nearest free cells, in reading order. */
  [_iconLayout placeOnGridInOrder:[_iconLayout displayedItems]];
  [self positionsMoved];
}

/* (T-037) Shared by Clean Up By and Arrange Logically (S-VIEW-064). */
- (void)endArrangement
{
  if (_iconLayout.arranged) {
    [self setStateOption:@"none" forKey:@"arrangeBy" ofRecord:GWViewRecordIcons];
    [self applyIconOptions];
    [self showModelItemsAfterChange:nil];
  }
}

- (void)cleanUpBy:(id)sender
{
  /* Clean Up By places the icons once; a kept arrangement would put them
   * back, so it ends. */
  [self endArrangement]; /* (T-037) */
  [_iconLayout placeOnGridInOrder:GWSortedItems(_collection.items, (GWSortKey)[sender tag], YES)];
  [self positionsMoved];
}

/* (T-037) Arrange Logically (S-VIEW-050 to S-VIEW-066). */
- (GWLogicalArrangement *)logicalArrangement
{
  NSSize visible = [_scroll contentSize];
  CGFloat width = [NSScrollView contentSizeForFrameSize:[_scroll frame].size
                                  hasHorizontalScroller:NO
                                    hasVerticalScroller:YES
                                             borderType:[_scroll borderType]]
                      .width;
  return GWLogicalArrangementOfLayout(_iconLayout, _path, visible, width);
}

/* (T-037) One-shot: neither the sort order nor the arrangement value
 * changes, but an arrangement in force would hide the result, so it ends
 * (S-VIEW-064).  Labels first, then the positions, written at once so
 * the steps of the animation are never stored. */
- (void)arrangeLogically:(id)sender
{
  /* Taken in the order the view shows now (S-VIEW-057). */
  GWLogicalArrangement *arrangement = [self logicalArrangement];
  if (arrangement == nil) {
    return;
  }
  [self endArrangement];
  GWApplyLogicalLabels(arrangement, _collection.items);
  NSDictionary *before = [_iconLayout shownPlaces];
  _iconLayout.storedPlaces = arrangement.places;
  [_iconLayout reloadItems];
  [self positionsMoved];
  [self saveMovedPositions];
  GWAnimateIconsFromPlaces(_iconLayout, before);
}

/* (T-037) A source checkout opened for the first time looks arranged from
 * its first frame on; nothing is written, nothing labeled (S-VIEW-066). */
- (void)arrangeOnFirstOpen
{
  NSRect stored;
  if ([self getStoredFrame:&stored] || ![_viewType isEqualToString:GWViewTypeIcon] ||
      ![GWLogicalArrangement isSourceCheckout:_path]) {
    return;
  }
  NSDictionary *positions = _state.iconPositions;
  for (GWItem *item in _collection.items) {
    if ([positions objectForKey:item.name] != nil) {
      return;
    }
  }
  GWLogicalArrangement *arrangement = [self logicalArrangement];
  if (arrangement != nil) {
    _iconLayout.storedPlaces = arrangement.places;
    [_iconLayout reloadItems];
  }
}

- (void)sortBy:(id)sender
{
  NSInteger tag = [sender tag];
  if (tag == GWCommandTagNone) {
    [self setViewOption:@"none" forKey:@"arrangeBy" ofRecord:GWViewRecordIcons];
    return;
  }
  /* The list is sorted by its column, as a click on the header would. */
  NSString *code = [[SortKeyNames() allKeysForObject:@(tag)] firstObject];
  if ([_viewType isEqualToString:GWViewTypeList]) {
    [self setListSortColumn:code];
    return;
  }
  /* Kept for this window's folder only, not for the shared model
   * (S-VIEW-016). */
  [self setViewOption:code forKey:@"arrangeBy" ofRecord:GWViewRecordIcons];
}

- (void)togglePathBar:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:!GlobalFlag(ShowPathBarKey) forKey:ShowPathBarKey];
  [[NSNotificationCenter defaultCenter] postNotificationName:BarsChangedNotification object:nil];
}

- (void)toggleSidebar:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:!GlobalFlag(ShowSidebarKey) forKey:ShowSidebarKey];
  [[NSNotificationCenter defaultCenter] postNotificationName:BarsChangedNotification object:nil];
}

/* The window turns into one of the other kind: no toolbar is a spatial
 * window, a toolbar a browsing one (S-VIEW-304). */
- (void)toggleToolbar:(id)sender
{
  [_viewerOwner viewer:self setToolbarShown:_spatial];
}

- (void)toggleStatusBar:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:!GlobalFlag(ShowStatusBarKey)
                                          forKey:ShowStatusBarKey];
  [[NSNotificationCenter defaultCenter] postNotificationName:BarsChangedNotification object:nil];
}

- (void)togglePreview:(id)sender
{
  /* Per view type (S-VIEW-215). */
  [[GWSettings sharedSettings] setShowsPreview:![self previewShown] forViewType:_viewType];
  [self tile];
  [self updateChrome];
  [self touch];
}

- (void)makeBrowsing:(id)sender
{
  if (_spatial) {
    [_viewerOwner viewer:self switchToSpatial:NO];
  }
}

- (void)makeSpatial:(id)sender
{
  if (!_spatial) {
    [_viewerOwner viewer:self switchToSpatial:YES];
  }
}

- (void)showViewOptions:(id)sender
{
  GWViewOptionsPanel *panel = [GWViewOptionsPanel sharedPanel];
  /* The same key puts it away again (S-PREF-300). */
  if ([panel isVisible]) {
    [panel close];
    return;
  }
  [panel followViewer:self];
  /* Key, so that Close Window closes it and not this window. */
  [panel makeKeyAndOrderFront:sender];
}

- (void)toggleViewerFullScreen:(id)sender
{
  /* The window manager decides and restores the earlier frame itself on
   * leaving (S-VIEW-335); without one nothing changes. */
  if ([GWViewerEffects setFullScreen:!_fullScreen ofWindow:[self window]]) {
    _fullScreen = !_fullScreen;
    [self touch];
  }
}

- (void)goBack:(id)sender
{
  [self stepHistory:-1];
}

- (void)goForward:(id)sender
{
  [self stepHistory:1];
}

- (void)stepHistory:(NSInteger)step
{
  /* A search is one step: Back shows the folder again (S-SRCH-003). */
  if ([_search isActive] && step < 0) {
    [self leaveSearch];
    return;
  }
  NSInteger position = [_history positionAfterStep:step];
  if (position < 0 || position >= (NSInteger)[[_history items] count]) {
    return;
  }
  [_history setPosition:position];
  [self showFolder:[_history currentItem] selecting:nil];
}

#pragma mark - History window

- (NSArray *)historyPaths
{
  return [[_history items] copy];
}

- (NSInteger)historyPosition
{
  return [_history position];
}

- (void)goToHistoryPosition:(NSInteger)position
{
  if (_spatial || position < 0 || position >= (NSInteger)[[_history items] count]) {
    return;
  }
  [_history setPosition:position];
  [self showFolder:[_history currentItem] selecting:nil];
  /* The position moves even when the folder is the one shown already. */
  [[NSNotificationCenter defaultCenter] postNotificationName:GWHistoryDidChangeNotification
                                                      object:self];
}

- (void)goToEnclosingFolder:(id)sender
{
  NSString *parent = [_path stringByDeletingLastPathComponent];
  if (_spatial) {
    [_viewerOwner viewer:self openFolder:parent];
  }
  else {
    [self showFolder:parent selecting:@[ [_path lastPathComponent] ]];
  }
}

- (void)customizeToolbar:(id)sender
{
  [_toolbar customize];
}

/* The folders from here up to the root, as a pull-down. */
- (void)showPathMenu:(id)sender
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  for (NSString *path = _path;; path = [path stringByDeletingLastPathComponent]) {
    /* Each folder with its picture, the root as the system disk, as the old
     * application's menu shows them. */
    GWItem *folder = [GWItem itemAtPath:path];
    id<NSMenuItem> item = [menu addItemWithTitle:folder.displayName
                                          action:@selector(showPathFromMenu:)
                                   keyEquivalent:@""];
    [item setImage:GWIconForItem(folder, 16)];
    [item setRepresentedObject:path];
    [item setTarget:self];
    if ([path isEqualToString:@"/"]) {
      break;
    }
  }
  NSEvent *event = [NSApp currentEvent];
  if (event != nil) {
    [NSMenu popUpContextMenu:menu withEvent:event forView:sender];
  }
}

- (void)showPathFromMenu:(NSMenuItem *)item
{
  [self showFolder:[item representedObject] selecting:nil];
}

- (void)ejectSelection:(id)sender
{
  [_viewerOwner viewer:self ejectPaths:[self selectedPaths]];
}

- (void)showActionMenu:(id)sender
{
  /* Opened by the press, with its top left corner at the pointer, as the
   * button does when the mouse goes down (S-VIEW-311). */
  NSEvent *event = [NSApp currentEvent];
  if (event != nil) {
    [NSMenu popUpContextMenu:[self actionMenu]
                   withEvent:event
                     forView:[sender isKindOfClass:[NSView class]] ? sender
                                                                   : [[self layout] documentView]];
  }
}

#pragma mark - Search

- (void)find:(id)sender
{
  NSTextField *field = [self beginSearch];
  [field setStringValue:@""];
  [[self window] makeFirstResponder:field];
}

/* A search of the shown folder, nothing to find yet; answers the field the
 * user types into. */
- (NSTextField *)beginSearch
{
  if (_search == nil) {
    _search = [[GWSearchController alloc] initWithHost:self];
  }
  if (![_search isActive]) {
    _viewTypeBeforeSearch = [_viewType copy];
  }
  [_search beginInFolder:_path];
  [[[self window] contentView] addSubview:_search.bar];
  NSTextField *field = [_toolbar searchField];
  if (field == nil) {
    [_search addBarField];
    field = _search.barField;
  }
  /* Results show as a list with a Where column (S-SRCH-400). */
  NSMutableDictionary *columns = [_listLayout.columns mutableCopy] ?: [NSMutableDictionary dictionary];
  [columns setObject:@{ @"visible" : @YES, @"index" : @100 } forKey:@"where"];
  _listLayout.columns = columns;
  [self applyViewType:GWViewTypeList store:NO];
  [self searchDidChange];
  return field;
}

- (void)showSavedSearch:(GWSearchSpec *)spec title:(NSString *)title
{
  _savedSearchPath = nil;
  [self find:nil];
  [_search showSavedSpec:spec title:title];
  [([_toolbar searchField] ?: _search.barField) setStringValue:[_search specText] ?: @""];
  [self searchDidChange];
}

- (NSString *)searchFolderPath
{
  return _path;
}

- (void)searchDidChange
{
  if (![_search isActive]) {
    return;
  }
  [[self window] setTitle:[_search windowTitle]];
  [self showModelItemsAfterChange:nil];
  [self tile];
  [self updateChrome];
  [self touch];
}

- (void)searchShouldEnd
{
  [self leaveSearch];
}

/* Back to the folder and the view it showed, selection cleared and the
 * field emptied (S-SRCH-002). */
- (void)leaveSearch
{
  if (![_search isActive]) {
    return;
  }
  /* The keyboard goes back to the items from the search field, its cancel
   * button or a toolbar button such as Back, so typing selects by name
   * again (S-VIEW-318); a part of the window that holds it keeps it. */
  NSView *content = [[self window] contentView];
  id focus = [[self window] firstResponder];
  BOOL refocus = [_search.barField currentEditor] != nil ||
                 !([focus isKindOfClass:[NSView class]] && [focus isDescendantOf:content]);
  [_search end];
  _savedSearchPath = nil;
  [[_toolbar searchField] setStringValue:@""];
  [[self window] setTitle:[self titleForPath:_path]];
  [self applyListOptions];
  [self showModelItemsAfterChange:nil];
  [_collection selectItems:@[]];
  [self applyViewType:_viewTypeBeforeSearch ?: _viewType store:NO];
  if (refocus && !_closing) {
    [[self window] makeFirstResponder:[[self layout] documentView]];
  }
  [self touch];
}

#pragma mark - Window delegate

- (void)windowDidBecomeKey:(NSNotification *)note
{
  [_viewerOwner viewerDidBecomeActive:self];
  GWViewOptionsPanel *panel = [GWViewOptionsPanel sharedPanel];
  if ([panel isVisible]) {
    [panel followViewer:self];
  }
  [[self layout] refreshSelection];
  [self touch];
}

- (void)windowDidResignKey:(NSNotification *)note
{
  [[self layout] refreshSelection];
}

- (void)windowDidResize:(NSNotification *)note
{
  [self windowFrameDidChange];
  [self tile];
}

- (void)windowDidMove:(NSNotification *)note
{
  [self windowFrameDidChange];
}

- (void)windowFrameDidChange
{
  if (_shownAt != nil && -[_shownAt timeIntervalSinceNow] > SettleTime) {
    _frameChanged = YES;
  }
  [self touch];
}

- (void)windowWillClose:(NSNotification *)note
{
  if (_closing) {
    return;
  }
  _closing = YES;
  [_toolbar endCustomizing];
  /* The search field's editing ends while the field is there; the toolkit
   * would end it while freeing the toolbar, after the field. */
  if ([[_toolbar searchField] currentEditor] != nil) {
    [[self window] makeFirstResponder:nil];
  }
  /* While still mapped (S-VIEW-338). */
  [GWViewerEffects closeWindow:[self window] intoScreenRect:[self closeTarget]];
  [_effects stop];
  /* The carousel's subwindow is freed while the window's own X window is
   * there: once that is gone with its children, freeing it is an X error. */
  [self showFlowPane:NO];
  [self forgetFolderSizes];
  [_collection endRename:YES];
  [self leaveSearch];
  [self saveState];
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  _chromePending = NO;
  _previewPending = NO;
  _changeDeferred = NO;
  [self stopWatchingStore];
  [_model removeObserver:self];
  [_viewerOwner viewerWillClose:self];
  [self releaseItems];
  /* The folder's items are freed with the window; glibc keeps that memory
   * unless asked, so it goes back to the system once the application is
   * idle (S-PLAT-650). */
  [[GWIdleHeapTrim sharedTrimmer] requestTrim];
}

/* A closed window holds nothing of its folder: the items, the layouts'
 * rows and what was asked of the decoration queue for them go now, not
 * when the last reference to the window does (S-VIEW-434). */
- (void)releaseItems
{
  [_collection forgetItems];
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];
  [_columnLayout releaseColumns];
  for (id<GWLayoutView> layout in @[ _iconLayout, _listLayout ]) {
    [layout reloadItems];
    [queue cancelClient:layout];
  }
  _wantedNames = nil;
  _shownModelItems = nil;
  _arrangedItems = nil;
  _sizedPaths = nil;
  _model = nil;
}

@end
