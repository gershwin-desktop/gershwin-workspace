/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockWindowController.h"
#import "GWAppDelegate.h"
#import "GWAppIdentity.h"
#import "GWDesktopWindowController.h"
#import "GWDockAdoption.h"
#import "GWDockAppControl.h"
#import "GWDockBadge.h"
#import "GWDockBounce.h"
#import "GWDockHiddenWindows.h"
#import "GWDockLabel.h"
#import "GWDockLiveness.h"
#import "GWDockPrograms.h"
#import "GWDockRunningMark.h"
#import "GWDockStack.h"
#import "GWDockTile.h"
#import "GWDockWindowMatch.h" /* (T-035) */
#import "GWImageDrawing.h"
#import "GWInteractionRules.h"
#import "GWLauncher.h"
#import "GWLinkArrow.h"
#import "GWLocalization.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWPanelMetrics.h"
#import "GWPreferencesWindow.h"
#import "GWVolumePictures.h"
#import <GNUstepGUI/GSDisplayServer.h>
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>

#include <signal.h>
#include <unistd.h>

/* Tile metrics in points (S-DOCK-008). */
static const CGFloat RestIcon = 48;
static const CGFloat SmallestIcon = 16;
static const CGFloat IconStep = 4;
/* (T-039) A tile is the icon with this much room on every side: 64 points
 * at rest, and the running dot sits in the room under the icon
 * (S-DOCK-008). */
static const CGFloat Pad = 8;
/* (T-039) The look of the Modern bar (S-DOCK-053). */
static const CGFloat BarRadius = 6;
static const CGFloat DividerLength = 12;
/* Magnification (S-DOCK-048 to S-DOCK-052). */
static const CGFloat DefaultLargeIcon = 96;
static const CGFloat LargestIcon = 128;
static const CGFloat Spread = 4;
static const NSTimeInterval EaseTime = 0.2;
/* As long as the desktop waits for a changed screen to settle. */
static const NSTimeInterval ScreenSettleDelay = 0.5;
static const NSTimeInterval FrameInterval = 1.0 / 30;
static const NSTimeInterval SlowReadInterval = 0.25;
/* How long after the last sign of the pointer on the Dock the frames keep
 * coming, so its first reading is taken (S-DOCK-052). */
static const NSTimeInterval PointerLinger = 0.5;
static const CGFloat NearDistance = 120;
/* The bar of the Classic style, and the 3D shelf's measures: its height,
 * where its front face ends, how far its back edge is drawn in, and how
 * far icons stand above the screen edge on it (S-DOCK-053). */
static const CGFloat ClassicWhite = 0.6;
static const CGFloat ShelfHeight = 26;
static const CGFloat ShelfFront = 7;
static const CGFloat ShelfSlant = 16;
static const CGFloat ShelfLift = 9;
/* How often the processes of running tiles are checked as a fallback. */
static const NSTimeInterval LivenessInterval = 1.0;
/* How often the windows of a bouncing tile are looked for besides the
 * changes of the window manager's list. */
static const NSTimeInterval BounceLookInterval = 0.5;
static const CGFloat DragThreshold = 4;
/* How long an application gets to answer the request to unhide. */
static const NSTimeInterval AskTimeout = 1.5;

/* Defaults keys (S-DOCK-003, S-DOCK-006, S-DOCK-017, S-DOCK-031, S-DOCK-048). */
static NSString *const PositionKey = @"dockposition";
static NSString *const HiddenKey = @"hidedock";
static NSString *const MagnifyKey = @"dockmagnification";
static NSString *const LargeSizeKey = @"docklargesize";
static NSString *const StyleKey = @"dockstyle";
static NSString *const ApplicationsKey = @"applications";
static NSString *const FoldersKey = @"folders";
static NSString *const StacksKey = @"folderstacks";
static NSString *const SpringKey = @"SpringLoadedFolders";
static NSString *const LiveMiniaturesKey = @"GWDockLiveMiniatures";
static NSString *const MiniatureLimitKey = @"GWDockLiveMiniatureLimit";
/* On a client window the Dock put away for a Hide; it lives as long as the
 * window does, so a Dock that starts later finds it (S-DOCK-071). */
static NSString *const PutAwayProperty = @"_WORKSPACE_DOCK_PUT_AWAY";
static const NSInteger DefaultMiniatureLimit = 8;
/* A name label waits for the pointer to rest (S-DOCK-056); a new tile
 * grows in (S-DOCK-044). */
static const NSTimeInterval LabelDelay = 0.35;
static const NSTimeInterval GrowTime = 0.3;
/* How long a sprung tile flashes before it opens (S-DOCK-043). */
/* The longest the Dock waits for the running applications (S-DOCK-062). */
static const NSTimeInterval StartupWait = 1.5;
static const NSTimeInterval FlashTime = 0.25;

/* Declared by the toolkit's implementation but not by its header. */
@interface NSApplication (GWDockTile)
- (NSDockTile *)dockTile;
@end

/* Named as an application bundle; the file is not looked at. */
static BOOL IsApplicationBundleName(NSString *path)
{
  return [[path pathExtension] isEqualToString:@"app"];
}

static BOOL IsApplicationPath(NSString *path)
{
  BOOL folder = NO;
  return [[path pathExtension] isEqualToString:@"app"] &&
         [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder;
}

/* How far apart the clicks of a double click may be.  GNUstep's NSEvent
 * answers 0; its X back end counts clicks with GSDoubleClickTime, in
 * milliseconds, 300 when unset or below 200. */
static NSTimeInterval DoubleClickInterval(void)
{
  NSTimeInterval interval = [NSEvent doubleClickInterval];
  if (interval > 0) {
    return interval;
  }
  NSInteger time = [[NSUserDefaults standardUserDefaults] integerForKey:@"GSDoubleClickTime"];
  return (time < 200 ? 300 : time) / 1000.0;
}

/* What the Dock keeps and launches: an application or a program file (S-DOCK-068). */
static BOOL IsLaunchable(NSString *path)
{
  return IsApplicationPath(path) || [GWLauncher isProgramFile:path];
}

/* Whether a drop on tile keeps the paths after it (S-DOCK-038): applications
 * after an application tile, where any other file is a document for it
 * (S-DOCK-042), and program files too after the Workspace tile. */
static BOOL (*KeptAfter(GWDockTile *tile))(NSString *)
{
  return tile == nil                          ? NULL
         : tile.kind == GWDockTileWorkspace   ? IsLaunchable
         : tile.kind == GWDockTileApplication ? IsApplicationPath
                                              : NULL;
}

static BOOL IsPlainFolder(NSString *path)
{
  BOOL folder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder &&
         ![GWOperations isPackage:path];
}

#pragma mark - Window and view

/* Never key or main: a click on the Dock leaves the focus where it is
 * (S-DOCK-001). */
/* What the Dock asks of a GNUstep application on the name it serves.  All
 * one way, so the Dock never waits while the application answers: Quit
 * may ask about unsaved documents first. */
@protocol GWDockApplicationRequests
- (oneway void)hide:(id)sender;
- (oneway void)unhide:(id)sender;
- (oneway void)terminate:(id)sender;
@end

@interface GWDockPanel : NSPanel
/* Told of every pointer event the window gets (S-DOCK-052). */
@property (nonatomic, weak) GWDockWindowController *controller;
@end

@interface GWDockWindowController ()
- (void)pointerDidShow;
@end

@implementation GWDockPanel

/* The pointer on the Dock is learned from the events of its window; a
 * Dock at rest asks the server nothing (S-DOCK-052). */
- (void)sendEvent:(NSEvent *)event
{
  NSEventType type = [event type];
  if (type == NSMouseMoved || type == NSLeftMouseDown || type == NSRightMouseDown ||
      type == NSLeftMouseDragged || type == NSLeftMouseUp || type == NSScrollWheel) {
    [_controller pointerDidShow];
  }
  [super sendEvent:event];
}

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

/* The toolkit marks a panel it orders as a dialog, which a window manager
 * may decorate and hand the focus to.  A press orders the Dock front while
 * the application is already active, with no activation after it to mark
 * the Dock again, so every ordering in marks it as the Dock (S-DOCK-001). */
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)other
{
  [super orderWindow:place relativeTo:other];
  if (place == NSWindowOut) {
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:self];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
}

@end

@class GWDockView;

@interface GWDockWindowController ()
- (void)drawTilesInView:(GWDockView *)view dirty:(NSRect)dirty;
- (void)pressAt:(NSPoint)point;
- (void)dragTo:(NSPoint)point;
- (void)releaseAt:(NSPoint)point clicks:(NSInteger)clicks;
- (NSMenu *)menuAt:(NSPoint)point;
- (void)setMenuOpen:(BOOL)open;
- (NSPoint)menuLocationFor:(NSMenu *)menu at:(NSPoint)point;
- (void)dragEnded;
- (NSDragOperation)dropOperation:(id<NSDraggingInfo>)info;
- (BOOL)performDrop:(id<NSDraggingInfo>)info;
- (NSView *)desktopViewForDrag:(id<NSDraggingInfo>)info;
@end

/* A drag over the Dock's window as the window of another view sees it: the
 * same drag at the same point of the screen, in that window's coordinates.
 * Everything else is asked of the drag itself. */
@interface GWRelayedDrag : NSProxy
- (instancetype)initWithDrag:(id<NSDraggingInfo>)drag from:(NSWindow *)from to:(NSWindow *)to;
@end

@implementation GWRelayedDrag {
  id<NSDraggingInfo> _drag;
  NSWindow *_window;
  NSPoint _location;
}

- (instancetype)initWithDrag:(id<NSDraggingInfo>)drag from:(NSWindow *)from to:(NSWindow *)to
{
  _drag = drag;
  _window = to;
  _location = [to convertScreenToBase:[from convertBaseToScreen:[drag draggingLocation]]];
  return self;
}

- (NSPoint)draggingLocation
{
  return _location;
}

- (NSWindow *)draggingDestinationWindow
{
  return _window;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector
{
  return [(NSObject *)_drag methodSignatureForSelector:selector];
}

- (void)forwardInvocation:(NSInvocation *)invocation
{
  [invocation invokeWithTarget:_drag];
}

@end

@interface GWDockView : NSView
@property (nonatomic, weak) GWDockWindowController *controller;
@end

@implementation GWDockView {
  /* The desktop's view while a drag beside the bar is handed to it. */
  NSView *_relayTarget;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
  }
  return self;
}

- (BOOL)isOpaque
{
  return NO;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [_controller drawTilesInView:self dirty:dirty];
}

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
}

- (void)mouseDown:(NSEvent *)event
{
  [_controller pressAt:[self localPoint:event]];
}

- (void)mouseDragged:(NSEvent *)event
{
  [_controller dragTo:[self localPoint:event]];
}

- (void)mouseUp:(NSEvent *)event
{
  [_controller releaseAt:[self localPoint:event] clicks:[event clickCount]];
}

/* Beside the bar, not at the pointer: against the screen edge the menu
 * would be pushed back under the pointer (S-DOCK-035). */
- (void)rightMouseDown:(NSEvent *)event
{
  NSPoint point = [self localPoint:event];
  NSMenu *menu = [_controller menuAt:point];
  if (menu != nil) {
    [_controller setMenuOpen:YES];
    GWDockPopUpMenu(menu, [_controller menuLocationFor:menu at:point], self);
    [_controller setMenuOpen:NO];
  }
}

/* Beside its bar the window is not there for the user (S-DOCK-005), but
 * the toolkit offers a drag to a window wherever in it the pointer is; a
 * drag there is the desktop's, handed on as the desktop would see it. */
- (id<NSDraggingInfo>)relayed:(id<NSDraggingInfo>)info to:(NSView *)target
{
  return (id<NSDraggingInfo>)[[GWRelayedDrag alloc] initWithDrag:info
                                                            from:[self window]
                                                              to:[target window]];
}

/* The drag leaves whichever took it so far: the desktop or the Dock. */
- (void)leaveDrag:(id<NSDraggingInfo>)info
{
  if (_relayTarget != nil) {
    [_relayTarget draggingExited:[self relayed:info to:_relayTarget]];
    _relayTarget = nil;
  }
  else {
    [_controller dragEnded];
  }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  /* A drag brings no pointer events of its own to the window. */
  [_controller pointerDidShow];
  _relayTarget = nil;
  NSView *target = [_controller desktopViewForDrag:info];
  if (target != nil) {
    _relayTarget = target;
    return [target draggingEntered:[self relayed:info to:target]];
  }
  return GWAnswerForDrag(info, [_controller dropOperation:info]);
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  [_controller pointerDidShow];
  NSView *target = [_controller desktopViewForDrag:info];
  if (target != _relayTarget) {
    [self leaveDrag:info];
    if (target != nil) {
      _relayTarget = target;
      return [target draggingEntered:[self relayed:info to:target]];
    }
  }
  if (target != nil) {
    return [target draggingUpdated:[self relayed:info to:target]];
  }
  return GWAnswerForDrag(info, [_controller dropOperation:info]);
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  NSView *target = [_controller desktopViewForDrag:info];
  if (target != nil) {
    _relayTarget = nil;
    id<NSDraggingInfo> relayed = [self relayed:info to:target];
    /* Asked as the toolkit asks a destination: the steps it implements. */
    if ([target respondsToSelector:@selector(prepareForDragOperation:)] &&
        ![target prepareForDragOperation:relayed]) {
      return NO;
    }
    BOOL done = [target performDragOperation:relayed];
    if (done && [target respondsToSelector:@selector(concludeDragOperation:)]) {
      [target concludeDragOperation:relayed];
    }
    return done;
  }
  BOOL done = [_controller performDrop:info];
  [_controller dragEnded];
  return done;
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
  [self leaveDrag:info];
}

@end

#pragma mark - Controller

@interface GWDockWindowController () <GWFolderModelObserver, GWDockIconDelegate, GWDockStackOwner,
                                      GWLiveMiniaturesDelegate>
@end

@implementation GWDockWindowController {
  GWDockView *_view;
  NSMutableArray *_tiles;
  NSMutableSet *_hiddenPids; /* applications that do not report hiding */
  GWMonitors *_monitors;
  GWFolderModel *_trashModel;
  /* The models of the folders shown as a stack, by path (S-DOCK-045). */
  NSMutableDictionary *_pileModels;
  BOOL _trashShowsEject; /* a drag of disks is over the Dock (S-DOCK-040) */

  /* Settings as last applied. */
  GWScreenEdge _edge;
  BOOL _hidden;
  BOOL _magnify;
  CGFloat _largeIcon;
  NSInteger _appliedStyle;
  /* The scale factor setting last applied (S-DESK-009). */
  double _scale;
  /* The change source's token for the preferences folder (S-DOCK-067). */
  id _prefsWatch;

  /* Geometry: the tiles in the view's coordinates (points); the part of the
   * primary monitor the Dock lies along in the toolkit's screen coordinates
   * (device pixels). */
  CGFloat _icon;
  NSRect _monitor;
  NSMutableArray *_restFrames;
  NSMutableArray *_frames;
  CGFloat _dividerAlong;
  BOOL _shown;

  /* Magnification. */
  NSTimer *_timer;
  CGFloat _progress;
  CGFloat _pointerAlong;
  BOOL _armed;
  NSPoint _lastPointer;
  NSTimeInterval _lastRead;
  BOOL _readSoon;
  NSTimeInterval _pointerShown;
  NSString *_badgeLabel;
  NSMutableDictionary *_folderWatches; /* parent folder -> watch token */
  NSTimeInterval _lastTick;
  NSTimeInterval _lastLiveness;
  GWLivenessCache *_processTree;
  NSRect _inputRect;
  /* S-DOCK-085: whether a compositing manager draws the clear parts. */
  BOOL _composited;

  /* A press on a tile, until it is a click or a drag. */
  GWDockTile *_pressed;
  NSPoint _pressPoint;
  BOOL _dragging;
  /* A tile's menu is being tracked: no label is shown over it (S-DOCK-056). */
  BOOL _menuOpen;

  /* Badges and progress of applications (S-DOCK-057). */
  GWDockIconService *_iconService;
  NSImage *_workspaceIcon;
  /* The open stack and the tile it belongs to (S-DOCK-045). */
  GWDockStack *_stack;
  GWDockTile *_stackTile;
  /* A file drag is over the Dock: it stays at rest, and where applications
   * or folders would be kept a tile's room opens (S-DOCK-039). */
  BOOL _fileDragOver;
  NSUInteger _gapIndex;
  BOOL _gapBeforeDivider;
  /* A file drag resting on a tile (S-DOCK-043). */
  GWDockTile *_springTile;
  GWDockTile *_flashTile;
  /* The window a resting drag opened. */
  NSWindow *_sprungWindow;
  /* The press began on the tile of the open stack. */
  BOOL _pressOnStack;
  /* The tile the last click opened, and when, so the second click of a
   * double click is told from a click whose first press never arrived. */
  GWDockTile *_lastClicked;
  NSTimeInterval _lastClickTime;
  /* Minimized windows shown live (S-DOCK-060, S-DOCK-061). */
  GWLiveMiniatures *_miniatures;
  /* S-PLAT-504, S-PLAT-505: the start-up scans and which one is current. */
  GWScanSchedule *_adoptionSchedule;
  NSUInteger _adoptionScan;
  /* One window worker runs at a time; a change meanwhile asks for another.
   * A scan of the schedule, not one a change asked for, plans the next. */
  BOOL _scanning, _scanAgain, _scheduledPending, _scheduledScan;
  /* The first scan was applied; until then the Dock waits to be shown
   * (S-DOCK-062). */
  BOOL _startupScanned;
  BOOL _showWaiting;
  /* When the windows of the bouncing tiles were last looked for. */
  NSTimeInterval _lastBounceLook;
  /* GWAppIdentity of each tile's file (S-DOCK-070). */
  NSMutableDictionary *_identities;
  /* The windows Hide put away, which get no miniature and are what Show
   * brings back (S-DOCK-061, S-DOCK-014). */
  GWDockHiddenWindows *_putAway;
  /* The windows marked on the X server as put away, so that a Dock that
   * starts later knows them (S-DOCK-071). */
  NSMutableSet *_markedPutAway;
  /* Windows minimized before the Dock started, shown as miniatures that
   * have no live content (S-DOCK-071), and whether they were looked for. */
  NSMutableArray *_adoptedMiniatures;
  BOOL _minimizedAdopted;
  BOOL _liveMiniatures;
  NSUInteger _miniatureLimit;
  /* The name label and the tile it is for (S-DOCK-056). */
  GWDockLabel *_label;
  GWDockTile *_labelTile;
  NSTimeInterval _labelSince;
  NSTimeInterval _labelRead;
  NSPoint _labelPointer;
  /* Tiles growing in, to when they were added (S-DOCK-044). */
  NSMapTable *_growing;
  NSArray *_dropQuestion;
  NSDragOperation _dropAnswer;
}

- (instancetype)init
{
  return [self initWithIconServiceName:GWDockIconServiceName];
}

- (instancetype)initWithIconServiceName:(NSString *)serviceName
{
  self = [super initWithWindow:nil];
  if (self == nil) {
    return nil;
  }
  _tiles = [NSMutableArray array];
  _growing = [NSMapTable strongToStrongObjectsMapTable];
  _restFrames = [NSMutableArray array];
  _frames = [NSMutableArray array];
  _edge = GWScreenEdgeBottom;
  _gapIndex = NSNotFound;
  _scale = [[GWSettings sharedSettings] scaleFactor];
  _monitors = [[GWMonitors alloc] initWithWindowServer:[GWWindowServer sharedServer]];
  GWDockPanel *panel = [[GWDockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 60)
                                                      styleMask:NSBorderlessWindowMask
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
  [panel setReleasedWhenClosed:NO];
  [panel setTitle:@"Dock"];
  [panel setHidesOnDeactivate:NO];
  [panel setFloatingPanel:YES];
  [panel setHasShadow:NO];
  [panel setOpaque:NO];
  [panel setBackgroundColor:[NSColor clearColor]];
  [panel setAcceptsMouseMovedEvents:YES];
  panel.controller = self;
  _view = [[GWDockView alloc] initWithFrame:[[panel contentView] bounds]];
  _view.controller = self;
  [_view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [panel setContentView:_view];
  [self setWindow:panel];
  /* The icon without the badge the toolkit's own tile would draw on it;
   * the Dock draws the badge itself (S-DOCK-011). */
  _workspaceIcon = [[NSApp applicationIconImage] copy];

  [self readSettings];
  [self buildTiles];
  for (GWDockTile *tile in _tiles) {
    [self updatePileOf:tile];
  }
  [self adoptRunningApplications];

  NSString *trash = [[GWTrash defaultTrash] path];
  _trashModel = [GWFolderModel modelForPath:trash];
  [_trashModel addObserver:self];
  [self updateTrashImage];

  /* Applications change their own tiles through this (S-PLAT-705). */
  _iconService = [[GWDockIconService alloc] initWithDelegate:self];
  if (![_iconService registerName:serviceName]) {
    NSLog(@"WorkspaceNext: the Dock icon service name is taken");
    _iconService = nil;
  }

  /* The window manager's list is read on a connection of its own; the
   * watch runs also while the setting is off, so turning it on needs no
   * restart. */
  _putAway = [[GWDockHiddenWindows alloc] init];
  _miniatures = [[GWLiveMiniatures alloc] initWithDisplayName:nil];
  _miniatures.delegate = self;
  [_miniatures start];

  NSNotificationCenter *workspace = [[NSWorkspace sharedWorkspace] notificationCenter];
  [workspace addObserver:self
                selector:@selector(applicationDidLaunch:)
                    name:NSWorkspaceDidLaunchApplicationNotification
                  object:nil];
  [workspace addObserver:self
                selector:@selector(applicationDidTerminate:)
                    name:NSWorkspaceDidTerminateApplicationNotification
                  object:nil];
  /* A GNUstep application's Hide Others and Show All reach every GNUstep
   * application through these; the programs that hear nothing of them
   * are hidden and shown here (S-PLAT-305). */
  [workspace addObserver:self
                selector:@selector(hideOtherApplications:)
                    name:@"GSHideOtherApplicationsNotification"
                  object:nil];
  [workspace addObserver:self
                selector:@selector(unhideAllApplications:)
                    name:@"GSUnhideAllApplicationsNotification"
                  object:nil];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  /* Every launch of the user's ends in the launcher, which says so before
   * it starts the process: the tile bounces from the request on, whoever
   * asked (S-DOCK-022, S-SHELL-104). */
  [center addObserver:self
             selector:@selector(launcherWillStart:)
                 name:GWLauncherWillStartApplicationNotification
               object:nil];
  [center addObserver:self
             selector:@selector(launcherDidStart:)
                 name:GWLauncherDidStartApplicationNotification
               object:nil];
  [center addObserver:self
             selector:@selector(defaultsChanged:)
                 name:NSUserDefaultsDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(defaultsChanged:)
                 name:GWSettingsDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(operationsActivity:)
                 name:GWOperationsActivityNotification
               object:nil];
  [center addObserver:self
             selector:@selector(screenChanged:)
                 name:NSApplicationDidChangeScreenParametersNotification
               object:nil];
  [center addObserver:self
             selector:@selector(themeDidActivate:)
                 name:GSThemeDidActivateNotification
               object:nil];
  /* The toolkit's tile has no notice of its own for a new badge; whatever
   * set one did so in a turn of the run loop that ends in this one
   * (S-DOCK-011, S-DOCK-072). */
  [center addObserver:self
             selector:@selector(applicationDidUpdate:)
                 name:NSApplicationDidUpdateNotification
               object:nil];
  [self watchPreferencesFolder];
  [self watchKeptFolders];
  [self touch];
  return self;
}

/* Another tool (the Dock pane) writes the defaults file and tells nobody.
 * The toolkit looks at the file only every half minute, so the folder is
 * watched by event and the defaults read again when it changes; they then
 * post their own change notice (S-DOCK-067). */
- (void)watchPreferencesFolder
{
  NSString *library =
      [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) firstObject];
  if (library == nil) {
    return;
  }
  _prefsWatch = [[GWFolderModel changeSource]
      watchPath:[library stringByAppendingPathComponent:@"Preferences"]
        handler:^(NSSet *names) {
          [[NSUserDefaults standardUserDefaults] synchronize];
        }];
}

- (void)dealloc
{
  if (_prefsWatch != nil) {
    [[GWFolderModel changeSource] unwatch:_prefsWatch];
  }
  for (id token in [_folderWatches allValues]) {
    [[GWFolderModel changeSource] unwatch:token];
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [_iconService unregister];
  [_miniatures stop];
  [_stack close];
  [_timer invalidate];
  [_trashModel removeObserver:self];
  for (GWFolderModel *model in [_pileModels allValues]) {
    [model removeObserver:self];
  }
  [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)touch
{
  _lastActivity = [NSDate date];
}

#pragma mark - Settings

- (void)readSettings
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id position = [defaults objectForKey:PositionKey];
  if (position != nil) {
    /* The stored codes never change; an unknown one leaves the edge
     * (S-DOCK-003). */
    switch ([position integerValue]) {
      case 0:
        _edge = GWScreenEdgeLeft;
        break;
      case 1:
        _edge = GWScreenEdgeRight;
        break;
      case 2:
        _edge = GWScreenEdgeBottom;
        break;
      default:
        break;
    }
  }
  else {
    _edge = GWScreenEdgeRight;
  }
  _hidden = [defaults boolForKey:HiddenKey];
  _magnify = [defaults objectForKey:MagnifyKey] == nil || [defaults boolForKey:MagnifyKey];
  id large = [defaults objectForKey:LargeSizeKey];
  _largeIcon = large != nil ? MIN([large doubleValue], LargestIcon) : DefaultLargeIcon;
  _appliedStyle = [self style];
  _liveMiniatures =
      [defaults objectForKey:LiveMiniaturesKey] == nil || [defaults boolForKey:LiveMiniaturesKey];
  id limit = [defaults objectForKey:MiniatureLimitKey];
  _miniatureLimit = limit != nil ? (NSUInteger)MAX(0, [limit integerValue]) : DefaultMiniatureLimit;
}

/* Another tool, the preferences or the divider menu changed a setting: it
 * is applied at once, and only a real change re-lays out (S-DOCK-006). */
- (void)defaultsChanged:(NSNotification *)note
{
  GWScreenEdge edge = _edge;
  BOOL hidden = _hidden, magnify = _magnify;
  CGFloat large = _largeIcon;
  NSInteger style = _appliedStyle;
  [self readSettings];
  /* A style needs no new layout, only a redraw (S-DOCK-067). */
  if (style != _appliedStyle) {
    [_view setNeedsDisplay:YES];
  }
  /* (T-035) A changed scale factor is laid out at once (S-DESK-009). */
  double scale = [[GWSettings sharedSettings] scaleFactor];
  BOOL rescaled = fabs(scale - _scale) > 0.001;
  _scale = scale;
  /* A switch of Show Dock ends the wait at once (S-DOCK-062). */
  if (_showWaiting && hidden != _hidden) {
    [self presentDock];
  }
  if (rescaled || edge != _edge || hidden != _hidden || magnify != _magnify ||
      large != _largeIcon) {
    _progress = 0;
    _armed = NO;
    [self layOut];
    [self show];
  }
  [self updateMiniatureTiles];
}

/* The server's geometry is read at once, but the toolkit, which turns the
 * window's frame into a place on the root by its own idea of the screen,
 * brings that up to date only after this notice: laid out at once, the
 * Dock went where the old screen had its bottom, off a root that had
 * become smaller.  So it waits for the screen to settle, as the desktop
 * does (S-DOCK-002). */
- (void)screenChanged:(NSNotification *)note
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(screenSettled)
                                             object:nil];
  [self performSelector:@selector(screenSettled) withObject:nil afterDelay:ScreenSettleDelay];
}

- (void)screenSettled
{
  [self layOut];
  /* The toolkit skips a frame equal to the one it holds, but the same
   * frame on a screen of another height is another place on the root. */
  NSWindow *window = [self window];
  [GSServerForWindow(window) placewindow:[window frame]:(int)[window windowNumber]];
}

/* The Trash and folder tiles wear the theme's pictures (Q-A-0285); an
 * application's is its own.  Fetched on the next turn of the loop, once
 * the icon caches, which observe the same notice, are emptied. */
- (void)themeDidActivate:(NSNotification *)note
{
  [self performSelector:@selector(fetchThemePictures) withObject:nil afterDelay:0];
}

- (void)fetchThemePictures
{
  for (GWDockTile *tile in _tiles) {
    [self updatePileOf:tile];
  }
  [self updateTrashImage];
}

- (NSInteger)style
{
  NSInteger style = [[NSUserDefaults standardUserDefaults] integerForKey:StyleKey];
  /* An unknown value is Classic (S-DOCK-053). */
  return (style >= 0 && style <= 2) ? style : 0;
}

#pragma mark - Tiles and persistence

- (NSImage *)imageForTile:(GWDockTile *)tile
{
  switch (tile.kind) {
    case GWDockTileWorkspace:
      return _workspaceIcon ?: [NSApp applicationIconImage];
    case GWDockTileTrash: {
      NSString *name = GWDockTrashPictureName([[GWTrash defaultTrash] isEmpty], _trashShowsEject);
      return [name isEqualToString:GWPictureEject] ? GWOwnPicture(name) : [NSImage imageNamed:name];
    }
    case GWDockTileProgram:
      return tile.image;
    default: {
      if (tile.path == nil) {
        return nil;
      }
      NSString *picture =
          GWDesktopIconPath([[GWLauncher desktopEntryOfFile:tile.path] icon],
                            GWXDGDataDirectories([[NSProcessInfo processInfo] environment]));
      NSImage *own = picture != nil ? [[NSImage alloc] initWithContentsOfFile:picture] : nil;
      return own ?: [[NSWorkspace sharedWorkspace] iconForFile:tile.path];
    }
  }
}

/* The icon of a link is its target's, with the arrow drawn over it when the
 * tile is drawn (S-DOCK-055). */
- (void)loadImageOf:(GWDockTile *)tile
{
  tile.image = [self imageForTile:tile];
  tile.isLink = tile.path != nil &&
                [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:tile.path] != nil;
}

- (NSString *)pathForApplicationNamed:(NSString *)name
{
  NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:name];
  return IsApplicationPath(path) ? path : nil;
}

/* Kept applications by position, then kept folders (S-DOCK-017,
 * S-DOCK-019).  Entries that find no application are dropped and the
 * stored list is rewritten without them. */
- (void)buildTiles
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  GWDockTile *workspace = [[GWDockTile alloc] initWithKind:GWDockTileWorkspace
                                                      name:@"Workspace"
                                                      path:[[NSBundle mainBundle] bundlePath]];
  [workspace handleLaunchEvent:GWLaunchEventDidLaunch];
  [_tiles addObject:workspace];

  NSDictionary *stored = [defaults dictionaryForKey:ApplicationsKey];
  NSArray *keys = [[stored allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
    NSInteger x = [a integerValue], y = [b integerValue];
    return x < y ? NSOrderedAscending : (x > y ? NSOrderedDescending : NSOrderedSame);
  }];
  BOOL dropped = NO;
  for (NSString *key in keys) {
    id entry = [stored objectForKey:key];
    NSString *name = nil, *path = nil;
    if ([entry isKindOfClass:[NSDictionary class]]) {
      name = [entry objectForKey:@"name"];
      path = [entry objectForKey:@"path"];
    }
    else if ([entry isKindOfClass:[NSString class]]) {
      name = entry;
    }
    if (!IsLaunchable(path)) {
      path = name != nil ? [self pathForApplicationNamed:name] : nil;
    }
    if (path == nil || [self applicationTileFor:name path:path] != nil) {
      dropped = YES;
      continue;
    }
    if (name == nil) {
      name = [[path lastPathComponent] stringByDeletingPathExtension];
    }
    GWDockTile *tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication name:name path:path];
    tile.pinned = YES;
    [_tiles addObject:tile];
  }
  for (id path in [defaults arrayForKey:FoldersKey]) {
    if ([path isKindOfClass:[NSString class]] && IsPlainFolder(path)) {
      GWDockTile *tile = [[GWDockTile alloc] initWithKind:GWDockTileFolder
                                                     name:[path lastPathComponent]
                                                     path:path];
      tile.pinned = YES;
      [_tiles addObject:tile];
    }
    else {
      dropped = YES;
    }
  }
  [_tiles addObject:[[GWDockTile alloc] initWithKind:GWDockTileTrash
                                                name:@"Trash"
                                                path:[[GWTrash defaultTrash] path]]];
  for (GWDockTile *tile in _tiles) {
    [self loadImageOf:tile];
  }
  if (dropped) {
    [self saveConfiguration];
  }
}

/* Saved at once after every change, never at quit; only the keys of the
 * configuration are written (S-DOCK-018). */
- (void)saveConfiguration
{
  /* Every change of the kept tiles comes here. */
  [self watchKeptFolders];
  NSMutableDictionary *applications = [NSMutableDictionary dictionary];
  NSMutableArray *folders = [NSMutableArray array];
  NSUInteger position = 0;
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && tile.pinned) {
      [applications setObject:@{ @"name" : tile.name, @"path" : tile.path ?: @"" }
                       forKey:[NSString stringWithFormat:@"%lu", (unsigned long)position++]];
    }
    else if (tile.kind == GWDockTileFolder && tile.pinned) {
      [folders addObject:tile.path];
    }
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([applications count] > 0) {
    [defaults setObject:applications forKey:ApplicationsKey];
  }
  else {
    [defaults removeObjectForKey:ApplicationsKey];
  }
  [defaults setObject:folders forKey:FoldersKey];
  [defaults synchronize];
}

- (GWDockTile *)applicationTileFor:(NSString *)name path:(NSString *)path
{
  for (GWDockTile *tile in _tiles) {
    if ([tile matchesApplicationName:name path:path]) {
      return tile;
    }
  }
  return nil;
}

- (GWDockTile *)tileWithPid:(int)pid
{
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && pid > 0 && tile.pid == pid) {
      return tile;
    }
  }
  return nil;
}

/* The index after the last application tile, where the divider is. */
- (NSUInteger)applicationSectionEnd
{
  NSUInteger end = 1;
  for (NSUInteger i = 0; i < [_tiles count]; i++) {
    GWDockTileKind kind = [(GWDockTile *)[_tiles objectAtIndex:i] kind];
    if (kind == GWDockTileApplication || kind == GWDockTileProgram) {
      end = i + 1;
    }
  }
  return end;
}

/* Kept folders end where the miniatures, or else the Trash, begin. */
- (NSUInteger)folderSectionEnd
{
  NSUInteger end = [_tiles count] - 1;
  while (end > 0 && [(GWDockTile *)[_tiles objectAtIndex:end - 1] kind] == GWDockTileMiniature) {
    end--;
  }
  return end;
}

/* The folders that kept folders lie in are watched, each once, so one that
 * goes is noticed by event and not by asking every second (S-DOCK-072). */
- (void)watchKeptFolders
{
  NSMutableSet *parents = [NSMutableSet set];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileFolder && tile.path != nil) {
      [parents addObject:[tile.path stringByDeletingLastPathComponent]];
    }
  }
  if (_folderWatches == nil) {
    _folderWatches = [NSMutableDictionary dictionary];
  }
  id<GWChangeSource> source = [GWFolderModel changeSource];
  for (NSString *parent in [_folderWatches allKeys]) {
    if (![parents containsObject:parent]) {
      [source unwatch:[_folderWatches objectForKey:parent]];
      [_folderWatches removeObjectForKey:parent];
    }
  }
  __weak GWDockWindowController *weakSelf = self;
  for (NSString *parent in parents) {
    if ([_folderWatches objectForKey:parent] == nil) {
      id token = [source watchPath:parent
                           handler:^(NSSet *names) {
                             [weakSelf checkKeptFolders];
                           }];
      if (token != nil) {
        [_folderWatches setObject:token forKey:parent];
      }
    }
  }
}

- (void)tilesChanged
{
  [self layOut];
  [_view setNeedsDisplay:YES];
  [self touch];
}

- (void)updateTrashImage
{
  GWDockTile *trash = [_tiles lastObject];
  trash.image = [self imageForTile:trash];
  [_view setNeedsDisplay:YES];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  if (model == _trashModel) {
    [self updateTrashImage];
    return;
  }
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileFolder && [tile.path isEqualToString:model.path]) {
      [self updatePileOf:tile];
    }
  }
}

/* S-DOCK-045: a folder shown as a stack shows its first items piled up,
 * following the folder through its model, which lists it off the main
 * thread; shown as a folder, or before the listing came, it shows the
 * folder's own icon. */
- (void)updatePileOf:(GWDockTile *)tile
{
  if (tile.kind != GWDockTileFolder) {
    return;
  }
  BOOL pile = [_tiles indexOfObjectIdenticalTo:tile] != NSNotFound &&
              [self stackSetting:@"display" ofTile:tile] == GWDockStackAsStack;
  GWFolderModel *model = [_pileModels objectForKey:tile.path];
  if (pile && model == nil) {
    model = [GWFolderModel modelShownForPath:tile.path];
    if (_pileModels == nil) {
      _pileModels = [NSMutableDictionary dictionary];
    }
    [_pileModels setObject:model forKey:tile.path];
    [model addObserver:self];
  }
  else if (!pile && model != nil) {
    [model removeObserver:self];
    [_pileModels removeObjectForKey:tile.path];
    model = nil;
  }
  NSArray *items = GWDockStackSortedItems(model.items ?: @[],
                                          (GWDockStackSort)[self stackSetting:@"sort" ofTile:tile]);
  NSMutableArray *icons = [NSMutableArray array];
  for (GWItem *item in items) {
    if ([icons count] == GWDockStackPileCount) {
      break;
    }
    NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:item.path];
    if (icon != nil) {
      [icons addObject:icon];
    }
  }
  NSImage *picture = pile ? GWDockStackPicture(icons) : nil;
  if (picture != nil) {
    tile.image = picture;
  }
  else {
    [self loadImageOf:tile];
  }
  [_view setNeedsDisplay:YES];
}

#pragma mark - Running applications

/* Workspace itself, tools without a bundle and applications that ask for
 * no icon get no tile (S-DOCK-012). */
- (BOOL)wantsTileForPath:(NSString *)path pid:(int)pid
{
  if (pid == (int)getpid() || !IsLaunchable(path)) {
    return NO;
  }
  if ([[[path lastPathComponent] stringByDeletingPathExtension]
          isEqualToString:[[NSProcessInfo processInfo] processName]]) {
    return NO;
  }
  /* (T-039) The window manager declares it in its bundle, not in its
   * defaults. */
  return !GWBundleAsksForNoDockTile(path);
}

/* A launch notice, or an application found running at start-up
 * (S-DOCK-028, S-DOCK-029).  One tile per application (S-DOCK-014). */
- (void)noteLaunchOf:(NSString *)name path:(NSString *)path pid:(int)pid
{
  if (![self wantsTileForPath:path pid:pid]) {
    return;
  }
  if (name == nil) {
    name = [[path lastPathComponent] stringByDeletingPathExtension];
  }
  GWDockTile *tile = [self applicationTileFor:name path:path];
  if (tile == nil) {
    /* A newly started application goes after the last application. */
    tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication name:name path:path];
    [self loadImageOf:tile];
    [_tiles insertObject:tile atIndex:[self applicationSectionEnd]];
    [self growIn:tile];
  }
  /* The process of the launch is recorded only when none is known
   * (S-DOCK-022). */
  if (tile.pid == 0 && pid > 0) {
    tile.pid = pid;
    [self watchProcessOfTile:tile];
  }
  [tile handleLaunchEvent:GWLaunchEventDidLaunch];
  [self tilesChanged];
}

- (void)watchProcessOfTile:(GWDockTile *)tile
{
  __weak GWDockWindowController *weakSelf = self;
  tile.processWatch = [GWProcessWatch watchProcess:tile.pid
                                           handler:^(int ended) {
                                             [weakSelf processEnded:ended];
                                           }];
}

- (void)applicationDidLaunch:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  /* The per-user notification centre also carries the launches of the
   * user's other sessions; only programs of this user on this display
   * get a tile (S-DOCK-023). */
  if (!GWLaunchNoticeBelongsToSession(info)) {
    return;
  }
  NSString *name = [info objectForKey:@"NSApplicationName"];
  NSString *path = [info objectForKey:@"NSApplicationPath"];
  GWDockTile *known = [self applicationTileFor:name path:path];
  /* The launcher records the process it started; its notice still ends
   * the launch. */
  if (known != nil && known.launchState != GWLaunchStateLaunching &&
      GWLaunchNoticeIsRedundant(known.pid)) {
    return;
  }
  BOOL fresh = known == nil || known.launchState == GWLaunchStateIdle;
  [self noteLaunchOf:name
                path:path
                 pid:[[info objectForKey:@"NSApplicationProcessIdentifier"] intValue]];
  GWDockTile *tile = [self applicationTileFor:name path:path];
  /* An application started outside Workspace bounces from its notice
   * until its window shows (S-DOCK-028). */
  if (fresh && _startupScanned) {
    [self beginBounceOfTile:tile];
  }
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  [(GWDockBounce *)tile.bounce handleEvent:GWDockBounceEventRegistered at:now];
  [self lookForWindowsOfBouncingTiles:now];
}

- (void)applicationDidTerminate:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  int pid = [[info objectForKey:@"NSApplicationProcessIdentifier"] intValue];
  GWDockTile *tile = [self tileWithPid:pid];
  if (tile == nil && pid == 0) {
    tile = [self applicationTileFor:[info objectForKey:@"NSApplicationName"]
                               path:[info objectForKey:@"NSApplicationPath"]];
  }
  [self applicationEnded:tile];
}

- (void)processEnded:(int)pid
{
  GWDockTile *tile = [self tileWithPid:pid];
  /* A launcher ends while the program it started runs (S-DOCK-023). */
  if (tile.launchState == GWLaunchStateLaunching ? ![self launchIsAlive:tile]
                                                 : ![self rediscoverProcessOfTile:tile]) {
    [self applicationEnded:tile];
  }
}

/* After a restart or a re-exec under sudo the process id changed, so an
 * application whose recorded process is gone is found again by the window
 * class of its bundle (S-PLAT-504).  A kept program whose recorded process
 * was a wrapper that forked it and ended is found by a process of the
 * program's windows (S-DOCK-070). */
- (BOOL)rediscoverProcessOfTile:(GWDockTile *)tile
{
  if (tile == nil || tile.path == nil || tile.launchState != GWLaunchStateRunning) {
    return NO;
  }
  BOOL (^isRunning)(int) = ^BOOL(int candidate) {
    return [GWProcessTree processIsRunning:candidate];
  };
  int pid = GWRediscoveredProcess(tile.pid, isRunning,
                                  [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES],
                                  GWWindowClassNamesOfBundle(tile.path));
  if (pid == 0) {
    pid = GWLivingProcess(tile.pids, isRunning);
  }
  if (pid > 0 && pid != tile.pid) {
    tile.pid = pid;
    [self watchProcessOfTile:tile];
  }
  return pid > 0;
}

/* The process table, read at most twice a second however many tiles ask
 * (S-DOCK-023). */
- (GWProcessTree *)processTree
{
  if (_processTree == nil) {
    _processTree = [GWLivenessCache new];
  }
  return [_processTree valueAt:[NSDate timeIntervalSinceReferenceDate]
                          load:^id {
                            return [GWProcessTree currentTree];
                          }];
}

/* A launch lives while it or a process it started runs; one that left no
 * process is given a grace period, then looked for by name (S-DOCK-023). */
- (BOOL)launchIsAlive:(GWDockTile *)tile
{
  NSTimeInterval age = -[tile.launchStarted timeIntervalSinceNow];
  NSSet *started = tile.pid > 0 ? [[self processTree] processesStartedBy:tile.pid] : nil;
  NSDictionary *names =
      age >= GWLaunchGraceInterval ? [GWProcessTree processNamesOfUser:(int)getuid()] : nil;
  if (GWLaunchIsAlive(
          started,
          ^BOOL(int pid) {
            return [GWProcessTree processIsRunning:pid];
          },
          age, tile.name, names)) {
    return YES;
  }
  /* A wrapper that forked the real program and ended: the program carries
   * the launch's ID (S-DOCK-070). */
  return age >= GWLaunchGraceInterval && tile.launchID != nil &&
         GWProcessOfLaunch(tile.launchID, (int)getuid()) > 0;
}

/* Every way an application ends is handled once: the first one moves the
 * tile to idle and the others find nothing to do (S-DOCK-027). */
- (void)applicationEnded:(GWDockTile *)tile
{
  if (tile == nil || tile.launchState == GWLaunchStateIdle) {
    return;
  }
  [tile handleLaunchEvent:GWLaunchEventEnded];
  [(GWDockBounce *)tile.bounce handleEvent:GWDockBounceEventEnded
                                        at:[NSDate timeIntervalSinceReferenceDate]];
  /* No stuck badge or progress stays on a tile whose application is gone
   * (S-DOCK-057). */
  [tile.indicators clear];
  if (!tile.pinned) {
    [self removeTileFromList:tile];
  }
  [self tilesChanged];
}

/* A tile leaves the list; its stack goes with it (S-DOCK-047). */
- (void)removeTileFromList:(GWDockTile *)tile
{
  if (tile == _stackTile) {
    [_stack close];
  }
  if (tile == _springTile) {
    [self dragEnded];
  }
  [_tiles removeObjectIdenticalTo:tile];
}

/* The list NSWorkspace gives may come from another process, so whatever is
 * not an application description is passed over: one bad entry must not
 * end the start-up of the Dock and of everything after it. */
- (void)adoptLaunchedApplications:(id)list
{
  if (![list isKindOfClass:[NSArray class]]) {
    return;
  }
  for (id info in list) {
    if (![info isKindOfClass:[NSDictionary class]]) {
      continue;
    }
    id name = [info objectForKey:@"NSApplicationName"];
    id path = [info objectForKey:@"NSApplicationPath"];
    id pid = [info objectForKey:@"NSApplicationProcessIdentifier"];
    if (![name isKindOfClass:[NSString class]] ||
        (path != nil && ![path isKindOfClass:[NSString class]])) {
      continue;
    }
    [self noteLaunchOf:name
                  path:path
                   pid:[pid respondsToSelector:@selector(intValue)] ? [pid intValue] : 0];
  }
}

- (void)adoptRunningApplications
{
  [self adoptLaunchedApplications:[[NSWorkspace sharedWorkspace] launchedApplications]];
  /* X11 programs announce nothing: their windows are scanned, again along
   * the back-off while applications are still starting (S-PLAT-504). */
  _adoptionSchedule = [[GWScanSchedule alloc] initWithFirstDelay:0.5];
  [self scanForRunningApplications];
}

/* The windows are read on a connection of the worker's own and applied on
 * the main thread. */
- (void)scanForRunningApplications
{
  _scheduledPending = YES;
  [self scanWindows];
}

- (void)clientListDidChange
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  [_putAway keepOnlyWindowsIn:[server longsOfProperty:@"_NET_CLIENT_LIST"
                                               window:[server rootWindow]]];
  [_markedPutAway intersectSet:_putAway.windows];
  [self dropRestoredMiniatures];
  [self lookForWindowsOfBouncingTiles:[NSDate timeIntervalSinceReferenceDate]];
  [self scanWindows];
}

- (void)scanWindows
{
  if (_scanning) {
    _scanAgain = YES;
    return;
  }
  _scanning = YES;
  _scheduledScan = _scheduledPending;
  _scheduledPending = NO;
  NSMutableDictionary *tiles = [NSMutableDictionary dictionary];
  NSMutableSet *programs = [NSMutableSet set];
  NSMutableArray *kept = [NSMutableArray array];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && tile.path != nil) {
      [tiles setObject:@(tile.pid) forKey:tile.path];
      /* A kept program file that no window class is known for yet: the
       * worker finds the program it starts (S-DOCK-068). */
      if (tile.programKey == nil && !IsApplicationBundleName(tile.path)) {
        [kept addObject:@{
          GWKeptPath : tile.path,
          GWKeptPid : @(tile.pid),
          GWKeptLaunchID : tile.launchID ?: @""
        }];
      }
    }
    if (tile.programKey != nil) {
      [programs addObject:tile.programKey];
    }
  }
  [NSThread detachNewThreadSelector:@selector(readClientWindows:)
                           toTarget:self
                         withObject:@{
                           @"scan" : @(++_adoptionScan),
                           @"tiles" : tiles,
                           @"programs" : programs,
                           @"kept" : kept,
                           @"minimized" : @(!_minimizedAdopted)
                         }];
}

- (void)readClientWindows:(NSDictionary *)request
{
  @autoreleasepool {
    GWWindowServer *server = [[GWWindowServer alloc] initWithDisplayName:nil];
    NSArray *windows = [server clientWindowsForTaskbar:YES];
    NSArray *adoptions = GWAdoptionsForWindows(windows, GWInstalledApplicationPaths());
    NSArray *programs =
        GWDockReadPrograms(server, windows, [request objectForKey:@"tiles"], adoptions,
                           [request objectForKey:@"programs"], [request objectForKey:@"kept"]);
    id minimized = [[request objectForKey:@"minimized"] boolValue]
                       ? [self readMinimizedWindows:windows server:server]
                       : [NSNull null];
    [server close];
    [self performSelectorOnMainThread:@selector(applyAdoptions:)
                           withObject:@[
                             [request objectForKey:@"scan"], adoptions, programs, minimized
                           ]
                        waitUntilDone:NO];
  }
}

/* S-DOCK-071, on the worker: the windows minimized before the Dock
 * started, and those of them a Hide put away. */
- (NSDictionary *)readMinimizedWindows:(NSArray *)windows server:(GWWindowServer *)server
{
  NSMutableSet *iconic = [NSMutableSet set];
  NSMutableSet *putAway = [NSMutableSet set];
  for (GWClientWindow *window in windows) {
    /* ICCCM IconicState. */
    if ([[[server longsOfProperty:@"WM_STATE" window:window.windowID] firstObject] intValue] == 3) {
      [iconic addObject:@(window.windowID)];
    }
    if ([server longsOfProperty:PutAwayProperty window:window.windowID] != nil) {
      [putAway addObject:@(window.windowID)];
    }
  }
  NSMutableArray *stillPutAway = [NSMutableArray array];
  for (NSNumber *window in GWMinimizedWindowsToAdopt(windows, iconic, [NSSet set], (int)getpid(),
                                                     NSUIntegerMax)) {
    if ([putAway containsObject:window]) {
      [stillPutAway addObject:window];
    }
  }
  return @{
    @"adopt" : GWMinimizedWindowsToAdopt(windows, iconic, putAway, (int)getpid(), NSUIntegerMax),
    @"putAway" : stillPutAway
  };
}

/* S-DOCK-071: the windows minimized before the Dock started get their
 * tiles, in the client list's order, as many as the limit allows; the
 * ones a Hide put away stay so, and their application offers Show. */
- (void)adoptMinimizedWindows:(NSDictionary *)minimized
{
  _minimizedAdopted = YES;
  NSArray *adopt = [minimized objectForKey:@"adopt"];
  NSArray *putAway = [minimized objectForKey:@"putAway"];
  [_putAway addPutAwayWindows:putAway];
  if (_markedPutAway == nil) {
    _markedPutAway = [NSMutableSet set];
  }
  [_markedPutAway addObjectsFromArray:putAway];
  for (NSNumber *window in putAway) {
    GWDockTile *tile = [self tileForProcess:[self processOfWindow:window]];
    if (tile != nil) {
      if (_hiddenPids == nil) {
        _hiddenPids = [NSMutableSet set];
      }
      [_hiddenPids addObject:@(tile.pid)];
    }
  }
  NSUInteger limit = (_liveMiniatures && !_hidden) ? _miniatureLimit : 0;
  _adoptedMiniatures =
      [[adopt subarrayWithRange:NSMakeRange(0, MIN(limit, [adopt count]))] mutableCopy];
  [self updateMiniatureTiles];
}

/* An adopted miniature goes when its window is back on the screen or
 * gone. */
- (void)dropRestoredMiniatures
{
  if ([_adoptedMiniatures count] == 0) {
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  NSMutableDictionary *clients = [NSMutableDictionary dictionary];
  for (GWClientWindow *window in [server clientWindowsForTaskbar:YES]) {
    [clients setObject:window forKey:@(window.windowID)];
  }
  NSUInteger before = [_adoptedMiniatures count];
  for (NSNumber *window in [_adoptedMiniatures copy]) {
    GWClientWindow *client = [clients objectForKey:window];
    BOOL iconic = [[[server longsOfProperty:@"WM_STATE"
                                     window:[window unsignedLongValue]] firstObject] intValue] == 3;
    if (client == nil || !(client.hidden || (!client.mapped && iconic))) {
      [_adoptedMiniatures removeObject:window];
    }
  }
  if ([_adoptedMiniatures count] != before) {
    [self updateMiniatureTiles];
  }
}

- (void)activeWindowDidChange
{
  [self dropRestoredMiniatures];
}

/* The X server carries which windows are put away, for the next Dock. */
- (void)markPutAwayWindows
{
  NSSet *windows = _putAway.windows;
  if (_markedPutAway == nil) {
    _markedPutAway = [NSMutableSet set];
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  for (NSNumber *window in [_markedPutAway allObjects]) {
    if (![windows containsObject:window]) {
      [server deleteProperty:PutAwayProperty window:[window unsignedLongValue]];
      [_markedPutAway removeObject:window];
    }
  }
  long mark = 1;
  for (NSNumber *window in windows) {
    if (![_markedPutAway containsObject:window]) {
      [server setLongs:&mark
                 count:1
                  type:@"CARDINAL"
              property:PutAwayProperty
                window:[window unsignedLongValue]];
      [_markedPutAway addObject:window];
    }
  }
}

- (void)applyAdoptions:(NSArray *)result
{
  if ([[result objectAtIndex:0] unsignedIntegerValue] != _adoptionScan) {
    return;
  }
  _scanning = NO;
  NSMutableDictionary *known = [NSMutableDictionary dictionary];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && tile.pid > 0 && tile.path != nil) {
      [known setObject:@(tile.pid) forKey:tile.path];
    }
  }
  NSArray *wanted = GWAdoptionsToApply([result objectAtIndex:1],
                                       [[result objectAtIndex:0] unsignedIntegerValue],
                                       _adoptionScan, known);
  for (NSDictionary *adoption in wanted) {
    NSString *path = [adoption objectForKey:@"path"];
    GWDockTile *known = [self applicationTileFor:nil path:path];
    BOOL fresh = known == nil || known.launchState == GWLaunchStateIdle;
    [self noteLaunchOf:nil path:path pid:[[adoption objectForKey:@"pid"] intValue]];
    if (fresh) {
      [self hopOnce:[self applicationTileFor:nil path:path]];
    }
  }
  if ([result count] > 2) {
    [self updateProgramTiles:[result objectAtIndex:2]];
  }
  if ([result count] > 3 && [[result objectAtIndex:3] isKindOfClass:[NSDictionary class]] &&
      !_minimizedAdopted) {
    [self adoptMinimizedWindows:[result objectAtIndex:3]];
  }
  _startupScanned = YES;
  if (_showWaiting) {
    [self presentDock];
  }
  if (_scheduledScan) {
    _scheduledScan = NO;
    NSTimeInterval delay = [_adoptionSchedule nextDelay];
    if (GWStartupRescanIsDue(delay)) {
      [self performSelector:@selector(scanForRunningApplications) withObject:nil afterDelay:delay];
    }
  }
  if (_scanAgain) {
    _scanAgain = NO;
    [self scanWindows];
  }
}

/* The kept tile a program's windows belong to: the one that has its class,
 * else the one whose file the worker found starts it (S-DOCK-068). */
- (GWDockTile *)keptTileOfProgram:(NSDictionary *)program
{
  NSString *key = [program objectForKey:GWProgramKey];
  NSString *file = [program objectForKey:GWProgramKeptFile];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && [tile.programKey isEqualToString:key]) {
      return tile;
    }
  }
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && file != nil && [tile.path isEqualToString:file]) {
      return tile;
    }
  }
  return nil;
}

/* A kept program's windows run it: the tile takes the class, the windows
 * and a process to watch, so it shows the running dot and goes idle, not
 * away, when the program ends (S-DOCK-016, S-DOCK-068). */
- (void)attachProgram:(NSDictionary *)program toTile:(GWDockTile *)tile
{
  tile.programKey = [program objectForKey:GWProgramKey];
  tile.windowIDs = [program objectForKey:GWProgramWindows];
  tile.pids = [program objectForKey:GWProgramPids];
  /* A kept program file has the picture of a program file until its
   * program shows its own. */
  if ([program objectForKey:GWProgramImage] != nil || [program objectForKey:GWProgramIcon] != nil) {
    tile.image = GWDockProgramImage(program);
  }
  /* A window may have ended the launch before this scan came back: the
   * tile then still has the process the launch started, which is kept
   * only while it lives (S-DOCK-070). */
  if (tile.launchState == GWLaunchStateRunning && [GWProcessTree processIsRunning:tile.pid]) {
    return;
  }
  int pid = [[[[tile.pids allObjects] sortedArrayUsingSelector:@selector(compare:)] firstObject]
      intValue];
  if (pid > 0 && pid != tile.pid) {
    tile.pid = pid;
    [self watchProcessOfTile:tile];
  }
  [tile handleLaunchEvent:GWLaunchEventDidLaunch];
}

/* One tile for each program with a window, after the last application; it
 * goes with its last window.  The windows of a kept program go to its tile
 * instead (S-DOCK-068). */
- (void)updateProgramTiles:(NSArray *)programs
{
  NSMutableDictionary *old = [NSMutableDictionary dictionary];
  NSMutableSet *attached = [NSMutableSet set];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileProgram) {
      [old setObject:tile forKey:tile.programKey];
    }
  }
  BOOL changed = NO;
  for (NSDictionary *program in programs) {
    NSString *key = [program objectForKey:GWProgramKey];
    GWDockTile *kept = [self keptTileOfProgram:program];
    if (kept != nil) {
      BOOL wasRunning = kept.running;
      [self attachProgram:program toTile:kept];
      [attached addObject:kept];
      changed = changed || wasRunning != kept.running;
      continue;
    }
    GWDockTile *tile = [old objectForKey:key];
    [old removeObjectForKey:key];
    if (tile == nil) {
      if (![[program objectForKey:GWProgramHasMainWindow] boolValue]) {
        continue;
      }
      tile = [[GWDockTile alloc] initWithKind:GWDockTileProgram
                                         name:[program objectForKey:GWProgramName]
                                         path:nil];
      tile.programKey = key;
      tile.keepPath = [program objectForKey:GWProgramKeepPath];
      tile.image = GWDockProgramImage(program);
      [tile handleLaunchEvent:GWLaunchEventDidLaunch];
      [_tiles insertObject:tile atIndex:[self applicationSectionEnd]];
      [self growIn:tile];
      [self hopOnce:tile];
      changed = YES;
    }
    tile.windowIDs = [program objectForKey:GWProgramWindows];
    tile.pids = [program objectForKey:GWProgramPids];
    tile.pid = [[[[tile.pids allObjects] sortedArrayUsingSelector:@selector(compare:)] firstObject]
        intValue];
  }
  for (GWDockTile *tile in [old allValues]) {
    [self removeTileFromList:tile];
    changed = YES;
  }
  /* A kept program that published no process ends with its last window;
   * one that did is followed by its process. */
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind == GWDockTileApplication && tile.programKey != nil && tile.pid == 0 &&
        tile.running && ![attached containsObject:tile]) {
      [self applicationEnded:tile];
      changed = YES;
    }
  }
  if (changed) {
    [self tilesChanged];
  }
}

/* (T-035) S-PLAT-508: a program that never connects to Workspace is found
 * by its window and then watched like any other process.  The client list
 * is read once for all tiles whose look is due (S-DOCK-030). */
- (void)lookForLaunchedWindows:(NSTimeInterval)now
{
  NSArray *clients = nil;
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind != GWDockTileApplication || tile.launchState != GWLaunchStateLaunching ||
        tile.pid != 0 || tile.path == nil || ![tile windowLookIsDueAt:now]) {
      continue;
    }
    if (clients == nil) {
      clients = [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES];
    }
    int pid = GWProcessOfWindowNamed(clients, GWWindowClassNamesOfBundle(tile.path));
    if (pid > 0) {
      [self noteLaunchOf:tile.name path:tile.path pid:pid];
    }
  }
}

/* The exit watch is the primary source; this catches a process whose end
 * no watch reported, and a launch that never came (S-DOCK-023). */
- (void)checkLiveness:(NSTimeInterval)now
{
  if (now - _lastLiveness < LivenessInterval) {
    return;
  }
  _lastLiveness = now;
  [self updateWorkspaceBadge];
  [self checkKeptFolders];
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind != GWDockTileApplication) {
      continue;
    }
    if (tile.launchState == GWLaunchStateRunning && tile.pid > 0 && ![GWProcessTree processIsRunning:tile.pid]) {
      [self processEnded:tile.pid];
    }
    else if (tile.launchState == GWLaunchStateLaunching && ![self launchIsAlive:tile]) {
      [self applicationEnded:tile];
    }
  }
}

/* A kept folder deleted or moved away leaves the Dock (S-DOCK-015); looked
 * at when the folder it lies in changes (S-DOCK-072). */
- (void)checkKeptFolders
{
  BOOL foldersGone = NO;
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind == GWDockTileFolder && !IsPlainFolder(tile.path)) {
      [self removeTileFromList:tile];
      foldersGone = YES;
    }
  }
  if (foldersGone) {
    [self saveConfiguration];
    [self tilesChanged];
  }
}

#pragma mark - Badges, progress and urgency

/* A long copy shows on Workspace's own tile as well as in its window. */
- (void)operationsActivity:(NSNotification *)note
{
  id progress = [[note userInfo] objectForKey:@"progress"];
  NSDictionary *properties =
      @{ GWDockProgressKey : progress ?: @0, GWDockProgressVisibleKey : @(progress != nil) };
  if ([[[_tiles firstObject] indicators] applyProperties:properties]) {
    [_view setNeedsDisplay:YES];
    [self touch];
  }
}

/* Workspace's own count comes from the toolkit's standard tile, so any
 * code in Workspace can set it without the service (S-DOCK-011). */
- (void)applicationDidUpdate:(NSNotification *)note
{
  [self updateWorkspaceBadge];
}

- (void)updateWorkspaceBadge
{
  GWDockTile *workspace = [_tiles firstObject];
  NSString *label =
      [NSApp respondsToSelector:@selector(dockTile)] ? [[NSApp dockTile] badgeLabel] : nil;
  /* Asked after every event: the same label as before is no work. */
  if (label == _badgeLabel || [label isEqualToString:_badgeLabel]) {
    return;
  }
  _badgeLabel = [label copy];
  long long count = [label longLongValue];
  NSDictionary *properties =
      @{ GWDockCountKey : @(count), GWDockCountVisibleKey : @([label length] > 0 && count > 0) };
  if ([workspace.indicators applyProperties:properties]) {
    [_view setNeedsDisplay:YES];
  }
}

/* The tile of a process: its own, the one of a process that started it
 * (a wrapper), or the tile of its application by name (S-PLAT-705). */
- (GWDockTile *)tileForProcess:(int)pid
{
  GWProcessTree *tree = nil;
  int current = pid;
  for (NSUInteger step = 0; step < 64 && current > 1; step++) {
    GWDockTile *tile = [self tileWithPid:current];
    if (tile != nil) {
      return tile;
    }
    if (tree == nil) {
      tree = [self processTree];
    }
    current = [tree parentOfPid:current];
  }
  /* The process name labels the tile, as for a sudo re-exec (S-DOCK-057);
   * GNUstep has no running-application record to give a bundle by
   * process id. */
  NSString *name =
      GWDockApplicationName(nil, nil, [[GWProcessTree processNamesOfUser:-1] objectForKey:@(pid)]);
  return [name length] > 0 ? [self applicationTileFor:name path:nil] : nil;
}

- (void)applyIndicators:(NSDictionary *)properties cleared:(BOOL)cleared toTile:(GWDockTile *)tile
{
  if (tile == nil || tile.kind == GWDockTileWorkspace || tile.kind == GWDockTileTrash) {
    return;
  }
  BOOL changed = cleared ? [tile.indicators clear] : [tile.indicators applyProperties:properties];
  if (changed) {
    [_view setNeedsDisplay:YES];
    [self touch];
  }
}

- (void)dockIconProcess:(int)pid didUpdate:(NSDictionary *)properties cleared:(BOOL)cleared
{
  [self applyIndicators:properties cleared:cleared toTile:[self tileForProcess:pid]];
}

- (void)dockIconProcessDidDisconnect:(int)pid
{
  [self applyIndicators:nil cleared:YES toTile:[self tileWithPid:pid]];
}

- (void)launcherEntry:(NSString *)applicationID didUpdate:(NSDictionary *)properties
{
  NSString *name = GWLauncherEntryApplicationName(applicationID);
  if (name != nil) {
    [self applyIndicators:properties cleared:NO toTile:[self applicationTileFor:name path:nil]];
  }
}

#pragma mark - The launch bounce

/* S-DOCK-022: the tile of a launch bounces from the request on. */
- (void)beginBounceOfTile:(GWDockTile *)tile
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (tile == nil || [(GWDockBounce *)tile.bounce isBouncingAt:now]) {
    return;
  }
  tile.bounce = [[GWDockBounce alloc] initWithStart:now];
  [_view setNeedsDisplay:YES];
  [self ensureTimer];
}

/* A program seen only by its first window hops once (S-DOCK-028). */
- (void)hopOnce:(GWDockTile *)tile
{
  if (!_startupScanned || tile == nil || tile.bounce != nil) {
    return;
  }
  [self beginBounceOfTile:tile];
  [(GWDockBounce *)tile.bounce handleEvent:GWDockBounceEventWindowShown
                                        at:[NSDate timeIntervalSinceReferenceDate]];
}

/* The launcher is about to start a new process of an application: its
 * tile is there and bounces before the process exists, in this very turn
 * of the run loop, so the request shows at once (S-DOCK-022). */
- (void)launcherWillStart:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  NSString *name = [info objectForKey:@"NSApplicationName"];
  NSString *path = [info objectForKey:@"NSApplicationPath"];
  if (![self wantsTileForPath:path pid:0]) {
    return;
  }
  GWDockTile *tile = [self applicationTileFor:name path:path];
  if (tile == nil) {
    tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication name:name path:path];
    [self loadImageOf:tile];
    [_tiles insertObject:tile atIndex:[self applicationSectionEnd]];
    [self growIn:tile];
  }
  if (tile.running) {
    return;
  }
  [tile handleLaunchEvent:GWLaunchEventRequest];
  [self beginBounceOfTile:tile];
  [self tilesChanged];
  [[_view window] displayIfNeeded];
}

/* The process the launcher started is the launch's (S-DOCK-022); a start
 * that failed ends the launch. */
- (void)launcherDidStart:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  GWDockTile *tile = [self applicationTileFor:[info objectForKey:@"NSApplicationName"]
                                         path:[info objectForKey:@"NSApplicationPath"]];
  if (tile == nil || tile.launchState != GWLaunchStateLaunching) {
    return;
  }
  int pid = [[info objectForKey:@"NSApplicationProcessIdentifier"] intValue];
  if (pid <= 0) {
    [self applicationEnded:tile];
    return;
  }
  if (tile.pid == 0) {
    tile.pid = pid;
    tile.launchID = [info objectForKey:@"GWLaunchID"];
    [self watchProcessOfTile:tile];
  }
}

/* What the file of tile starts, read once for each file (S-DOCK-070). */
- (GWAppIdentity *)identityOfTile:(GWDockTile *)tile
{
  if (tile.path == nil) {
    return [[GWAppIdentity alloc] initWithPath:nil
                                    classNames:[NSSet setWithObject:GWFoldedWindowClass(tile.name)]
                                   executables:[NSSet set]];
  }
  if (_identities == nil) {
    _identities = [NSMutableDictionary dictionary];
  }
  GWAppIdentity *identity = [_identities objectForKey:tile.path];
  if (identity == nil) {
    identity = [GWAppIdentity identityOfFile:tile.path];
    [_identities setObject:identity forKey:tile.path];
  }
  return identity;
}

/* Whether a window of tile's application is on the screen: one of its
 * launch, or one the shared matcher gives it (S-DOCK-025, S-DOCK-070). */
- (BOOL)tile:(GWDockTile *)tile showsWindowIn:(NSArray *)clients tree:(GWProcessTree *)tree
{
  NSSet *processes = tile.pid > 0 ? [tree processesStartedBy:tile.pid] : nil;
  NSArray *names = tile.path != nil ? GWWindowClassNamesOfBundle(tile.path)
                                    : @[ GWFoldedWindowClass(tile.name) ];
  if (GWDockBounceWindowShown(clients, processes, names)) {
    return YES;
  }
  GWAppIdentity *identity = [self identityOfTile:tile];
  for (GWClientWindow *window in clients) {
    if (window.mapped && !window.hidden && !window.skipsTaskbar &&
        GWAppIdentityMatchWindow(identity, window, tile.pid, tile.launchID, tree) !=
            GWAppMatchNone) {
      return YES;
    }
  }
  return NO;
}

/* The bounce stops at the first window of its application (S-DOCK-022,
 * S-DOCK-025); the sight of it is a launch seen as well (S-DOCK-021).  One
 * read of the client list serves every tile. */
- (void)lookForWindowsOfBouncingTiles:(NSTimeInterval)now
{
  _lastBounceLook = now;
  NSArray *clients = nil;
  for (GWDockTile *tile in [_tiles copy]) {
    GWDockBounce *bounce = tile.bounce;
    if (bounce == nil || bounce.settled) {
      continue;
    }
    if (clients == nil) {
      clients = [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES];
    }
    if (![self tile:tile showsWindowIn:clients tree:[self processTree]]) {
      continue;
    }
    [bounce handleEvent:GWDockBounceEventWindowShown at:now];
    if (tile.launchState == GWLaunchStateLaunching) {
      [tile handleLaunchEvent:GWLaunchEventDidLaunch];
      [self tilesChanged];
    }
  }
}

#pragma mark - Launching

- (void)activateTile:(GWDockTile *)tile
{
  switch (tile.kind) {
    case GWDockTileWorkspace:
      [_dockOwner dockOpenFolder:@"/"];
      return;
    case GWDockTileTrash:
      [_dockOwner dockOpenFolder:tile.path];
      return;
    case GWDockTileFolder:
      [self toggleStackOf:tile];
      return;
    case GWDockTileMiniature:
      [self restoreWindowOfMiniature:tile];
      return;
    case GWDockTileProgram:
      /* A program the Dock hid is shown again (S-DOCK-032). */
      [self raiseWindowsOfProgram:tile];
      return;
    case GWDockTileApplication:
      break;
  }
  if (tile.launchState == GWLaunchStateLaunching) {
    return;
  }
  BOOL wasRunning = tile.running;
  [tile handleLaunchEvent:GWLaunchEventRequest];
  if (!wasRunning) {
    [self beginBounceOfTile:tile];
  }
  [self tilesChanged];
  [self ensureTimer];
  /* After this pass, so the bounce shows before the launch work. */
  [self performSelector:wasRunning ? @selector(bringToFront:) : @selector(launch:)
             withObject:tile
             afterDelay:0];
}

/* An application dragged into the Dock may come from a folder the list
 * never saw; GWOpenWith learns of it as it does when a viewer opens it. */
- (BOOL)launchApplicationOfTile:(GWDockTile *)tile
{
  NSString *target = tile.path ?: tile.name;
  /* A program file sends no notice of its own: its process is watched at
   * once, and the launch is seen when a window of it shows, which may be
   * one of a process a wrapper forked (S-DOCK-070). */
  if ([GWLauncher isProgramFile:target]) {
    int pid = [GWLauncher runProgramFile:target];
    if (pid > 0 && tile.launchState == GWLaunchStateLaunching) {
      tile.pid = pid;
      tile.launchID = [GWLauncher launchIDOfProcess:pid];
      [self watchProcessOfTile:tile];
    }
    else if (pid > 0) {
      [self noteLaunchOf:tile.name path:target pid:pid];
    }
    return pid > 0;
  }
  if ([target isAbsolutePath]) {
    [GWOpenWith noteApplication:target];
  }
  return [GWLauncher launchApplication:target];
}

- (void)launch:(GWDockTile *)tile
{
  if (![self launchApplicationOfTile:tile]) {
    [self applicationEnded:tile];
  }
}

/* A running application comes to the front; the workspace activates the
 * copy that runs and starts no second one (S-DOCK-014). */
- (void)bringToFront:(GWDockTile *)tile
{
  if (![self activateRunningTile:tile]) {
    [self launchApplicationOfTile:tile];
  }
}

/* Bottom one first, so their order stays and the top one ends active. */
- (void)raiseWindows:(NSArray *)windows
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  NSArray *stacking = [server longsOfProperty:@"_NET_CLIENT_LIST_STACKING"
                                       window:[server rootWindow]];
  NSArray *ordered = [windows sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
    return [@([stacking indexOfObject:a]) compare:@([stacking indexOfObject:b])];
  }];
  for (NSNumber *window in ordered) {
    [server activateWindow:[window unsignedLongValue]];
  }
}

/* The application's own route (S-DOCK-014, S-DOCK-032): a GNUstep
 * application serves its name and hides, unhides and quits itself.
 * NSRunningApplication cannot do this here: GNUstep finds no running
 * application by process id.  nil for a program that serves no name or
 * does not answer in a moment; it is left to the window manager. */
- (id<GWDockApplicationRequests>)applicationProxyOf:(GWDockTile *)tile
{
  if ([tile.name length] == 0) {
    return nil;
  }
  NSConnection *connection = [NSConnection connectionWithRegisteredName:tile.name host:@""];
  if (connection == nil) {
    return nil;
  }
  [connection setRequestTimeout:AskTimeout];
  [connection setReplyTimeout:AskTimeout];
  @try {
    NSDistantObject *application = [connection rootProxy];
    [application setProtocolForProxy:@protocol(GWDockApplicationRequests)];
    return (id<GWDockApplicationRequests>)application;
  }
  @catch (NSException *exception) {
    return nil;
  }
}

/* Told to unhide, a GNUstep application shows the windows it hid and
 * makes itself active. */
- (BOOL)askToUnhide:(GWDockTile *)tile
{
  id<GWDockApplicationRequests> application = [self applicationProxyOf:tile];
  @try {
    [application unhide:nil];
  }
  @catch (NSException *exception) {
    return NO;
  }
  return application != nil;
}

- (NSArray *)stackingOrder
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  return [server longsOfProperty:@"_NET_CLIENT_LIST_STACKING" window:[server rootWindow]];
}

/* The window manager's part: the windows of the application and of the
 * processes it started come forward, so they do even when the toolkit
 * believes the application is active already, with what its Hide put
 * away (S-DOCK-014). */
- (BOOL)raiseWindowsOfApplication:(GWDockTile *)tile
{
  NSSet *processes = [[GWProcessTree currentTree] processesStartedBy:tile.pid];
  NSMutableArray *windows = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if (window.pid > 0 && (window.pid == tile.pid || [processes containsObject:@(window.pid)])) {
      [windows addObject:window];
    }
  }
  [_hiddenPids removeObject:@(tile.pid)];
  NSArray *shown = [self windowsToBringBackAmong:windows stacking:[self stackingOrder]];
  [self raiseWindows:shown];
  return [shown count] > 0;
}

/* A plain X11 program's windows by the same rule (S-DOCK-068). */
- (void)raiseWindowsOfProgram:(GWDockTile *)tile
{
  NSMutableArray *windows = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if ([tile.windowIDs containsObject:@(window.windowID)]) {
      [windows addObject:window];
    }
  }
  [_hiddenPids removeObject:@(tile.pid)];
  [self raiseWindows:[self windowsToBringBackAmong:windows stacking:[self stackingOrder]]];
}

/* T-034, S-PLAT-303, S-DOCK-014: the application unhides itself, its
 * windows come forward, and an application without a window is named
 * frontmost by process id. */
- (BOOL)activateRunningTile:(GWDockTile *)tile
{
  if (tile.pid <= 0) {
    return NO;
  }
  BOOL asked = [self askToUnhide:tile];
  if ([self raiseWindowsOfApplication:tile]) {
    return YES;
  }
  return [[GWWindowServer sharedServer] activateApplicationWithPid:tile.pid] || asked;
}

#pragma mark - Geometry

/* The toolkit's scale for the Dock's window: frames are device pixels, the
 * view and the whole layout are points (S-PLAT-206). */
- (CGFloat)scale
{
  CGFloat scale = [[self window] userSpaceScaleFactor];
  return scale > 0 ? scale : 1;
}

/* The length of the screen along the bar, in points. */
- (CGFloat)monitorLength
{
  return (_edge == GWScreenEdgeBottom ? NSWidth(_monitor) : NSHeight(_monitor)) / [self scale];
}

/* Magnification needs a clear window around the bar (S-DOCK-085). */
- (BOOL)magnifies
{
  return _magnify && _composited;
}

/* How much a tile grows: its room around the icon grows with it, so a
 * tile at the large size is as much larger than at rest as its icon. */
- (CGFloat)room
{
  CGFloat rest = [self restThickness];
  return [self magnifies] && _largeIcon > _icon ? round(_largeIcon * rest / _icon) - rest : 0;
}

- (CGFloat)restThickness
{
  return _icon + 2 * Pad;
}

/* The part of the monitor's length the window covers, centred: the bar,
 * the room it grows into at either end, and no more, so the desktop beside
 * it takes its own clicks and drops. */
- (CGFloat)windowLength
{
  CGFloat rest = [self restThickness];
  /* At one end the bar grows by at most the tile under the pointer and
   * one side of its neighbourhood. */
  CGFloat margin = MAX([self room] * (Spread + 1) / 2, rest);
  CGFloat length = [_tiles count] * rest + DividerLength + 2 * margin;
  return MIN(ceil(length), [self monitorLength]);
}

/* How far along the monitor the window starts. */
- (CGFloat)windowStart
{
  return floor(([self monitorLength] - [self windowLength]) / 2);
}

/* The window's frame in the toolkit's screen coordinates (device pixels). */
- (NSRect)windowFrame
{
  return GWEdgeWindowFrame(_monitor, _edge, [self windowStart], [self windowLength],
                           [self restThickness] + [self room], [self scale]);
}

/* The size of the Dock's view, in points, as the toolkit makes it for the
 * window's frame. */
- (NSSize)viewSize
{
  NSRect frame = GWScaledRect([self windowFrame], 1 / [self scale]);
  return frame.size;
}

/* A rectangle of the view in the toolkit's screen coordinates. */
- (NSRect)screenRectForViewRect:(NSRect)rect
{
  return GWScreenRectFromViewRect(rect, [self windowFrame].origin, [self scale]);
}

/* A tile's rectangle in the view from its place along the bar; the bar's
 * own edge is the screen edge. */
- (NSRect)rectAlong:(CGFloat)along length:(CGFloat)length
{
  NSSize view = [self viewSize];
  CGFloat across = length;
  along -= [self windowStart];
  switch (_edge) {
    case GWScreenEdgeLeft:
      return NSMakeRect(0, view.height - along - length, across, length);
    case GWScreenEdgeRight:
      return NSMakeRect(view.width - across, view.height - along - length, across, length);
    default:
      return NSMakeRect(along, 0, length, across);
  }
}

/* The place along the bar of a point in the view. */
- (CGFloat)alongOfPoint:(NSPoint)point
{
  if (_edge == GWScreenEdgeBottom) {
    return [self windowStart] + point.x;
  }
  return [self windowStart] + [self viewSize].height - point.y;
}

/* Icons shrink in steps only when the bar would take more than 95 percent
 * of the screen's length (S-DOCK-008). */
- (CGFloat)restIconForLength:(CGFloat)length
{
  CGFloat icon = RestIcon;
  NSUInteger count = [_tiles count];
  while (icon > SmallestIcon && count * (icon + 2 * Pad) + DividerLength > 0.95 * length) {
    icon -= IconStep;
  }
  return icon;
}

- (void)layOut
{
  [_monitors refresh];
  _composited = [[GWWindowServer sharedServer] hasCompositingManager];
  _monitor = [_monitors primaryScreenFrame];
  if (NSIsEmptyRect(_monitor)) {
    _monitor = [[NSScreen mainScreen] frame];
  }
  /* On the left and right edges the bar and the room it grows into stay
   * below the menu bar, which a magnified bar on a short screen covered. */
  if (_edge != GWScreenEdgeBottom) {
    _monitor.size.height -= GWPanelMenuBarHeight * [self scale];
  }
  _icon = [self restIconForLength:[self monitorLength]];
  NSRect frame = [self windowFrame];
  if (!NSEqualRects(frame, [[self window] frame])) {
    [[self window] setFrame:frame display:NO];
  }
  [self computeFramesInto:_restFrames progress:0];
  [self computeFramesInto:_frames progress:_progress];
  [self reserveEdge];
  [_view setNeedsDisplay:YES];
}

/* Rest places, then the magnified lengths about the pointer, laid edge to
 * edge so there are no gaps or overlaps (S-DOCK-049, S-DOCK-050). */
- (void)computeFramesInto:(NSMutableArray *)frames progress:(CGFloat)progress
{
  NSUInteger count = [_tiles count];
  NSUInteger divider = [self applicationSectionEnd];
  CGFloat rest = _icon + 2 * Pad;
  /* A tile growing in takes part of its place, so the others slide apart
   * (S-DOCK-044). */
  CGFloat grown[count];
  /* The room a dragged file would take; the rest layout, which decides
   * places, never has it. */
  NSUInteger gap = frames == _frames ? _gapIndex : NSNotFound;
  CGFloat total = DividerLength + (gap != NSNotFound ? rest : 0);
  for (NSUInteger i = 0; i < count; i++) {
    grown[i] = [self growthOf:[_tiles objectAtIndex:i]];
    total += rest * grown[i];
  }
  CGFloat barStart = floor(([self monitorLength] - total) / 2);
  CGFloat starts[count], centres[count], lengths[count];
  CGFloat next = barStart;
  for (NSUInteger i = 0; i < count; i++) {
    starts[i] = next + (i == divider ? DividerLength : 0) + (i == gap ? rest : 0);
    next = starts[i] + rest * grown[i];
    centres[i] = starts[i] + rest * grown[i] / 2;
  }
  /* A pointer past an end counts as at that end, so the end stays put
   * and the icons do not walk off (S-DOCK-050). */
  CGFloat pointer = count > 0 ? MIN(MAX(_pointerAlong, starts[0]), starts[count - 1] + rest) : 0;
  GWDockMagnifiedLengths(centres, count, rest, rest + [self room], Spread, pointer, progress,
                         lengths);
  /* A crowded bar grows only into the room the monitor has left, so it
   * never runs past an end (S-DOCK-050, Q-B-0148). */
  CGFloat extra = 0;
  for (NSUInteger i = 0; i < count; i++) {
    lengths[i] *= grown[i];
    extra += lengths[i] - rest * grown[i];
  }
  CGFloat room = MAX(0, [self monitorLength] - total);
  if (extra > room) {
    for (NSUInteger i = 0; i < count; i++) {
      lengths[i] = rest * grown[i] + (lengths[i] - rest * grown[i]) * room / extra;
    }
  }
  CGFloat start = barStart - GWDockGrowthBefore(starts, lengths, count, rest, pointer);
  CGFloat span = DividerLength + (gap != NSNotFound ? rest : 0);
  for (NSUInteger i = 0; i < count; i++) {
    span += lengths[i];
  }
  start = MAX(0, MIN(start, [self monitorLength] - span));
  [frames removeAllObjects];
  CGFloat along = start;
  for (NSUInteger i = 0; i < count; i++) {
    if (i == gap && _gapBeforeDivider) {
      along += rest;
    }
    if (i == divider) {
      if (frames == _restFrames) {
        _dividerAlong = along;
      }
      along += DividerLength;
    }
    if (i == gap && !_gapBeforeDivider) {
      along += rest;
    }
    [frames addObject:[NSValue valueWithRect:[self rectAlong:along length:lengths[i]]]];
    along += lengths[i];
  }
  if (frames == _frames) {
    [self placeMiniatures];
  }
}

- (NSRect)unionOfFrames:(NSArray *)frames
{
  NSRect bar = NSZeroRect;
  for (NSValue *value in frames) {
    bar = NSIsEmptyRect(bar) ? [value rectValue] : NSUnionRect(bar, [value rectValue]);
  }
  return bar;
}

/* The background of the tiles in frames: as long as they are, but always
 * one resting tile thick at the screen edge, so it does not swell with
 * magnification or a tile growing in (S-DOCK-066). */
- (NSRect)barOfFrames:(NSArray *)frames
{
  NSRect span = [self unionOfFrames:frames];
  if (NSIsEmptyRect(span)) {
    return span;
  }
  CGFloat thickness = [self restThickness];
  switch (_edge) {
    case GWScreenEdgeLeft:
      return NSMakeRect(0, NSMinY(span), thickness, NSHeight(span));
    case GWScreenEdgeRight:
      return NSMakeRect([self viewSize].width - thickness, NSMinY(span), thickness, NSHeight(span));
    default:
      return NSMakeRect(NSMinX(span), 0, NSWidth(span), thickness);
  }
}

/* The bar as drawn now. */
- (NSRect)currentBar
{
  return [self barOfFrames:_frames];
}

- (NSRect)restBar
{
  return [self barOfFrames:_restFrames];
}

/* The bar only, not the room for magnification (S-DOCK-004); the desktop
 * leaves the same edge free (S-DESK-011). */
- (void)reserveEdge
{
  CGFloat thickness = _hidden ? 0 : [self restThickness];
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = _shown ? [server windowIDForWindow:[self window]] : 0;
  if (xid != 0) {
    NSRect screenBar = [self screenRectForViewRect:[self restBar]];
    NSRect root = _hidden ? NSZeroRect : [_monitors rootRectForScreenRect:screenBar];
    [server reserveRect:root atEdge:_edge forWindow:xid];
    [self updateInputShape];
    [self updateVisibleShape];
  }
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWDockReservationDidChangeNotification
                    object:self
                  userInfo:@{ GWDockEdgeKey : @(_edge), GWDockThicknessKey : @(thickness) }];
}

/* A rect of the view in the X window's own coordinates: device pixels from
 * its top left. */
- (NSRect)windowPixelsOfViewRect:(NSRect)local
{
  NSRect frame = [self windowFrame];
  NSRect screen = [self screenRectForViewRect:local];
  return NSMakeRect(NSMinX(screen) - NSMinX(frame), NSMaxY(frame) - NSMaxY(screen),
                    NSWidth(screen), NSHeight(screen));
}

/* Without a compositing manager the clear parts of the window show black,
 * so it is cut down to the bar (S-DOCK-085). */
- (void)updateVisibleShape
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:[self window]];
  if (xid == 0) {
    return;
  }
  NSRect pixels = _composited ? NSZeroRect : [self windowPixelsOfViewRect:[self currentBar]];
  [server setVisibleRect:pixels forWindow:xid];
}

/* At rest only the bar takes the pointer; once magnification is armed
 * the whole room does (S-DOCK-005).  Set only when it changes. */
- (void)updateInputShape
{
  NSSize view = [self viewSize];
  NSRect local = _armed ? NSMakeRect(0, 0, view.width, view.height) : [self restBar];
  NSRect pixels = [self windowPixelsOfViewRect:local];
  if (NSEqualRects(pixels, _inputRect)) {
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:[self window]];
  if (xid != 0 && [server setInputRect:pixels forWindow:xid]) {
    _inputRect = pixels;
  }
}

#pragma mark - Showing

/* The Dock appears once, with the applications the window scan finds, or
 * when the wait for it ends (S-DOCK-062). */
- (void)showDock
{
  if (_startupScanned) {
    [self presentDock];
    return;
  }
  _showWaiting = YES;
  [self performSelector:@selector(presentDock) withObject:nil afterDelay:StartupWait];
}

- (void)presentDock
{
  _showWaiting = NO;
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(presentDock)
                                             object:nil];
  [self layOut];
  _shown = YES;
  [self show];
  [self ensureTimer];
  [self updateMiniatureTiles];
  /* Tiles that came before the Dock was shown, such as those of windows
   * minimized before it started (S-DOCK-071), get their badges now. */
  [self placeMiniatures];
}

- (void)show
{
  if (!_shown) {
    return;
  }
  NSWindow *window = [self window];
  if (_hidden) {
    [window orderOut:nil];
    [self reserveEdge];
    return;
  }
  /* The type and state go on before the window is mapped where the X
   * window already exists, and again after (S-DOCK-001). */
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:window];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
  [window orderFront:nil];
  xid = [server windowIDForWindow:window];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
  /* The window manager may reset the level; it is set after each
   * order-front. */
  [window setLevel:NSDockWindowLevel];
  /* Setting the level has the toolkit mark a panel as a dialog again, which
   * a window manager may hand the focus to; the Dock never takes it. */
  xid = [server windowIDForWindow:window];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
  _inputRect = NSZeroRect;
  [self reserveEdge];
  [self touch];
  /* A window that comes up under a resting pointer gets no motion event:
   * the pointer is read once (S-DOCK-052). */
  _readSoon = YES;
  _labelRead = 0;
  [self ensureTimer];
}

- (void)applicationDidActivate
{
  if (_shown && !_hidden) {
    [self show];
  }
}

#pragma mark - Pointer and animation

/* The frames come only while something moves or may be about to: a Dock
 * at rest has no timer and wakes nothing (S-DOCK-072). */
- (void)ensureTimer
{
  if (_timer != nil) {
    return;
  }
  _lastTick = 0;
  /* The pointer is read in every run loop mode, so a Dock left half
   * grown under a menu or an alert is brought back (S-DOCK-052). */
  _timer = [NSTimer timerWithTimeInterval:FrameInterval
                                   target:self
                                 selector:@selector(tick:)
                                 userInfo:nil
                                  repeats:YES];
  /* Each mode by name, as not every runtime expands the common modes. */
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
  }
}

/* A pointer event came to the Dock's window: the frames run and read
 * the pointer at once, until it has left (S-DOCK-052). */
- (void)pointerDidShow
{
  _pointerShown = [NSDate timeIntervalSinceReferenceDate];
  _readSoon = YES;
  _labelRead = 0;
  if (_shown && !_hidden) {
    [self ensureTimer];
  }
}

/* Whether the next frame may differ from this one (S-DOCK-072): a tile
 * bounces, grows in or is being launched, the tiles are magnified or a
 * label is due, or the pointer was on the Dock a moment ago. */
- (BOOL)needsFramesAt:(NSTimeInterval)now
{
  if ([_growing count] > 0 || _armed || _progress > 0 || _labelTile != nil ||
      now - _pointerShown < PointerLinger) {
    return YES;
  }
  for (GWDockTile *tile in _tiles) {
    if (tile.bounce != nil || tile.launchState == GWLaunchStateLaunching) {
      return YES;
    }
  }
  return NO;
}

- (void)stopTimerAtRest:(NSTimeInterval)now
{
  if (![self needsFramesAt:now]) {
    [_timer invalidate];
    _timer = nil;
  }
}

/* Whether a tile bounces at now; a bounce that is over is let go after
 * the frame that puts its icon back. */
- (BOOL)stepBounces:(NSTimeInterval)now
{
  BOOL any = NO;
  for (GWDockTile *tile in _tiles) {
    GWDockBounce *bounce = tile.bounce;
    if (bounce == nil) {
      continue;
    }
    if (![bounce isBouncingAt:now]) {
      tile.bounce = nil;
    }
    any = YES;
  }
  return any;
}

/* The pointer in the view's coordinates; NO when it cannot be read. */
- (BOOL)readPointer:(NSPoint *)point
{
  NSPoint root;
  if (![[GWWindowServer sharedServer] getPointerLocation:&root]) {
    return NO;
  }
  NSRect screen = [_monitors screenRectForRootRect:NSMakeRect(root.x, root.y, 0, 0)];
  *point = GWViewPointFromScreenPoint(screen.origin, [self windowFrame].origin, [self scale]);
  return YES;
}

- (void)tick:(NSTimer *)timer
{
  [self stepFrame];
  [self stopTimerAtRest:[NSDate timeIntervalSinceReferenceDate]];
}

- (void)stepFrame
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSTimeInterval elapsed = _lastTick > 0 ? MIN(now - _lastTick, 0.1) : FrameInterval;
  _lastTick = now;
  [self lookForLaunchedWindows:now];
  if (now - _lastBounceLook >= BounceLookInterval) {
    [self lookForWindowsOfBouncingTiles:now];
  }
  [self checkLiveness:now];
  if ([self stepBounces:now]) {
    [_view setNeedsDisplay:YES];
  }
  if ([_growing count] > 0) {
    [self stepGrowth:now];
  }
  [self updateLabel:now];
  if (![self magnifies] || _hidden || !_shown) {
    return;
  }
  /* Each reading is a round trip to the server: once a frame near the
   * Dock, far less often when the pointer is far and slow (S-DOCK-052). */
  NSRect bar = [self unionOfFrames:_frames];
  BOOL busy = _armed || _progress > 0;
  if (!busy && !_readSoon && now - _lastRead < SlowReadInterval) {
    return;
  }
  NSPoint pointer;
  if (![self readPointer:&pointer]) {
    return;
  }
  _readSoon = GWPointerIsNearBar(bar, pointer, _lastPointer, now - _lastRead, NearDistance);
  _lastPointer = pointer;
  _lastRead = now;
  BOOL over = NSPointInRect(pointer, bar);
  /* Tiles keep still under anything being dragged, so it can be aimed. */
  CGFloat target = over && !_dragging && !_fileDragOver ? 1 : 0;
  CGFloat along = [self alongOfPoint:pointer];
  BOOL moved = target > 0 && fabs(along - _pointerAlong) >= 0.5;
  if (target > 0) {
    _pointerAlong = along;
  }
  CGFloat step = elapsed / EaseTime;
  CGFloat progress =
      target > _progress ? MIN(target, _progress + step) : MAX(target, _progress - step);
  BOOL armed = over || progress > 0;
  if (progress == _progress && !moved && armed == _armed) {
    return;
  }
  _progress = progress;
  if (armed != _armed) {
    _armed = armed;
    [self updateInputShape];
  }
  [self computeFramesInto:_frames progress:_progress];
  [_view setNeedsDisplay:YES];
  [self touch];
}

#pragma mark - Growing in and labels

/* T-034, S-DOCK-044: from nothing to its full place, fast at first and
 * gently at the end; only once the Dock is on the screen. */
- (void)growIn:(GWDockTile *)tile
{
  if (_shown) {
    [_growing setObject:@([NSDate timeIntervalSinceReferenceDate]) forKey:tile];
    [self ensureTimer];
  }
}

- (CGFloat)growthOf:(GWDockTile *)tile
{
  NSNumber *start = [_growing objectForKey:tile];
  if (start == nil) {
    return 1;
  }
  CGFloat t =
      MIN(MAX(([NSDate timeIntervalSinceReferenceDate] - [start doubleValue]) / GrowTime, 0), 1);
  return 1 - (1 - t) * (1 - t) * (1 - t);
}

- (void)stepGrowth:(NSTimeInterval)now
{
  for (GWDockTile *tile in [[_growing keyEnumerator] allObjects]) {
    if (now - [[_growing objectForKey:tile] doubleValue] >= GrowTime ||
        ![_tiles containsObject:tile]) {
      [_growing removeObjectForKey:tile];
    }
  }
  [self computeFramesInto:_restFrames progress:0];
  [self computeFramesInto:_frames progress:_progress];
  [_view setNeedsDisplay:YES];
  if ([_growing count] == 0) {
    [self reserveEdge];
  }
}

- (void)hideLabel
{
  [_label hide];
  _labelTile = nil;
}

/* T-034, S-DOCK-056: the label comes after the pointer rests on a tile,
 * moves at once to the next tile, follows a magnified tile and goes when
 * the pointer leaves, a drag begins or a menu opens. */
- (void)updateLabel:(NSTimeInterval)now
{
  if (!_shown || _hidden || _dragging || _menuOpen || _springTile != nil || _flashTile != nil) {
    [self hideLabel];
    return;
  }
  NSPoint pointer = _lastPointer;
  if (![self magnifies]) {
    /* Without magnification nothing else reads the pointer. */
    NSTimeInterval interval = _labelTile != nil ? FrameInterval : SlowReadInterval;
    if (now - _labelRead >= interval && [self readPointer:&_labelPointer]) {
      _labelRead = now;
    }
    pointer = _labelPointer;
  }
  GWDockTile *tile = nil;
  NSUInteger index = NSNotFound;
  for (NSUInteger i = 0; i < [_frames count] && i < [_tiles count]; i++) {
    if (NSPointInRect(pointer, [[_frames objectAtIndex:i] rectValue])) {
      tile = [_tiles objectAtIndex:i];
      index = i;
      break;
    }
  }
  if (tile != _labelTile) {
    BOOL showing = [_label visible];
    _labelTile = tile;
    _labelSince = showing ? now - LabelDelay : now;
  }
  if (tile == nil || [tile.name length] == 0) {
    [_label hide];
    return;
  }
  if (now - _labelSince < LabelDelay) {
    return;
  }
  if (_label == nil) {
    _label = [[GWDockLabel alloc] init];
  }
  NSRect cell = [self screenRectForViewRect:[[_frames objectAtIndex:index] rectValue]];
  /* The Trash goes by its name in the user's language; an application
   * by its own name. */
  NSString *text = tile.kind == GWDockTileTrash ? GWLocalized(@"Trash", @"Dock tile") : tile.name;
  [_label showText:text forTile:cell edge:_edge screen:_monitor];
}

#pragma mark - Drawing

/* A hop would leave the bar, which is all that shows without a compositing
 * manager (S-DOCK-085). */
- (CGFloat)liftOfTile:(GWDockTile *)tile at:(NSTimeInterval)now
{
  return _composited ? [(GWDockBounce *)tile.bounce liftAt:now] : 0;
}

/* The icon inside a tile's cell; the running dot is in the room between
 * the icon and the screen edge. */
- (NSRect)iconRectInCell:(NSRect)cell
{
  CGFloat length = _edge == GWScreenEdgeBottom ? NSWidth(cell) : NSHeight(cell);
  CGFloat pad = round(length * Pad / [self restThickness]);
  CGFloat size = length - 2 * pad;
  return NSMakeRect(NSMinX(cell) + pad, NSMinY(cell) + pad, size, size);
}

- (void)drawTilesInView:(GWDockView *)view dirty:(NSRect)dirty
{
  [[NSColor clearColor] set];
  NSRectFill(dirty);
  [self updateVisibleShape];
  NSRect bar = [self currentBar];
  /* Only the flat opaque bar has no clear corners or edges. */
  NSInteger style = _composited ? [self style] : 0;
  BOOL shelf = style == 2 && _edge == GWScreenEdgeBottom;
  if (style == 1) {
    [self drawModernBar:bar];
  }
  else if (shelf) {
    [self drawShelf:bar];
  }
  else if (style == 2) {
    [[NSColor colorWithCalibratedWhite:0.1 alpha:0.55] set];
    [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:4 yRadius:4] fill];
  }
  else {
    /* A flat, square, opaque bar. */
    [[NSColor colorWithCalibratedWhite:ClassicWhite alpha:1.0] set];
    NSRectFill(bar);
  }
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    GWDockTile *tile = [_tiles objectAtIndex:i];
    NSRect cell = [[_frames objectAtIndex:i] rectValue];
    if (!NSIntersectsRect(cell, dirty)) {
      continue;
    }
    if (tile == _pressed && !_dragging) {
      [[NSColor colorWithCalibratedWhite:0.68 alpha:0.57] set];
      NSRectFillUsingOperation(cell, NSCompositeSourceOver);
    }
    NSRect icon = [self iconRectInCell:cell];
    if (shelf) {
      /* The icons stand on the shelf, not on the screen edge. */
      icon = NSOffsetRect(icon, 0, ShelfLift);
    }
    if (tile.bounce != nil) {
      /* A hop, then a pause, until a window shows (S-DOCK-022). */
      icon = GWDockBouncedRect(icon, [self liftOfTile:tile at:now], _edge);
    }
    if (tile.indicators.urgent || tile == _flashTile || tile == _stackTile) {
      [self drawGlowBehind:icon urgent:tile.indicators.urgent];
    }
    if (tile.kind == GWDockTileMiniature) {
      [self drawMiniatureFrame:icon live:![_adoptedMiniatures containsObject:@(tile.windowID)]];
    }
    /* (T-039) The visible part of the art fills the icon box (S-DOCK-054). */
    /* (S-DOCK-055) The image is made for the pixels it is drawn at. */
    NSUInteger pixels = GWDockIconPixels(NSWidth(icon), [self scale]);
    NSImage *image = [tile imageForPixels:pixels];
    NSRect from = [tile artRectForPixels:pixels];
    NSRect art = GWDockArtRect(from.size, icon);
    if (style == 2 && _edge == GWScreenEdgeBottom) {
      [self drawReflectionOfTile:tile art:art floor:ShelfFront pixels:pixels];
    }
    GWDrawImage(image, art, from, NSCompositeSourceOver, 1.0);
    if (tile.isLink) {
      GWDrawLinkArrow(art);
    }
    /* (T-039) Workspace's own tile shows it too (S-DOCK-011). */
    if ((tile.kind == GWDockTileApplication || tile.kind == GWDockTileWorkspace ||
         tile.kind == GWDockTileProgram) &&
        tile.running) {
      /* Centred under the whole tile (S-DOCK-059): the earlier
       * Workspace's sunken mark close to the screen edge, or a glow on
       * the shelf's front edge. */
      GWDockDrawRunningMark(GWDockRunningMarkRect(cell, _edge, [self scale]), [self scale],
                            shelf ? [NSColor colorWithCalibratedRed:0.35 green:0.6 blue:1 alpha:1]
                                  : nil);
    }
    [self drawIndicators:tile.indicators onIcon:icon];
  }
  /* The divider, drawn when tiles lie on both sides (S-DOCK-010). */
  NSUInteger divider = [self applicationSectionEnd];
  if (divider > 0 && divider < [_frames count]) {
    NSRect before = [[_frames objectAtIndex:divider - 1] rectValue];
    NSRect after = [[_frames objectAtIndex:divider] rectValue];
    [[NSColor colorWithCalibratedWhite:0.6 alpha:0.8] set];
    if (_edge == GWScreenEdgeBottom) {
      CGFloat x = floor((NSMaxX(before) + NSMinX(after)) / 2) + 0.5;
      [NSBezierPath strokeLineFromPoint:NSMakePoint(x, NSMinY(bar) + 6)
                                toPoint:NSMakePoint(x, MIN(NSMaxY(before), NSMaxY(after)) - 6)];
    }
    else {
      CGFloat y = floor((NSMinY(before) + NSMaxY(after)) / 2) + 0.5;
      [NSBezierPath strokeLineFromPoint:NSMakePoint(NSMinX(bar) + 6, y)
                                toPoint:NSMakePoint(NSMaxX(bar) - 6, y)];
    }
  }
}

/* (S-DOCK-053, Q-B-0154) The 3D style's reflection under the icon, from the
 * strip the tile keeps; cut short by the bar's lower edge, it shows the
 * strip's upper part. */
- (void)drawReflectionOfTile:(GWDockTile *)tile
                         art:(NSRect)art
                       floor:(CGFloat)floor
                      pixels:(NSUInteger)pixels
{
  NSRect rect = GWDockReflectionRect(art, floor);
  NSImage *strip = [tile reflectionForPixels:pixels];
  if (NSHeight(rect) <= 0 || strip == nil) {
    return;
  }
  NSSize size = [strip size];
  CGFloat full = NSHeight(GWDockReflectionRect(art, NSMinY(art) - NSHeight(art)));
  CGFloat shown = NSHeight(rect) / full;
  GWDrawImage(strip, rect,
              NSMakeRect(0, size.height * (1 - shown), size.width, size.height * shown),
              NSCompositeSourceOver, 1.0);
}

/* (S-DOCK-053) The 3D style at the bottom: a glass shelf seen from above,
 * narrower at the back, with a dark front edge and a faint shadow below.
 * Its height does not depend on magnification (S-DOCK-066). */
- (void)drawShelf:(NSRect)bar
{
  CGFloat left = NSMinX(bar), right = NSMaxX(bar);
  [[NSColor colorWithCalibratedWhite:0 alpha:0.2] set];
  NSRectFillUsingOperation(NSMakeRect(left + 1, 0, NSWidth(bar) - 2, 3), NSCompositeSourceOver);
  [[NSColor colorWithCalibratedWhite:0.58 alpha:1] set];
  NSRectFill(NSMakeRect(left, 3, NSWidth(bar), ShelfFront - 4));
  NSBezierPath *top = [NSBezierPath bezierPath];
  [top moveToPoint:NSMakePoint(left + 0.5, ShelfFront - 0.5)];
  [top lineToPoint:NSMakePoint(right - 0.5, ShelfFront - 0.5)];
  [top lineToPoint:NSMakePoint(right - ShelfSlant, ShelfHeight - 0.5)];
  [top lineToPoint:NSMakePoint(left + ShelfSlant, ShelfHeight - 0.5)];
  [top closePath];
  [[NSColor colorWithCalibratedWhite:1 alpha:0.5] set];
  [top fill];
  [[NSColor colorWithCalibratedWhite:1 alpha:0.9] set];
  [top setLineWidth:1];
  [top stroke];
}

/* (T-039) A light frosted panel flush with the tiles, its corners at the
 * screen edge square and the others rounded, with a light line around it
 * drawn half a pixel inside (S-DOCK-053, S-DOCK-054). */
- (void)drawModernBar:(NSRect)bar
{
  NSRect r = NSInsetRect(bar, 0.5, 0.5);
  /* Corners from the bottom left, anticlockwise; those on the screen edge
   * stay square. */
  NSPoint corners[4] = { NSMakePoint(NSMinX(r), NSMinY(r)), NSMakePoint(NSMaxX(r), NSMinY(r)),
                         NSMakePoint(NSMaxX(r), NSMaxY(r)), NSMakePoint(NSMinX(r), NSMaxY(r)) };
  BOOL square[4] = { _edge == GWScreenEdgeBottom || _edge == GWScreenEdgeLeft,
                     _edge == GWScreenEdgeBottom || _edge == GWScreenEdgeRight,
                     _edge == GWScreenEdgeRight, _edge == GWScreenEdgeLeft };
  NSBezierPath *panel = [NSBezierPath bezierPath];
  [panel moveToPoint:NSMakePoint((corners[0].x + corners[1].x) / 2, corners[0].y)];
  for (NSUInteger i = 1; i <= 4; i++) {
    NSPoint corner = corners[i % 4];
    NSPoint next = corners[(i + 1) % 4];
    if (square[i % 4]) {
      [panel lineToPoint:corner];
    }
    else {
      [panel appendBezierPathWithArcFromPoint:corner toPoint:next radius:BarRadius];
    }
  }
  [panel closePath];
  [[NSColor colorWithCalibratedWhite:0.95 alpha:0.6] set];
  [panel fill];
  [[NSColor colorWithCalibratedWhite:0.95 alpha:0.9] set];
  [panel setLineWidth:1];
  [panel stroke];
}

/* A miniature's tile draws only a frame; the window manager's compositor
 * paints the window's live content into it (S-DOCK-061).  A window
 * minimized before the Dock started is not painted live (S-DOCK-071): its
 * tile shows a plain window, a white page under a title bar, and the
 * application's badge tells whose it is. */
- (void)drawMiniatureFrame:(NSRect)icon live:(BOOL)live
{
  NSBezierPath *path =
      [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(NSInsetRect(icon, -2, -2), 0.5, 0.5)
                                      xRadius:3
                                      yRadius:3];
  [[NSColor colorWithCalibratedWhite:1.0 alpha:0.35] set];
  [path fill];
  [[NSColor colorWithCalibratedWhite:0.0 alpha:0.35] set];
  [path stroke];
  if (live) {
    return;
  }
  NSRect page = NSInsetRect(icon, round(NSWidth(icon) * 0.08), round(NSHeight(icon) * 0.15));
  NSRect bar = page;
  bar.size.height = MAX(2, round(NSHeight(page) * 0.14));
  bar.origin.y = NSMaxY(page) - NSHeight(bar);
  [[NSColor whiteColor] set];
  NSRectFill(page);
  [[NSColor colorWithCalibratedWhite:0.78 alpha:1] set];
  NSRectFill(bar);
  [[NSColor colorWithCalibratedWhite:0.45 alpha:1] set];
  NSFrameRect(page);
}

/* Urgent is an orange glow behind the tile; a sprung or open tile gets
 * a plain highlight (S-DOCK-043, S-DOCK-059). */
- (void)drawGlowBehind:(NSRect)icon urgent:(BOOL)urgent
{
  NSColor *color = urgent ? [NSColor colorWithCalibratedRed:1 green:0.55 blue:0.1 alpha:0.55]
                          : [NSColor colorWithCalibratedWhite:1 alpha:0.3];
  [color set];
  [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(icon, -3, -3)] fill];
}

/* A red pill at the top right with the count, a thin bar along the lower
 * edge for progress (S-DOCK-059). */
- (void)drawIndicators:(GWDockIndicators *)indicators onIcon:(NSRect)icon
{
  if (indicators.progressVisible) {
    NSRect track = NSMakeRect(NSMinX(icon) + 3, NSMinY(icon) + 2, NSWidth(icon) - 6, 5);
    [[NSColor colorWithCalibratedWhite:0.1 alpha:0.85] set];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:2.5 yRadius:2.5] fill];
    if (indicators.progress >= 0) {
      /* Track only while the progress is indeterminate. */
      NSRect fill = NSInsetRect(track, 1, 1);
      fill.size.width = round(NSWidth(fill) * indicators.progress);
      if (NSWidth(fill) > 0) {
        [[NSColor colorWithCalibratedRed:0.2 green:0.78 blue:0.3 alpha:1] set];
        [[NSBezierPath bezierPathWithRoundedRect:fill xRadius:1.5 yRadius:1.5] fill];
      }
    }
  }
  NSString *text = indicators.badgeText;
  if (text == nil) {
    return;
  }
  CGFloat height = MAX(14, round(NSHeight(icon) * 0.36));
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:round(height * 0.7)],
    NSForegroundColorAttributeName : [NSColor whiteColor]
  };
  NSSize size = [text sizeWithAttributes:attributes];
  /* A circle for one digit, a pill for more. */
  CGFloat width = MAX(height, ceil(size.width) + height * 0.6);
  NSRect pill = NSMakeRect(NSMaxX(icon) - width + 2, NSMaxY(icon) - height + 2, width, height);
  [[NSColor colorWithCalibratedRed:0.85 green:0.1 blue:0.1 alpha:1] set];
  [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:height / 2 yRadius:height / 2] fill];
  [text drawAtPoint:NSMakePoint(round(NSMidX(pill) - size.width / 2),
                                round(NSMidY(pill) - size.height / 2))
      withAttributes:attributes];
}

#pragma mark - Pointer gestures

- (NSUInteger)indexOfTileAt:(NSPoint)point
{
  for (NSUInteger i = 0; i < [_frames count]; i++) {
    if (NSPointInRect(point, [[_frames objectAtIndex:i] rectValue])) {
      return i;
    }
  }
  return NSNotFound;
}

- (void)pressAt:(NSPoint)point
{
  /* The layout follows the pointer only once a frame, so a press soon after
   * a fast move would be tested against the tiles of the pointer's last
   * place; laid out for the press itself, it takes the tile drawn under it
   * and one click is enough (S-DOCK-031).  As in a frame, only a point
   * over the bar moves the effect. */
  if ([self magnifies] && _progress > 0 && !_dragging && !_fileDragOver &&
      NSPointInRect(point, [self unionOfFrames:_frames])) {
    CGFloat along = [self alongOfPoint:point];
    if (along != _pointerAlong) {
      _pointerAlong = along;
      [self computeFramesInto:_frames progress:_progress];
    }
  }
  NSUInteger index = [self indexOfTileAt:point];
  _pressed = index != NSNotFound ? [_tiles objectAtIndex:index] : nil;
  _pressOnStack = _pressed != nil && _pressed == _stackTile;
  _pressPoint = point;
  _dragging = NO;
  [_view setNeedsDisplay:YES];
}

- (void)dragTo:(NSPoint)point
{
  if (_pressed == nil) {
    return;
  }
  if (_dragging) {
    /* The tiles make room where the dragged one would land. */
    [self moveTile:_pressed toAlong:[self alongOfPoint:point]];
    return;
  }
  /* A press that moves is a drag, never a click (S-DOCK-031); the
   * Workspace and Trash tiles stay where they are (S-DOCK-036). */
  if (hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
    _dragging = YES;
    [self hideLabel];
    if (_pressed.kind == GWDockTileWorkspace || _pressed.kind == GWDockTileTrash ||
        _pressed.kind == GWDockTileMiniature) {
      _pressed = nil;
    }
    [_view setNeedsDisplay:YES];
  }
}

- (void)releaseAt:(NSPoint)point clicks:(NSInteger)clicks
{
  GWDockTile *tile = _pressed;
  BOOL dragged = _dragging;
  _pressed = nil;
  _dragging = NO;
  [_view setNeedsDisplay:YES];
  if (tile == nil) {
    return;
  }
  if (dragged) {
    [self moveTile:tile toAlong:[self alongOfPoint:point]];
    return;
  }
  if (_pressOnStack && tile != _stackTile) {
    /* The press already put the stack away; its release must not open
     * it again (S-DOCK-047). */
    return;
  }
  /* Every tile answers the first click, whatever a setting of an older
   * version says; the second click of a double click is ignored, so it
   * neither launches twice nor puts a stack away again (S-DOCK-031,
   * S-DOCK-045).  A click counted as the second of a pair whose first one
   * opened nothing here (its press went to another window or to the
   * window manager) is the user's one click and answers. */
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (clicks != 1 && tile == _lastClicked &&
      now - _lastClickTime <= DoubleClickInterval() * clicks) {
    return;
  }
  /* The tiles grow and move while the pointer comes to rest, so the tile
   * under a pointer that did not move can change between press and
   * release; a release that stayed within the drag distance is the click
   * on the pressed tile (S-DOCK-031). */
  BOOL still = hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) <= DragThreshold;
  if (still || [self indexOfTileAt:point] == [_tiles indexOfObjectIdenticalTo:tile]) {
    _lastClicked = tile;
    _lastClickTime = now;
    [self activateTile:tile];
  }
}

/* The middle of a tile in the rest layout, along the Dock. */
- (CGFloat)restAlongOfTileAtIndex:(NSUInteger)index
{
  NSRect rest = [[_restFrames objectAtIndex:index] rectValue];
  return [self alongOfPoint:NSMakePoint(NSMidX(rest), NSMidY(rest))];
}

/* A drag stays in its section; the place is decided by the rest layout,
 * which does not move under the pointer, and the order is saved at once
 * (S-DOCK-036).  An item never leaves the Dock this way (S-DOCK-037). */
- (void)moveTile:(GWDockTile *)tile toAlong:(CGFloat)along
{
  NSUInteger first = 1;
  NSUInteger end = [self applicationSectionEnd];
  if (tile.kind == GWDockTileFolder) {
    first = end;
    end = [self folderSectionEnd];
  }
  NSUInteger place = first;
  for (NSUInteger i = first; i < end; i++) {
    GWDockTile *other = [_tiles objectAtIndex:i];
    if (other == tile) {
      continue;
    }
    if ([self restAlongOfTileAtIndex:i] < along) {
      place++;
    }
  }
  /* Asked for every step of a drag: only a change is written. */
  place = MIN(place, [_tiles count] - 1);
  if ([_tiles indexOfObjectIdenticalTo:tile] == place) {
    return;
  }
  [_tiles removeObjectIdenticalTo:tile];
  [_tiles insertObject:tile atIndex:place];
  [self saveConfiguration];
  [self tilesChanged];
}

#pragma mark - Menus

- (NSMenuItem *)addItem:(NSString *)title
                 action:(SEL)action
                   tile:(GWDockTile *)tile
                     to:(NSMenu *)menu
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
  [item setTarget:self];
  [item setRepresentedObject:tile];
  [menu addItem:item];
  return item;
}

- (void)setMenuOpen:(BOOL)open
{
  _menuOpen = open;
  [self hideLabel];
}

- (NSMenu *)menuAt:(NSPoint)point
{
  /* A menu takes the label's place (S-DOCK-056). */
  [self hideLabel];
  NSUInteger index = [self indexOfTileAt:point];
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  [menu setAutoenablesItems:NO];
  if (index == NSNotFound) {
    if (fabs([self alongOfPoint:point] - _dividerAlong - DividerLength / 2) <= DividerLength) {
      return [self dividerMenu];
    }
    return nil;
  }
  GWDockTile *tile = [_tiles objectAtIndex:index];
  switch (tile.kind) {
    case GWDockTileWorkspace:
      /* Its windows and a new one; Workspace is never quit (S-DOCK-032). */
      [self addWindows:[self windowsOfTile:tile] of:tile to:menu];
      [self addItem:GWLocalized(@"New Workspace Window", @"Dock menu item")
             action:@selector(newWorkspaceWindow:)
               tile:tile
                 to:menu];
      break;
    case GWDockTileTrash:
      [self addItem:GWLocalized(@"Open", @"Dock menu item")
             action:@selector(openTile:)
               tile:tile
                 to:menu];
      [[self addItem:GWLocalized(@"Empty Trash", @"Dock menu item")
              action:@selector(emptyTrashFromTile:)
                tile:tile
                  to:menu] setEnabled:![[GWTrash defaultTrash] isEmpty]];
      break;
    case GWDockTileFolder:
      [self addStackChoicesFor:tile to:menu];
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      [self addItem:GWLocalized(@"Open", @"Dock menu item")
             action:@selector(openTile:)
               tile:tile
                 to:menu];
      [self addItem:GWLocalized(@"Show In File Viewer", @"Dock menu item")
             action:@selector(revealTile:)
               tile:tile
                 to:menu];
      [self addItem:GWLocalized(@"Remove from Dock", @"Dock menu item")
             action:@selector(removeTile:)
               tile:tile
                 to:menu];
      break;
    case GWDockTileMiniature:
      [self addItem:GWLocalized(@"Restore", @"Dock menu item")
             action:@selector(restoreMiniature:)
               tile:tile
                 to:menu];
      [self addItem:GWLocalized(@"Close", @"Dock menu item")
             action:@selector(closeMiniature:)
               tile:tile
                 to:menu];
      break;
    case GWDockTileProgram:
    case GWDockTileApplication:
      [self addApplicationItemsFor:tile to:menu];
      break;
  }
  return menu;
}

/* S-DOCK-032: the windows, Show In File Viewer, then for a running
 * application Hide or Show, Bring to Front and Quit (Force Quit while
 * Option is down), for one that is not running Open, and last Keep in Dock
 * or Remove from Dock.  A plain X11 program has the same menu (S-DOCK-068);
 * it is kept as its desktop entry or program file, and has neither to show
 * or keep when neither is known. */
- (void)addApplicationItemsFor:(GWDockTile *)tile to:(NSMenu *)menu
{
  BOOL program = tile.kind == GWDockTileProgram;
  NSString *file = program ? tile.keepPath : tile.path;
  if (tile.running) {
    [self addWindows:[self windowsOfTile:tile] of:tile to:menu];
  }
  [[self addItem:GWLocalized(@"Show In File Viewer", @"Dock menu item")
          action:@selector(revealTile:)
            tile:tile
              to:menu] setEnabled:file != nil];
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  if (tile.running) {
    if (tile.pid > 0) {
      [self
          addItem:[_hiddenPids containsObject:@(tile.pid)] ? GWLocalized(@"Show", @"Dock menu item")
                                                           : GWLocalized(@"Hide", @"Dock menu item")
           action:@selector(hideTile:)
             tile:tile
               to:menu];
    }
    [self addItem:GWLocalized(@"Bring to Front", @"Dock menu item")
           action:@selector(bringTileToFront:)
             tile:tile
               to:menu];
    /* Option turns Quit into Force Quit, the classic convention. */
    if ([[GWWindowServer sharedServer] optionKeyIsDown]) {
      [self addItem:GWLocalized(@"Force Quit", @"Dock menu item")
             action:@selector(forceQuitTile:)
               tile:tile
                 to:menu];
    }
    else {
      [self addItem:GWLocalized(@"Quit", @"Dock menu item")
             action:@selector(quitTile:)
               tile:tile
                 to:menu];
    }
  }
  else {
    [self addItem:GWLocalized(@"Open", @"Dock menu item")
           action:@selector(openTile:)
             tile:tile
               to:menu];
  }
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  if (tile.pinned) {
    [self addItem:GWLocalized(@"Remove from Dock", @"Dock menu item")
           action:@selector(removeTile:)
             tile:tile
               to:menu];
  }
  else {
    [[self addItem:GWLocalized(@"Keep in Dock", @"Dock menu item")
            action:@selector(keepTile:)
              tile:tile
                to:menu] setEnabled:file != nil];
  }
}

/* The windows a tile's menu lists: a program's own, those of the class of
 * a kept program, Workspace's own, else the application's. */
- (NSArray *)windowsOfTile:(GWDockTile *)tile
{
  if (tile.kind == GWDockTileProgram) {
    return [self windowsOfProgram:tile];
  }
  if (tile.kind == GWDockTileApplication && tile.programKey == nil) {
    return [self windowsOfApplication:tile];
  }
  NSMutableArray *windows = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    NSString *windowClass =
        [window.windowClass length] > 0 ? window.windowClass : window.windowInstance;
    if (tile.kind == GWDockTileWorkspace
            ? window.pid == (int)getpid()
            : [GWFoldedWindowClass(windowClass) isEqualToString:tile.programKey]) {
      [windows addObject:window];
    }
  }
  return windows;
}

- (void)newWorkspaceWindow:(NSMenuItem *)sender
{
  [NSApp sendAction:@selector(newViewerWindow:) to:nil from:self];
}

/* The windows of a program tile still there, in the client list's order. */
- (NSArray *)windowsOfProgram:(GWDockTile *)tile
{
  NSMutableArray *windows = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if ([tile.windowIDs containsObject:@(window.windowID)]) {
      [windows addObject:window];
    }
  }
  return windows;
}

/* The windows of an application, leaving out the programs it started, which
 * have tiles of their own. */
- (NSArray *)windowsOfApplication:(GWDockTile *)tile
{
  NSMutableSet *theirs = [NSMutableSet set];
  for (GWDockTile *each in _tiles) {
    [theirs addObjectsFromArray:each.windowIDs];
  }
  NSSet *processes = [[GWProcessTree currentTree] processesStartedBy:tile.pid];
  NSMutableArray *windows = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if (window.pid > 0 && ![theirs containsObject:@(window.windowID)] &&
        (window.pid == tile.pid || [processes containsObject:@(window.pid)])) {
      [windows addObject:window];
    }
  }
  return windows;
}

/* The window list heads the menu, the active window marked (S-DOCK-032). */
- (void)addWindows:(NSArray *)windows of:(GWDockTile *)tile to:(NSMenu *)menu
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  unsigned long active =
      [[[server longsOfProperty:@"_NET_ACTIVE_WINDOW"
                         window:[server rootWindow]] firstObject] unsignedLongValue];
  BOOL added = NO;
  for (GWClientWindow *window in windows) {
    if ([window.title length] == 0) {
      continue;
    }
    NSMenuItem *item = [self addItem:window.title
                              action:@selector(chooseWindow:)
                                tile:tile
                                  to:menu];
    [item setTag:(NSInteger)window.windowID];
    [item setState:window.windowID == active ? NSOnState : NSOffState];
    added = YES;
  }
  if (added) {
    [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  }
}

- (void)chooseWindow:(NSMenuItem *)sender
{
  [[GWWindowServer sharedServer] activateWindow:(GWWindowID)[sender tag]];
}

/* Each window is asked to close; the program decides (S-DOCK-068). */
- (void)quitProgram:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  for (NSNumber *window in tile.windowIDs) {
    [[GWWindowServer sharedServer] closeWindow:[window unsignedLongValue]];
  }
}

- (void)forceQuitTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if ([_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return;
  }
  BOOL program = tile.kind == GWDockTileProgram;
  NSArray *windows = program ? tile.windowIDs : [self windowIDsOfTile:tile];
  NSSet *pids = program ? tile.pids : [NSSet setWithObject:@(tile.pid)];
  for (NSNumber *pid in pids) {
    if ([pid intValue] > 1 && [pid intValue] != (int)getpid()) {
      kill([pid intValue], SIGKILL);
    }
  }
  /* A program that publishes no process is ended through its connection. */
  for (NSNumber *window in windows) {
    [[GWWindowServer sharedServer] killClientOfWindow:[window unsignedLongValue]];
  }
}

- (NSMenu *)protocolMenuAtScreenPoint:(NSPoint)point
{
  NSPoint local = [[self window] convertScreenToBase:point];
  return [self menuAt:[_view convertPoint:local fromView:nil]];
}

/* The Dock settings, applied through the defaults like the preferences
 * do, with the check marks read from them (S-DOCK-034). */
- (NSMenu *)dividerMenu
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  [menu setAutoenablesItems:NO];
  NSMenu *positions =
      [[NSMenu alloc] initWithTitle:GWLocalized(@"Position on Screen", @"Dock menu item")];
  [positions setAutoenablesItems:NO];
  NSArray *titles = @[
    GWLocalizedNoop(@"Left", @"Dock menu item"), GWLocalizedNoop(@"Bottom", @"Dock menu item"),
    GWLocalizedNoop(@"Right", @"Dock menu item")
  ];
  NSArray *codes = @[ @0, @2, @1 ];
  GWScreenEdge edges[] = { GWScreenEdgeLeft, GWScreenEdgeBottom, GWScreenEdgeRight };
  for (NSUInteger i = 0; i < 3; i++) {
    NSMenuItem *item = [self addItem:GWLocalizedKey([titles objectAtIndex:i])
                              action:@selector(choosePosition:)
                                tile:nil
                                  to:positions];
    [item setTag:[[codes objectAtIndex:i] integerValue]];
    [item setState:_edge == edges[i] ? NSOnState : NSOffState];
  }
  NSMenuItem *position = [[NSMenuItem alloc] initWithTitle:[positions title]
                                                    action:NULL
                                             keyEquivalent:@""];
  [menu addItem:position];
  [menu setSubmenu:positions forItem:position];
  NSMenu *styles = [[NSMenu alloc] initWithTitle:GWLocalized(@"Style", @"Dock menu item")];
  [styles setAutoenablesItems:NO];
  NSInteger current = [self style];
  NSArray *styleTitles = @[
    GWLocalizedNoop(@"Classic", @"Dock menu item"), GWLocalizedNoop(@"Modern", @"Dock menu item"),
    GWLocalizedNoop(@"3D", @"Dock menu item")
  ];
  for (NSUInteger i = 0; i < [styleTitles count]; i++) {
    NSMenuItem *item = [self addItem:GWLocalizedKey([styleTitles objectAtIndex:i])
                              action:@selector(chooseStyle:)
                                tile:nil
                                  to:styles];
    [item setTag:(NSInteger)i];
    [item setState:current == (NSInteger)i ? NSOnState : NSOffState];
  }
  NSMenuItem *style = [[NSMenuItem alloc] initWithTitle:[styles title]
                                                 action:NULL
                                          keyEquivalent:@""];
  [menu addItem:style];
  [menu setSubmenu:styles forItem:style];
  [self addItem:_magnify ? GWLocalized(@"Turn Magnification Off", @"Dock menu item")
                         : GWLocalized(@"Turn Magnification On", @"Dock menu item")
         action:@selector(toggleMagnification:)
           tile:nil
             to:menu];
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  [self addItem:GWLocalized(@"Dock Preferences...", @"Dock menu item")
         action:@selector(showDockPreferences:)
           tile:nil
             to:menu];
  return menu;
}

- (void)showDockPreferences:(NSMenuItem *)sender
{
  GWPreferencesWindow *preferences = [GWPreferencesWindow sharedWindow];
  [preferences showWindow:nil];
  /* The pane that holds the Dock settings (S-PREF-107). */
  [preferences showPane:@"Desktop"];
  [NSApp activateIgnoringOtherApps:YES];
}

/* The menu's top left corner, beside the bar on the side that faces the
 * middle of the screen and clear of the pointer (S-DOCK-035). */
- (NSPoint)menuLocationFor:(NSMenu *)menu at:(NSPoint)point
{
  NSRect bar = [self unionOfFrames:_frames];
  NSSize size = GWDockMenuSize(menu);
  switch (_edge) {
    case GWScreenEdgeLeft:
      return NSMakePoint(NSMaxX(bar) + 4, point.y + size.height / 2);
    case GWScreenEdgeRight:
      return NSMakePoint(NSMinX(bar) - 4 - size.width, point.y + size.height / 2);
    default:
      return NSMakePoint(point.x - size.width / 2, NSMaxY(bar) + 4 + size.height);
  }
}

- (void)openTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  /* "Open" on a folder opens the folder itself, not its stack. */
  if (tile.kind == GWDockTileFolder) {
    [_dockOwner dockOpenFolder:tile.path];
    return;
  }
  [self activateTile:tile];
}

- (void)revealTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  [_dockOwner dockRevealPath:tile.kind == GWDockTileProgram ? tile.keepPath : tile.path];
}

/* An application that ended while the menu was open is left alone
 * (S-DOCK-032). */
- (BOOL)tileIsLive:(GWDockTile *)tile
{
  return tile.running && tile.pid > 0 && [_tiles indexOfObjectIdenticalTo:tile] != NSNotFound;
}

/* S-PLAT-305: the window ids of the application and the processes it
 * started. */
- (NSArray *)shownWindowsAmong:(NSArray *)windows
{
  NSMutableArray *shown = [NSMutableArray array];
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if (window.mapped && !window.hidden && [windows containsObject:@(window.windowID)]) {
      [shown addObject:@(window.windowID)];
    }
  }
  return shown;
}

- (NSArray *)windowIDsOfTile:(GWDockTile *)tile
{
  NSSet *processes = [[GWProcessTree currentTree] processesStartedBy:tile.pid];
  return GWDockWindowIDsOfProcesses(
      [[GWWindowServer sharedServer] clientWindowsForTaskbar:NO],
      [processes setByAddingObject:@(tile.pid)]);
}

/* The process that published the window, 0 when none did. */
- (int)processOfWindow:(NSNumber *)window
{
  return [[[[GWWindowServer sharedServer] longsOfProperty:@"_NET_WM_PID"
                                                   window:[window unsignedLongValue]] firstObject]
      intValue];
}

/* Hide is not minimize: the windows a Hide put away get no miniature
 * (S-DOCK-061).  listed is the window manager's list.  An application that
 * hid offers Show (S-DOCK-032); a newly listed window is looked at again
 * once it has waited for the rest of its Hide. */
- (NSArray *)miniaturesWithoutHidden:(NSArray *)show listed:(NSArray *)listed
{
  NSArray *kept = [_putAway miniaturesToShow:show
      listed:listed
      now:[NSDate timeIntervalSinceReferenceDate]
      processOf:^int(NSNumber *window) {
        return [self processOfWindow:window];
      }
      showsWindows:^BOOL(int pid) {
        return [self process:pid showsWindowBesides:listed];
      }];
  for (NSNumber *pid in _putAway.processesPutAway) {
    GWDockTile *tile = [self tileForProcess:[pid intValue]];
    if (tile != nil) {
      if (_hiddenPids == nil) {
        _hiddenPids = [NSMutableSet set];
      }
      [_hiddenPids addObject:@(tile.pid)];
    }
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(updateMiniatureTiles)
                                             object:nil];
  [self markPutAwayWindows];
  if (_putAway.nextDecision > 0) {
    [self
        performSelector:@selector(updateMiniatureTiles)
             withObject:nil
             afterDelay:MAX(0.01, _putAway.nextDecision - [NSDate timeIntervalSinceReferenceDate])];
  }
  return kept;
}

/* Whether pid has a window of its own on the screen that the window
 * manager does not list as being minimized. */
- (BOOL)process:(int)pid showsWindowBesides:(NSArray *)listed
{
  for (GWClientWindow *window in [[GWWindowServer sharedServer] clientWindowsForTaskbar:YES]) {
    if (window.pid == pid && window.mapped && !window.hidden && !window.secondary &&
        ![listed containsObject:@(window.windowID)]) {
      return YES;
    }
  }
  return NO;
}

/* The windows a click on an application's tile brings back, given those
 * of the application and its processes, the window manager's stacking
 * order and whether the Dock hid it.  The windows on the screen come
 * forward and the ones its Hide put away come back; those minimized
 * before stay minimized.  With nothing else to show, the minimized one on
 * top comes back (S-DOCK-014). */
- (NSArray *)windowsToBringBackAmong:(NSArray *)clients stacking:(NSArray *)stacking
{
  NSMutableArray *shown = [NSMutableArray array];
  NSMutableArray *minimized = [NSMutableArray array];
  for (GWClientWindow *window in clients) {
    if (window.mapped && !window.hidden) {
      [shown addObject:@(window.windowID)];
    }
    else {
      [minimized addObject:@(window.windowID)];
    }
  }
  NSArray *putAway = [_putAway windowsAmong:minimized];
  [_putAway forgetWindows:putAway];
  [self markPutAwayWindows];
  [shown addObjectsFromArray:putAway];
  if ([shown count] == 0 && [minimized count] > 0) {
    NSNumber *top = [minimized firstObject];
    for (NSNumber *window in minimized) {
      if ([stacking indexOfObject:window] != NSNotFound &&
          ([stacking indexOfObject:top] == NSNotFound ||
           [stacking indexOfObject:window] > [stacking indexOfObject:top])) {
        top = window;
      }
    }
    [shown addObject:top];
  }
  return shown;
}

/* Hide: a GNUstep application hides itself (here by minimizing its
 * windows); the windows of any other program are minimized.  The Dock
 * records the state, which is not reported (S-PLAT-305), and which windows
 * it put away.  Unhide is the click on the tile: the application is asked
 * to unhide and the windows put away come back (S-DOCK-014). */
- (void)hideTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if (![self tileIsLive:tile]) {
    return;
  }
  BOOL program = tile.kind == GWDockTileProgram;
  if ([_hiddenPids containsObject:@(tile.pid)]) {
    if (program) {
      [self raiseWindowsOfProgram:tile];
    }
    else {
      [self activateRunningTile:tile];
    }
    return;
  }
  NSArray *windows = [self putAwayWindowsOfTile:tile];
  id<GWDockApplicationRequests> application = program ? nil : [self applicationProxyOf:tile];
  if (application != nil) {
    @try {
      [application hide:nil];
    }
    @catch (NSException *exception) {
      /* It ended meanwhile: nothing is left to hide. */
    }
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  for (NSNumber *window in windows) {
    [server minimizeWindow:[window unsignedLongValue]];
  }
}

/* Records the tile as hidden and the windows of it on the screen as put
 * away, and returns those.  Only the windows on the screen are put away:
 * one minimized before keeps its miniature and stays minimized when the
 * program is shown. */
- (NSArray *)putAwayWindowsOfTile:(GWDockTile *)tile
{
  NSArray *windows =
      [self shownWindowsAmong:tile.kind == GWDockTileProgram ? tile.windowIDs
                                                             : [self windowIDsOfTile:tile]];
  [_putAway noteWindows:windows];
  [self markPutAwayWindows];
  if (_hiddenPids == nil) {
    _hiddenPids = [NSMutableSet set];
  }
  if (tile.pid > 0) {
    [_hiddenPids addObject:@(tile.pid)];
  }
  return windows;
}

/* The running tiles of programs that serve no GNUstep application name:
 * they do not hear the toolkit's Hide Others and Show All.  A plain X11
 * program need not publish its process, so it counts by its windows.
 * Looking up the name asks the local name server only, not the program. */
- (NSArray *)tilesDeafToWorkspaceNotices
{
  NSMutableArray *deaf = [NSMutableArray array];
  NSPortNameServer *names = [NSPortNameServer systemDefaultPortNameServer];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileProgram) {
      if (tile.running && [tile.windowIDs count] > 0) {
        [deaf addObject:tile];
      }
      continue;
    }
    if (tile.kind == GWDockTileWorkspace || ![self tileIsLive:tile]) {
      continue;
    }
    if ([tile.name length] > 0 && [names portForName:tile.name onHost:@""] != nil) {
      continue;
    }
    [deaf addObject:tile];
  }
  return deaf;
}

/* S-PLAT-305: Hide Others of any GNUstep application, Workspace's own
 * included, minimizes the windows of the other programs. */
- (void)hideOtherApplications:(NSNotification *)notice
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  for (GWDockTile *tile in [self tilesDeafToWorkspaceNotices]) {
    for (NSNumber *window in [self putAwayWindowsOfTile:tile]) {
      [server minimizeWindow:[window unsignedLongValue]];
    }
  }
}

/* S-PLAT-305: Show All brings back what a Hide put away, without taking
 * the focus from the application that asked. */
- (void)unhideAllApplications:(NSNotification *)notice
{
  GWWindowServer *server = [GWWindowServer sharedServer];
  for (GWDockTile *tile in [self tilesDeafToWorkspaceNotices]) {
    [_hiddenPids removeObject:@(tile.pid)];
    NSArray *putAway = [_putAway
        windowsAmong:tile.kind == GWDockTileProgram ? tile.windowIDs : [self windowIDsOfTile:tile]];
    [_putAway forgetWindows:putAway];
    for (NSNumber *window in putAway) {
      [server restoreWindow:[window unsignedLongValue]];
    }
  }
  [self markPutAwayWindows];
}

- (void)bringTileToFront:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if (tile.kind == GWDockTileProgram) {
    [self activateTile:tile];
  }
  else if ([self tileIsLive:tile]) {
    [self bringToFront:tile];
  }
}

/* A GNUstep application terminates itself, asking about unsaved work as
 * it likes; for the others every window gets the close request and a
 * process that still runs after the grace interval gets SIGTERM
 * (S-PLAT-305). */
- (void)quitTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if (tile.kind == GWDockTileProgram) {
    [self quitProgram:sender];
    return;
  }
  if (![self tileIsLive:tile]) {
    return;
  }
  id<GWDockApplicationRequests> application = [self applicationProxyOf:tile];
  if (application != nil) {
    @try {
      [application terminate:nil];
    }
    @catch (NSException *exception) {
      /* It ended meanwhile: nothing is left to quit. */
    }
    return;
  }
  for (NSNumber *window in [self windowIDsOfTile:tile]) {
    [[GWWindowServer sharedServer] closeWindow:[window unsignedLongValue]];
  }
  [self performSelector:@selector(terminateIfRunning:)
             withObject:@(tile.pid)
             afterDelay:GWDockQuitGraceInterval];
}

- (void)terminateIfRunning:(NSNumber *)pid
{
  [_hiddenPids removeObject:pid];
  if ([GWProcessTree processIsRunning:[pid intValue]]) {
    kill([pid intValue], SIGTERM);
  }
}

- (void)keepTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if ([_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return;
  }
  if (tile.kind == GWDockTileProgram) {
    tile = [self keptTileOfProgramTile:tile];
    if (tile == nil) {
      return;
    }
  }
  tile.pinned = YES;
  [self saveConfiguration];
  [self tilesChanged];
}

/* A plain X11 program is kept as its desktop entry or program file: an
 * application tile takes the program tile's place, with its windows and
 * processes, and stays when the program ends (S-DOCK-016, S-DOCK-068). */
- (GWDockTile *)keptTileOfProgramTile:(GWDockTile *)program
{
  if (program.keepPath == nil) {
    return nil;
  }
  GWDockTile *tile = [self applicationTileFor:nil path:program.keepPath];
  NSUInteger place = [_tiles indexOfObjectIdenticalTo:program];
  if (tile == nil) {
    tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication
                                       name:program.name
                                       path:program.keepPath];
    tile.image = program.image;
    [_tiles replaceObjectAtIndex:place withObject:tile];
  }
  else {
    [self removeTileFromList:program];
  }
  [self attachProgram:@{
    GWProgramKey : program.programKey,
    GWProgramWindows : program.windowIDs ?: @[],
    GWProgramPids : program.pids ?: [NSSet set]
  }
               toTile:tile];
  return tile;
}

/* A running application keeps its tile, unpinned, until it quits
 * (S-DOCK-016). */
- (void)removeTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if ([_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return;
  }
  tile.pinned = NO;
  if (tile.kind == GWDockTileFolder) {
    [self forgetStackOfPath:tile.path];
  }
  if (tile.kind == GWDockTileFolder || !tile.running) {
    [self removeTileFromList:tile];
  }
  [self updatePileOf:tile];
  [self saveConfiguration];
  [self tilesChanged];
}

- (void)emptyTrashFromTile:(NSMenuItem *)sender
{
  /* The engine asks before anything is removed. */
  [[GWOperations sharedOperations] emptyTrash];
}

- (void)choosePosition:(NSMenuItem *)sender
{
  [self setSetting:PositionKey to:@([sender tag])];
}

- (void)chooseStyle:(NSMenuItem *)sender
{
  [self setSetting:StyleKey to:@([sender tag])];
}

- (void)toggleMagnification:(NSMenuItem *)sender
{
  [self setSetting:MagnifyKey to:@(!_magnify)];
}

/* The menu writes through the description the Desktop pane uses, so both
 * post the one notice this controller observes (S-PREF-203). */
- (void)setSetting:(NSString *)key to:(id)value
{
  [GWPreferencesDescriptions setValue:value
                                   of:[GWPreferencesDescriptions descriptionForKey:key]
                                   in:[NSUserDefaults standardUserDefaults]];
  [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Stacks

/* The tile's rectangle on the screen. */
- (NSRect)screenRectOfTile:(GWDockTile *)tile
{
  NSUInteger index = [_tiles indexOfObjectIdenticalTo:tile];
  if (index == NSNotFound || index >= [_frames count]) {
    return NSZeroRect;
  }
  return [self screenRectForViewRect:[[_frames objectAtIndex:index] rectValue]];
}

/* The view and sort codes kept for a folder (S-DOCK-017). */
- (NSInteger)stackSetting:(NSString *)key ofTile:(GWDockTile *)tile
{
  NSDictionary *stacks = [[NSUserDefaults standardUserDefaults] dictionaryForKey:StacksKey];
  id entry = [stacks objectForKey:tile.path];
  NSInteger value =
      [entry isKindOfClass:[NSDictionary class]] ? [[entry objectForKey:key] integerValue] : 0;
  return value >= 0 && value <= 3 ? value : 0;
}

- (void)setStackSetting:(NSString *)key value:(NSInteger)value ofTile:(GWDockTile *)tile
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *stacks =
      [[defaults dictionaryForKey:StacksKey] mutableCopy] ?: [NSMutableDictionary dictionary];
  NSMutableDictionary *entry = [[stacks objectForKey:tile.path] mutableCopy];
  if (![entry isKindOfClass:[NSMutableDictionary class]]) {
    entry = [NSMutableDictionary dictionaryWithDictionary:@{ @"view" : @0, @"sort" : @0 }];
  }
  [entry setObject:@(value) forKey:key];
  [stacks setObject:entry forKey:tile.path];
  [defaults setObject:stacks forKey:StacksKey];
  [defaults synchronize];
}

/* A removed folder takes its stack settings along. */
- (void)forgetStackOfPath:(NSString *)path
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary *stacks = [defaults dictionaryForKey:StacksKey];
  if (path != nil && [stacks objectForKey:path] != nil) {
    NSMutableDictionary *rest = [stacks mutableCopy];
    [rest removeObjectForKey:path];
    [defaults setObject:rest forKey:StacksKey];
    [defaults synchronize];
  }
}

/* The folder tile's choices: the old Dock's two, and how the tile looks
 * (the classic convention). */
static NSArray *StackChoices(void)
{
  return @[
    @[
      GWLocalizedNoop(@"View Content as", @"Dock menu item"), @"view",
      @[
        GWLocalizedNoop(@"Automatic", @"Dock menu item"),
        GWLocalizedNoop(@"Fan", @"Dock menu item"), GWLocalizedNoop(@"Grid", @"Dock menu item"),
        GWLocalizedNoop(@"List", @"Dock menu item")
      ]
    ],
    @[
      GWLocalizedNoop(@"Sort Content by", @"Dock menu item"), @"sort",
      @[
        GWLocalizedNoop(@"Name", @"Dock menu item"),
        GWLocalizedNoop(@"Date Added", @"Dock menu item"),
        GWLocalizedNoop(@"Date Modified", @"Dock menu item"),
        GWLocalizedNoop(@"Kind", @"Dock menu item")
      ]
    ],
    @[
      GWLocalizedNoop(@"Display as", @"Dock menu item"), @"display",
      @[
        GWLocalizedNoop(@"Folder", @"Dock menu item"),
        GWLocalizedNoop(@"Stack", @"Dock menu item")
      ]
    ]
  ];
}

- (void)addStackChoicesFor:(GWDockTile *)tile to:(NSMenu *)menu
{
  NSArray *groups = StackChoices();
  for (NSArray *group in groups) {
    NSString *key = [group objectAtIndex:1];
    NSInteger current = [self stackSetting:key ofTile:tile];
    NSMenu *choices = [[NSMenu alloc] initWithTitle:GWLocalizedKey([group objectAtIndex:0])];
    [choices setAutoenablesItems:NO];
    NSArray *titles = [group objectAtIndex:2];
    for (NSUInteger code = 0; code < [titles count]; code++) {
      NSMenuItem *item = [self addItem:GWLocalizedKey([titles objectAtIndex:code])
                                action:@selector(chooseStackSetting:)
                                  tile:tile
                                    to:choices];
      [item setTag:(NSInteger)code];
      [item setState:(NSInteger)code == current ? NSOnState : NSOffState];
    }
    NSMenuItem *parent = [[NSMenuItem alloc] initWithTitle:GWLocalizedKey([group objectAtIndex:0])
                                                    action:NULL
                                             keyEquivalent:@""];
    [menu addItem:parent];
    [menu setSubmenu:choices forItem:parent];
  }
}

- (void)chooseStackSetting:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if ([_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return;
  }
  for (NSArray *group in StackChoices()) {
    if ([[[sender menu] title] isEqualToString:GWLocalizedKey([group objectAtIndex:0])]) {
      [self setStackSetting:[group objectAtIndex:1] value:[sender tag] ofTile:tile];
    }
  }
  [self updatePileOf:tile];
}

/* A click on a folder shows its stack; a click on the tile of the open
 * stack closes it (S-DOCK-045, S-DOCK-047). */
- (void)toggleStackOf:(GWDockTile *)tile
{
  BOOL wasOpen = tile == _stackTile;
  [_stack close];
  if (wasOpen) {
    return;
  }
  GWDockStack *stack =
      [[GWDockStack alloc] initWithFolder:tile.path
                                     view:(GWDockStackView)[self stackSetting:@"view" ofTile:tile]
                                     sort:(GWDockStackSort)[self stackSetting:@"sort" ofTile:tile]
                                     edge:_edge
                                 tileRect:[self screenRectOfTile:tile]
                                    owner:self];
  _stack = stack;
  _stackTile = tile;
  [_view setNeedsDisplay:YES];
  [stack showFromView:_view];
}

- (BOOL)stack:(GWDockStack *)stack openPath:(NSString *)path
{
  BOOL folder = NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder &&
      ![GWOperations isPackage:path]) {
    [_dockOwner dockOpenFolder:path];
    return YES;
  }
  return [GWLauncher openFile:path];
}

- (void)stackDidClose:(GWDockStack *)stack
{
  if (stack != _stack) {
    return;
  }
  _stack = nil;
  _stackTile = nil;
  [_view setNeedsDisplay:YES];
}

/* The press went no further, so it never reached the desktop; the desktop
 * is told, so that one on its empty space still clears its selection
 * (S-DESK-005).  The Dock's window is larger than the part that takes the
 * pointer, the bar at rest and the whole room once magnification is armed
 * (S-DOCK-005); a press beside the bar lands on what lies behind it. */
- (void)stack:(GWDockStack *)stack putAwayByPressAt:(NSPoint)point
{
  NSRect area = _armed ? [self windowFrame] : [self screenRectForViewRect:[self restBar]];
  GWDesktopWindowController *desktop = [(GWAppDelegate *)[NSApp delegate] desktop];
  [desktop stackPutAwayByPressAt:point window:[self window] takesPointerIn:area];
}

/* A drag on the bar is the Dock's; beside it, where the window keeps room
 * for magnification and the user sees the desktop, it is the desktop's
 * (S-DOCK-005).  Tiles keep their size under a drag (S-DOCK-039), so the
 * bar at rest is what the user sees. */
- (NSView *)desktopViewForDrag:(id<NSDraggingInfo>)info
{
  /* The drag's place is in the window's base coordinates, which a scale
   * factor makes device pixels; the bar is laid out in the view's points. */
  NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
  if (NSPointInRect(point, [self restBar])) {
    return nil;
  }
  return [[(GWAppDelegate *)[NSApp delegate] desktop] dropView];
}

#pragma mark - Spring-loading

- (BOOL)springLoadingOn
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  return [defaults objectForKey:SpringKey] == nil || [defaults boolForKey:SpringKey];
}

/* A file drag that rests on a tile springs it open after the delay of
 * folder windows (S-DOCK-043). */
- (void)trackSpringOver:(GWDockTile *)tile
{
  if (_flashTile != nil) {
    /* The flash owns the highlight; drag updates wait for it. */
    return;
  }
  BOOL springs = tile != nil && [self springLoadingOn] &&
                 (tile.kind == GWDockTileWorkspace || tile.kind == GWDockTileFolder ||
                  (tile.kind == GWDockTileApplication && tile.running));
  if (!springs) {
    tile = nil;
  }
  if (tile == _springTile) {
    return;
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(spring) object:nil];
  _springTile = tile;
  if (tile != nil) {
    [self performSelector:@selector(spring)
               withObject:nil
               afterDelay:[[GWSettings sharedSettings] springLoadingDelay]
                  inModes:@[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]];
  }
}

- (void)spring
{
  if (_springTile == nil) {
    return;
  }
  _flashTile = _springTile;
  [_view setNeedsDisplay:YES];
  [self performSelector:@selector(springOpen)
             withObject:nil
             afterDelay:FlashTime
                inModes:@[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]];
}

/* A window that was not there before is the drag's own, to be closed by
 * its drop; one already open stays. */
- (void)springOpenFolder:(NSString *)path
{
  NSArray *before = [[NSApp windows] copy];
  [_dockOwner dockOpenFolder:path];
  for (NSWindow *window in [NSApp windows]) {
    if (![before containsObject:window] && [window isVisible] &&
        [[window windowController] respondsToSelector:@selector(selectedPaths)]) {
      _sprungWindow = window;
    }
  }
}

- (void)springOpen
{
  GWDockTile *tile = _flashTile;
  _flashTile = nil;
  _springTile = nil;
  [_view setNeedsDisplay:YES];
  if (tile == nil || [_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return;
  }
  switch (tile.kind) {
    case GWDockTileWorkspace:
      [self springOpenFolder:@"/"];
      break;
    case GWDockTileFolder:
      [self springOpenFolder:tile.path];
      break;
    case GWDockTileApplication:
      [self bringToFront:tile];
      break;
    default:
      break;
  }
}

/* The Trash tile turns into the eject symbol while disks are carried over
 * the Dock, wherever on it the pointer is (S-DOCK-040). */
- (void)showEjectOnTrash:(BOOL)show
{
  if (show != _trashShowsEject) {
    _trashShowsEject = show;
    [self updateTrashImage];
  }
}

- (void)openGapAt:(NSUInteger)index beforeDivider:(BOOL)before
{
  if (index == _gapIndex && (index == NSNotFound || before == _gapBeforeDivider)) {
    return;
  }
  _gapIndex = index;
  _gapBeforeDivider = before;
  [self computeFramesInto:_frames progress:_progress];
  [_view setNeedsDisplay:YES];
  [self touch];
}

- (void)dragEnded
{
  _fileDragOver = NO;
  [self openGapAt:NSNotFound beforeDivider:NO];
  [self showEjectOnTrash:NO];
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(spring) object:nil];
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(springOpen) object:nil];
  _springTile = nil;
  if (_flashTile != nil) {
    _flashTile = nil;
    [_view setNeedsDisplay:YES];
  }
}

#pragma mark - Drops

- (NSArray *)draggedPaths:(id<NSDraggingInfo>)info
{
  id paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  return [paths isKindOfClass:[NSArray class]] ? paths : @[];
}

- (GWDockTile *)tileForDrop:(id<NSDraggingInfo>)info
{
  NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
  NSUInteger index = [self indexOfTileAt:point];
  return index != NSNotFound ? [_tiles objectAtIndex:index] : nil;
}

- (BOOL)allPaths:(NSArray *)paths pass:(BOOL (*)(NSString *))test
{
  for (NSString *path in paths) {
    if (!test(path)) {
      return NO;
    }
  }
  return [paths count] > 0;
}

- (BOOL)tile:(GWDockTile *)tile takes:(NSArray *)paths modifiers:(NSUInteger)modifiers
{
  return GWApplicationTakesDroppedPaths(tile.path, paths, modifiers);
}

static BOOL IsKeepable(NSString *path)
{
  return IsLaunchable(path) || IsPlainFolder(path);
}

/* Where a tile kept by a drop at along would go: the first place in its
 * section whose resting middle lies further on. */
- (NSUInteger)insertionIndexForApplication:(BOOL)application atAlong:(CGFloat)along
{
  NSUInteger first = application ? 1 : [self applicationSectionEnd];
  NSUInteger end = application ? [self applicationSectionEnd] : [self folderSectionEnd];
  NSUInteger place = first;
  while (place < end && [self restAlongOfTileAtIndex:place] < along) {
    place++;
  }
  return place;
}

/* A drag from a window offers to move, copy or link, never to delete, and a
 * drop answered with what was not offered never arrives: the Trash and an
 * eject answer with a move then. */
static NSDragOperation DiscardOperation(id<NSDraggingInfo> info)
{
  NSDragOperation offered = [info draggingSourceOperationMask];
  return offered & NSDragOperationDelete ? NSDragOperationDelete : offered & NSDragOperationMove;
}

/* What a drop at the tile under the pointer would do (S-DOCK-038 to
 * S-DOCK-042). */
- (NSDragOperation)dropOperation:(id<NSDraggingInfo>)info
{
  [self hideLabel];
  _fileDragOver = YES;
  NSArray *paths = [self draggedPaths:info];
  GWDockTile *tile = [self tileForDrop:info];
  NSUInteger gap = NSNotFound;
  BOOL application = NO;
  if (tile == nil && [self allPaths:paths pass:IsKeepable]) {
    NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
    application = IsLaunchable([paths firstObject]);
    gap = [self insertionIndexForApplication:application atAlong:[self alongOfPoint:point]];
  }
  else if (KeptAfter(tile) != NULL && [self allPaths:paths pass:KeptAfter(tile)]) {
    application = YES;
    gap = [_tiles indexOfObjectIdenticalTo:tile] + 1;
  }
  [self openGapAt:gap beforeDivider:application];
  [self showEjectOnTrash:[paths count] > 0 &&
                         GWPathsAreAllMountPoints(
                             paths, GWMountsOfDragSession([info draggingSequenceNumber]))];
  [self trackSpringOver:[paths count] > 0 ? tile : nil];
  if ([paths count] == 0) {
    return NSDragOperationNone;
  }
  /* Asked on every pointer motion, and answering looks at every dragged
   * path: the answer of one drag session over one tile is kept. */
  NSArray *question = @[
    @([info draggingSequenceNumber]), @(tile != nil ? (NSInteger)tile.kind : -1), tile.path ?: @"",
    @(GWModifiersOfDrag(info))
  ];
  if (![question isEqualToArray:_dropQuestion]) {
    _dropQuestion = question;
    _dropAnswer = [self operationForPaths:paths onTile:tile info:info];
  }
  return _dropAnswer;
}

- (NSDragOperation)operationForPaths:(NSArray *)paths
                              onTile:(GWDockTile *)tile
                                info:(id<NSDraggingInfo>)info
{
  /* Applications dropped on an application tile or on the Workspace tile
   * are kept after it, wherever on the tile the pointer is, as in the old
   * Dock (S-DOCK-038). */
  if (KeptAfter(tile) != NULL && [self allPaths:paths pass:KeptAfter(tile)]) {
    return NSDragOperationCopy;
  }
  if (tile != nil && tile.kind == GWDockTileWorkspace) {
    return NSDragOperationNone;
  }
  if (tile == nil) {
    return [self allPaths:paths pass:IsKeepable] ? NSDragOperationCopy : NSDragOperationNone;
  }
  switch (tile.kind) {
    case GWDockTileTrash: {
      /* Disks are ejected, never recycled; the root cannot be (S-DESK-039). */
      NSArray *mounts = GWMountsOfDragSession([info draggingSequenceNumber]);
      BOOL anyDisk = NO;
      for (NSString *path in paths) {
        anyDisk = anyDisk || GWPathIsMountPoint(path, mounts);
      }
      if (anyDisk) {
        return GWPathsAreAllMountPoints(paths, mounts) && ![paths containsObject:@"/"]
                   ? DiscardOperation(info)
                   : NSDragOperationNone;
      }
      for (NSString *path in paths) {
        if ([[GWTrash defaultTrash] containsPath:path]) {
          return NSDragOperationNone;
        }
      }
      return DiscardOperation(info);
    }
    case GWDockTileFolder:
      /* A tile takes only what the user can put there themselves (S-DOCK-041). */
      return GWPathIsWritable(tile.path)
                 ? GWFolderDropOperation(paths, tile.path, GWModifiersOfDrag(info), NO,
                                         GWMountsOfDragSession([info draggingSequenceNumber]))
                 : NSDragOperationNone;
    case GWDockTileApplication:
      return [self tile:tile takes:paths modifiers:GWModifiersOfDrag(info)] ? NSDragOperationCopy
                                                                            : NSDragOperationNone;
    default:
      return NSDragOperationNone;
  }
}

- (BOOL)performDrop:(id<NSDraggingInfo>)info
{
  NSArray *paths = [self draggedPaths:info];
  GWDockTile *tile = [self tileForDrop:info];
  NSDragOperation operation = [self dropOperation:info];
  [_sprungWindow performClose:nil];
  _sprungWindow = nil;
  if (operation == NSDragOperationNone) {
    return NO;
  }
  if (tile == nil) {
    NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
    [self keepPaths:paths atAlong:[self alongOfPoint:point]];
    return YES;
  }
  if (KeptAfter(tile) != NULL && [self allPaths:paths pass:KeptAfter(tile)]) {
    /* Just after the tile: its middle, and a little more. */
    [self keepPaths:paths
            atAlong:[self restAlongOfTileAtIndex:[_tiles indexOfObjectIdenticalTo:tile]] + 1];
    return YES;
  }
  switch (tile.kind) {
    case GWDockTileTrash:
      if (GWPathIsMountPoint([paths firstObject],
                             GWMountsOfDragSession([info draggingSequenceNumber]))) {
        [_dockOwner dockEjectPaths:paths];
        return YES;
      }
      return [self trashPaths:paths];
    case GWDockTileFolder:
      /* The operation is the one the drag was answered with (S-DOCK-041). */
      return [[GWOperations sharedOperations] transferPaths:paths
                                                   toFolder:tile.path
                                                  operation:operation
                                                      error:NULL];
    case GWDockTileApplication:
      [GWOpenWith openPaths:paths withApplication:tile.path ?: tile.name];
      return YES;
    default:
      return NO;
  }
}

/* Recycled by the same operation as Move to Trash (S-DOCK-040). */
- (BOOL)trashPaths:(NSArray *)paths
{
  [[GWOperations sharedOperations] trashPaths:paths];
  return YES;
}

/* Applications and folders dropped between tiles are kept there; one
 * already in the Dock moves instead of being added twice (S-DOCK-038,
 * S-DOCK-039). */
- (void)keepPaths:(NSArray *)paths atAlong:(CGFloat)along
{
  for (NSString *path in paths) {
    BOOL application = IsLaunchable(path);
    NSString *name = [[GWLauncher desktopEntryOfFile:path] name]
                         ?: [[path lastPathComponent] stringByDeletingPathExtension];
    GWDockTile *tile = nil;
    if (application) {
      tile = [self applicationTileFor:name path:path];
    }
    else {
      for (GWDockTile *each in _tiles) {
        if (each.kind == GWDockTileFolder && [each.path isEqualToString:path]) {
          tile = each;
        }
      }
    }
    if (tile == nil) {
      tile = [[GWDockTile alloc] initWithKind:application ? GWDockTileApplication : GWDockTileFolder
                                         name:application ? name : [path lastPathComponent]
                                         path:path];
      [self loadImageOf:tile];
      NSUInteger index = application ? [self applicationSectionEnd] : [self folderSectionEnd];
      [_tiles insertObject:tile atIndex:index];
      [self growIn:tile];
      [self layOut];
    }
    tile.pinned = YES;
    [self moveTile:tile toAlong:along];
  }
  [self saveConfiguration];
}

#pragma mark - Live miniatures

- (void)liveMiniaturesDidChange:(GWLiveMiniatures *)miniatures
{
  [self updateMiniatureTiles];
}

/* One tile per window the rule shows, in its order, between the kept
 * folders and the Trash (S-DOCK-060, S-DOCK-064).  No new tile while the
 * setting is off or the Dock is hidden: the window then minimizes into
 * its application's icon. */
- (void)updateMiniatureTiles
{
  NSUInteger limit = (_liveMiniatures && _shown && !_hidden) ? _miniatureLimit : 0;
  NSArray *listed = _miniatures.listedWindows;
  /* An adopted window minimized anew is listed, and live from then on
   * (S-DOCK-071); the adopted ones stand first, as the older. */
  for (NSNumber *window in [_adoptedMiniatures copy]) {
    if ([listed containsObject:window]) {
      [_adoptedMiniatures removeObject:window];
    }
  }
  NSUInteger adopted = [_adoptedMiniatures count];
  NSArray *live = [self
      miniaturesWithoutHidden:[_miniatures
                                  windowsToShowWithLimit:limit > adopted ? limit - adopted : 0]
                       listed:listed];
  NSArray *show =
      _adoptedMiniatures != nil ? [_adoptedMiniatures arrayByAddingObjectsFromArray:live] : live;
  NSMutableArray *old = [NSMutableArray array];
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileMiniature) {
      [old addObject:@(tile.windowID)];
    }
  }
  if ([old isEqualToArray:show]) {
    return;
  }
  NSMutableDictionary *kept = [NSMutableDictionary dictionary];
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind == GWDockTileMiniature) {
      if (![show containsObject:@(tile.windowID)]) {
        [(GWDockBadge *)tile.badge hide];
      }
      [kept setObject:tile forKey:@(tile.windowID)];
      [_tiles removeObjectIdenticalTo:tile];
    }
  }
  NSUInteger index = [_tiles count] - 1;
  for (NSNumber *window in show) {
    GWDockTile *tile = [kept objectForKey:window];
    if (tile == nil) {
      NSString *title = [_miniatures titleOfWindow:[window unsignedLongValue]];
      tile = [[GWDockTile alloc] initWithKind:GWDockTileMiniature
                                         name:[title length] > 0 ? title : @"Window"
                                         path:nil];
      tile.windowID = [window unsignedLongValue];
      tile.badge = [[GWDockBadge alloc] init];
      tile.pid =
          [[[[GWWindowServer sharedServer] longsOfProperty:@"_NET_WM_PID"
                                                    window:tile.windowID] firstObject] intValue];
      [self growIn:tile];
    }
    [_tiles insertObject:tile atIndex:index++];
  }
  [self tilesChanged];
}

/* Each shown window learns its tile's rectangle, following the
 * magnification; the watcher writes only what changed (S-DOCK-061). */
- (void)placeMiniatures
{
  if (_miniatures == nil || !_shown || _hidden) {
    return;
  }
  GWWindowID dock = [[GWWindowServer sharedServer] windowIDForWindow:[self window]];
  if (dock == 0) {
    return;
  }
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    GWDockTile *tile = [_tiles objectAtIndex:i];
    if (tile.kind != GWDockTileMiniature) {
      continue;
    }
    NSRect icon = [self iconRectInCell:[[_frames objectAtIndex:i] rectValue]];
    NSRect root = [_monitors rootRectForScreenRect:[self screenRectForViewRect:icon]];
    [_miniatures placeWindow:tile.windowID atRect:root aboveWindow:dock];
    [self placeBadgeOfMiniature:tile onIcon:icon];
  }
}

/* The icon of the window's application on the miniature's lower right
 * corner (S-DOCK-069); Workspace's own for a window of no other tile.
 * icon is in the view. */
- (void)placeBadgeOfMiniature:(GWDockTile *)tile onIcon:(NSRect)icon
{
  GWDockTile *owner = nil;
  for (GWDockTile *each in _tiles) {
    if ([each.windowIDs containsObject:@(tile.windowID)]) {
      owner = each;
    }
  }
  if (owner == nil && tile.pid > 0 && tile.pid != (int)getpid()) {
    owner = [self tileForProcess:tile.pid];
  }
  CGFloat side = round(NSWidth(icon) * 0.45);
  NSRect badge = NSMakeRect(NSMaxX(icon) - side + 3, NSMinY(icon) - 3, side, side);
  [tile.badge showImage:owner != nil ? owner.image : [(GWDockTile *)[_tiles firstObject] image]
                 inRect:[self screenRectForViewRect:badge]];
}

- (void)restoreMiniature:(NSMenuItem *)sender
{
  [self restoreWindowOfMiniature:[sender representedObject]];
}

/* The window manager restores a minimized window made active, out of its
 * tile.  A live miniature's tile goes as the window leaves the list; an
 * adopted one goes now (S-DOCK-071). */
- (void)restoreWindowOfMiniature:(GWDockTile *)tile
{
  [[GWWindowServer sharedServer] activateWindow:tile.windowID];
  if ([_adoptedMiniatures containsObject:@(tile.windowID)]) {
    [_adoptedMiniatures removeObject:@(tile.windowID)];
    [self updateMiniatureTiles];
  }
}

- (void)closeMiniature:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  [[GWWindowServer sharedServer] closeWindow:tile.windowID];
}

#pragma mark - Test protocol

/* (T-036) S-OPS-409 */
- (NSRect)trashScreenFrame
{
  NSWindow *window = [self window];
  if (_hidden || ![window isVisible]) {
    return NSZeroRect;
  }
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    if ([(GWDockTile *)[_tiles objectAtIndex:i] kind] == GWDockTileTrash) {
      NSRect frame = [self screenRectForViewRect:[[_frames objectAtIndex:i] rectValue]];
      return NSContainsRect([[window screen] frame], frame) ? frame : NSZeroRect;
    }
  }
  return NSZeroRect;
}

- (NSArray *)protocolTiles
{
  NSMutableArray *result = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    GWDockTile *tile = [_tiles objectAtIndex:i];
    NSRect frame = [self screenRectForViewRect:[[_frames objectAtIndex:i] rectValue]];
    [result addObject:@{
      @"name" : tile.name ?: @"",
      @"path" : tile.path ?: @"",
      @"running" : @(tile.running),
      @"frame" : NSStringFromRect(frame),
      @"badge" : tile.indicators.badgeText ?: @"",
      @"progress" : @(tile.indicators.progressVisible ? tile.indicators.progress : -2),
      @"urgent" : @(tile.indicators.urgent)
    }];
  }
  return result;
}

@end
