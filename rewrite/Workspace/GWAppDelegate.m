/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppDelegate.h"
#import "GWAlert.h"
#import "GWAppIcon.h"
#import "GWClassicOpen.h"
#import "GWCommandTable.h"
#import "GWDesktopArea.h"
#import "GWDesktopWindowController.h"
#import "GWDockWindowController.h"
#import "GWDragEscape.h"
#import "GWExtensionsManager.h"
#import "GWFontWatcher.h"
#import "GWGlobalShortcuts.h"
#import "GWKeyFocus.h"
#import "GWKeyHandover.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import "GWLookInsidePanel.h"
#import "GWMainMenuCommands.h"
#import "GWModalEditMenu.h"
#import "GWNetworkCommands.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWPlaceCounterpart.h"
#import "GWPreferencesWindow.h"
#import "GWRecentFolders.h"
#import "GWRequestServices.h"
#import "GWRewindWindow.h"
#import "GWRunPanel.h" /* (T-039) */
#import "GWShellServices.h"
#import "GWSidebar.h"
#import "GWSidebarSearches.h"
#import "GWStallWatch.h"
#import "GWTerminationSignal.h"
#import "GWTestProtocolServer.h"
#import "GWTrashFlight.h"
#import "GWViewerEffects.h"
#import "GWViewerWindowRules.h"
#import <GWCore/GWStallGuard.h>
#import <GWPlatform/GWIdleHeapTrim.h>
#import <GWPlatform/GWVolumes.h>
#import <GWPlatform/GWWindowServer.h>

#include <unistd.h>

/* The kind a folder without a stored flag opens in (S-VIEW-302). */
static NSString *const DefaultSpatialKey = @"GWDefaultViewerSpatial";

@interface GWAppDelegate () <GWDesktopOwner, GWDockOwner, GWClassicArchiveExpander>
@end

/* How long after the start its leftovers wait, so they fall into no part
 * of the start that somebody waits for. */
static const NSTimeInterval FirstWindowWarmDelay = 0.5;

@implementation GWAppDelegate {
  BOOL _warmPending;
  /* The desktop had the focus last, not a viewer. */
  BOOL _desktopActive;
  NSMutableArray *_viewers;
  /* Viewers by the order they were last key, front first (S-VIEW-307). */
  NSMutableArray *_focusOrder;
  __weak GWViewerWindowController *_active;
  GWTestProtocolServer *_server;
  GWFontWatcher *_fontWatcher;
  GWGlobalShortcuts *_shortcuts;
  GWKeyFocus *_keyFocus;
  GWTerminationSignal *_termination;
  GWStallWatch *_stallWatch;
  /* The windows that answer a click in context help mode while it lasts. */
  NSMutableArray *_helpWindows;
}

@synthesize desktop = _desktop;
@synthesize dock = _dock;

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _viewers = [NSMutableArray array];
    _focusOrder = [NSMutableArray array];
    _helpWindows = [NSMutableArray array];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(contextHelpModeDidActivate:)
                   name:NSContextHelpModeDidActivateNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(contextHelpModeDidDeactivate:)
                   name:NSContextHelpModeDidDeactivateNotification
                 object:nil];
  }
  return self;
}

- (NSArray *)viewers
{
  return [_viewers copy];
}

- (GWViewerWindowController *)activeViewer
{
  NSWindow *key = [NSApp keyWindow];
  for (GWViewerWindowController *viewer in _viewers) {
    if ([viewer window] == key) {
      return viewer;
    }
  }
  return _active;
}

#pragma mark - Launch

- (void)applicationWillFinishLaunching:(NSNotification *)note
{
  /* First of all: everything below may look at a folder on a share that
   * has stopped answering, which must not freeze the application. */
  [GWStallGuard setVolumeResolver:^NSString *(NSString *path) {
    return GWStallingMountPointOfPath(path);
  }];
  /* Trash requests of other processes (S-OPS-603).  Served before anything
   * asks NSWorkspace: until this process serves the workspace name,
   * NSWorkspace looks for another workspace application, starts one and
   * waits for it. */
  [GWOperations sharedOperations].host = self;
  [[GWOperations sharedOperations] startRequestService];
  /* Before the desktop, so its first icons already wear their badges
   * (S-EXT-001). */
  [[GWExtensionsManager sharedManager] loadExtensions];
  /* A window asks for the application's icon when it is made.  With the
   * icon kept from an earlier start in place, the toolkit does not decode
   * the bundle's large picture for the desktop window (S-SHELL-361). */
  NSImage *keptIcon = GWKeptWorkspaceIcon(GWWorkspaceIconPixels);
  if (keptIcon != nil) {
    [NSApp setApplicationIconImage:keptIcon];
  }
  /* The desktop before the menu is built (S-DESK-008). */
  if (![self startDesktop]) {
    return;
  }
  [self finishStartAfterFirstFrame];
  [NSApp setMainMenu:[GWCommandTable buildMainMenu]];
  [self attachToolkitMenus];
  [[GWRecentFolders sharedRecentFolders]
      attachToMenu:[[GWCommandTable menuItemAtPath:@"Go > Recent Folders"] submenu]];
  __weak GWAppDelegate *weakSelf = self;
  /* After Recent Folders, whose update it passes on (S-VIEW-352). */
  [GWRewindWindow attachToGoMenu:[[GWCommandTable menuItemAtPath:@"Go"] submenu]
                     frontFolder:^NSString * {
                       return [weakSelf frontFolderPath];
                     }];
  [[GWOpenWith sharedOpenWith]
      attachToMenu:[[GWCommandTable menuItemAtPath:@"File > Open With"] submenu]
         selection:^NSArray * {
           id target = [weakSelf commandTarget];
           return [target respondsToSelector:@selector(selectedPaths)] ? [target selectedPaths]
                                                                       : @[];
         }];
  [[GWOpenWith sharedOpenWith] startListening];
  [GWItem setLauncherDecorator:^(GWItem *item) {
    [GWLauncher decorateLauncher:item];
  }];
  [[GWSettings sharedSettings] observeExternalChanges];
}

- (void)warmFirstWindow
{
  GWWarmPlaceImages();
  GWWarmToolbarImages();
  _warmPending = NO;
}

- (BOOL)warmPending
{
  return _warmPending;
}

/* What the first picture on the screen does not need comes after it
 * (S-SHELL-360); still before the first event is handled. */
- (void)finishStartAfterFirstFrame
{
  /* The drawing is still in the connection's buffer, and what follows
   * waits for other programs: sent now, the desktop is seen meanwhile. */
  [[GWWindowServer sharedServer] synchronize];
  /* Before a window can take part in a drag (S-CORE-117): the desktop is
   * shown, but no event has reached it yet.  The pasteboard server is asked
   * here, which takes a while when it has to be started first. */
  GWHoldDragPasteboard();
  /* (T-039) Before the Dock and the menu take it; 128 pixels stay sharp
   * at the largest magnified size (S-DOCK-048).  Already in place when it
   * was kept from an earlier start. */
  if (GWKeptWorkspaceIcon(GWWorkspaceIconPixels) == nil) {
    [NSApp setApplicationIconImage:GWWorkspaceIcon(GWWorkspaceIconPixels)];
    /* The picture the icon was made of is several times its size, and so
     * is the copy the window server keeps of it; nothing draws it again. */
    NSImage *full = [NSImage imageNamed:@"Workspace"];
    [full setName:nil];
  }
}

/* The standard folders of the home folder that the sidebar lists, made
 * when missing (S-VIEW-345); one that cannot be made is not listed. */
static void CreateStandardFolders(void)
{
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *name in @[
         @"Applications", @"Documents", @"Downloads", @"Music", @"Pictures", @"Public",
         @"Templates", @"Videos"
       ]) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:name];
    if (![files fileExistsAtPath:path]) {
      [files createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:NULL];
    }
  }
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
  /* The toolkit has registered the name this process serves by now, which
   * a second copy gets with a suffix; before the Dock lists the running
   * applications through NSWorkspace. */
  GWBecomeWorkspaceApplication();
  [self startDock];
  CreateStandardFolders();
  /* Before any sidebar is built (S-SRCH-506). */
  GWSidebarConvertLiveSearchFolders();
  /* The file manager bus service and the volume watch (T-027). */
  [GWShellServices startForOwner:self];
  /* Fills the Network folder (S-NET-002). */
  [self startNetworkBrowsing];
  /* A font put into a font folder shows up without a log out (S-SHELL-280). */
  _fontWatcher = [[GWFontWatcher alloc] init];
  [_fontWatcher start];
  /* Key combinations that run the user's commands (S-SHELL-221). */
  _shortcuts = [GWGlobalShortcuts startShared];
  /* A window the window manager focuses becomes key, also when the
   * toolkit missed or dropped the request (S-SHELL-340). */
  _keyFocus = [GWKeyFocus startShared];
  /* SIGTERM and SIGINT quit like the Quit command, so the window state is
   * saved; taken after the toolkit has set up its own handlers
   * (S-SHELL-330). */
  _termination = [[GWTerminationSignal alloc] init];
  [_termination startWithAction:^(int signalNumber) {
    /* Said in the log, so an end that a signal asked for is told from a
     * crash, which leaves no word of its own. */
    NSLog(@"Quitting on signal %d", signalNumber);
    [NSApp terminate:nil];
  }];
  /* A main thread that stops turning for a second is written to the log
   * with its stack, when asked for (S-SHELL-350). */
  if ([[NSUserDefaults standardUserDefaults] boolForKey:GWStallWatchDefaultsKey]) {
    _stallWatch = [[GWStallWatch alloc] initWithThreshold:1.0 report:[GWStallWatch logReport]];
    [_stallWatch start];
  }
  [[GWOperations sharedOperations] watchStartupDisk];
  /* What the first folder window would make on its way to the screen is
   * made once the start has come to rest (S-VIEW-437). */
  _warmPending = YES;
  [self performSelector:@selector(warmFirstWindow) withObject:nil afterDelay:FirstWindowWarmDelay];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(volumesChanged:)
                                               name:GWSidebarVolumesDidChangeNotification
                                             object:nil];

  if ([[[NSProcessInfo processInfo] arguments] containsObject:@"-d"]) {
    _server = [[GWTestProtocolServer alloc] initWithDelegate:self];
    if (![_server start]) {
      NSLog(@"WorkspaceNext: the test protocol name is taken");
    }
  }
  /* What the start allocated and freed goes back to the system once the
   * start is over (S-PLAT-650). */
  [[GWIdleHeapTrim sharedTrimmer] requestTrim];
}

/* Workspace runs for the whole session and has no Quit (S-DESK-047), so
 * closing the last viewer must not end it, whatever the theme or menu
 * style would do by default. */
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
  return NO;
}

- (void)applicationWillTerminate:(NSNotification *)note
{
  [_fontWatcher stop];
  [_shortcuts stop];
  [GWShellServices stop];
  /* A second signal while the application ends takes the default way out. */
  [_termination stop];
  [_stallWatch stop];
}

#pragma mark - Desktop and Dock

/* The desktop is the first thing on the screen (S-DESK-008); NO when its
 * folders cannot be made and the application ends. */
- (BOOL)startDesktop
{
  NSString *failed = GWDesktopEnsureFolders(NSHomeDirectory(), @[ @"Desktop", @".Trash" ]);
  if (failed != nil) {
    /* Without these folders there is nothing to show (S-DESK-014). */
    GWRunAlert(
        @"Workspace",
        [NSString
            stringWithFormat:GWLocalized(@"The folder %@ cannot be created.", @"alert"), failed],
        @[ GWLocalized(@"Quit", @"button") ], 0);
    [NSApp terminate:nil];
    return NO;
  }
  if (![[NSUserDefaults standardUserDefaults] boolForKey:@"no_desktop"]) {
    _desktop = [[GWDesktopWindowController alloc] init];
    _desktop.desktopOwner = self;
    [_desktop showDesktop];
  }
  return YES;
}

/* The Dock runs also without a desktop (S-DESK-007). */
- (void)startDock
{
  _dock = [[GWDockWindowController alloc] init];
  _dock.dockOwner = self;
  [_dock showDock];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(applicationActivated:)
                                               name:NSApplicationDidBecomeActiveNotification
                                             object:NSApp];
}

- (void)applicationActivated:(NSNotification *)note
{
  [_dock applicationDidActivate];
}

- (void)desktopOpenFolder:(NSString *)path
{
  [self openFolderAtPath:path newBrowser:NO];
}

- (void)desktopDidBecomeActive
{
  _desktopActive = YES;
}

- (void)desktopFindInFolder:(NSString *)path
{
  [[self openFolderAtPath:path newBrowser:NO] find:nil];
}

- (void)dockOpenFolder:(NSString *)path
{
  [self openFolderAtPath:path newBrowser:NO];
}

- (void)dockEjectPaths:(NSArray *)paths
{
  [_desktop ejectPaths:paths];
}

- (void)dockRevealPath:(NSString *)path
{
  GWViewerWindowController *viewer =
      [self openFolderAtPath:[path stringByDeletingLastPathComponent] newBrowser:NO];
  [viewer showFolder:viewer.path selecting:@[ [path lastPathComponent] ]];
}

- (id)commandTarget
{
  if (_desktop != nil && (_desktopActive || [[_desktop window] isKeyWindow])) {
    return _desktop;
  }
  /* With no folder window the commands are the desktop's, as in the old
   * application. */
  return [self activeViewer] ?: _desktop;
}

#pragma mark - Opening

- (BOOL)defaultSpatial
{
  return [[NSUserDefaults standardUserDefaults] boolForKey:DefaultSpatialKey];
}

- (GWViewerWindowController *)viewerShowing:(NSString *)path spatial:(BOOL)spatial
{
  for (GWViewerWindowController *viewer in _viewers) {
    if (viewer.spatial == spatial && [viewer.path isEqualToString:path]) {
      return viewer;
    }
  }
  return nil;
}

- (NSWindow *)keyViewerWindow
{
  GWViewerWindowController *viewer = [self activeViewer];
  return [[viewer window] isVisible] ? [viewer window] : nil;
}

- (GWViewerWindowController *)addViewerFor:(NSString *)path
                                   spatial:(BOOL)spatial
                                     state:(GWFolderViewState *)state
                                     frame:(NSValue *)frame
                                  viewType:(NSString *)viewType
{
  GWViewerWindowController *viewer =
      [[GWViewerWindowController alloc] initWithPath:path
                                             spatial:spatial
                                               state:state
                                               frame:frame
                                            viewType:viewType
                                         cascadeFrom:[self keyViewerWindow]];
  viewer.viewerOwner = self;
  [_viewers addObject:viewer];
  [viewer showWindow:nil];
  _active = viewer;
  _desktopActive = NO;
  [self noteFocus:viewer];
  return viewer;
}

/* What opening a classic archive does: as Extract (GWClassicOpen.h). */
- (void)expandClassicArchiveAtPath:(NSString *)path
{
  [GWOperations extractPaths:@[ path ]];
}

- (GWViewerWindowController *)openFolderAtPath:(NSString *)path newBrowser:(BOOL)newBrowser
{
  NSString *standard = [path stringByStandardizingPath];
  if (newBrowser) {
    /* Another browsing window of a folder that one already shows gets
     * settings of its own (S-VIEW-333). */
    NSMutableArray *used = [NSMutableArray array];
    for (GWViewerWindowController *viewer in _viewers) {
      if (!viewer.spatial && [viewer.path isEqualToString:standard]) {
        [used addObject:@(viewer.uniqueNumber)];
      }
    }
    GWFolderViewState *own =
        [[GWFolderViewState alloc] initWithFolder:standard
                                          spatial:NO
                                     uniqueNumber:[GWFolderViewState uniqueNumberAvoiding:used]
                                         defaults:nil];
    return [self addViewerFor:standard spatial:NO state:own frame:nil viewType:nil];
  }
  /* The stored flag picks the kind; a window is reused only when it is of
   * that kind (S-VIEW-302, S-VIEW-303). */
  GWFolderViewState *state = [[GWFolderViewState alloc] initWithFolder:standard
                                                               spatial:NO
                                                              defaults:nil];
  BOOL spatial = GWViewerOpensSpatial(state.storedShowToolbar, [self defaultSpatial]);
  /* The records are the same for both kinds; the window takes this read
   * instead of making its own (S-VIEW-324). */
  [state adoptSpatial:spatial];
  GWViewerWindowController *existing = [self viewerShowing:standard spatial:spatial];
  if (existing != nil) {
    [GWViewerEffects activateWindow:[existing window]];
    _active = existing;
    return existing;
  }
  return [self addViewerFor:standard spatial:spatial state:state frame:nil viewType:nil];
}

- (void)viewer:(GWViewerWindowController *)viewer openFolder:(NSString *)path
{
  [self openFolderAtPath:path newBrowser:NO];
}

- (void)viewer:(GWViewerWindowController *)viewer ejectPaths:(NSArray *)paths
{
  [_desktop ejectPaths:paths];
}

/* A window that replaces another of the same folder keeps what was selected
 * (S-VIEW-304). */
static void CarrySelection(GWViewerWindowController *from, GWViewerWindowController *to)
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *path in [from selectedPaths]) {
    [names addObject:[path lastPathComponent]];
  }
  [to selectItemsNamed:names];
}

/* The window a replacement stands in for leaves the screen just before the
 * replacement shows, and closes after it.  Unmapped while it still held the
 * focus once the replacement had asked for it, it let the window manager
 * give the focus to the window under the pointer, the Desktop as often as
 * not, and the replacement was left main but not key, its menu items
 * dimmed; unmapped first, the focus moves on before the replacement maps and
 * takes it. */
static void GWTakeOffForReplacement(GWViewerWindowController *viewer)
{
  [[viewer window] orderOut:nil];
}

- (void)viewer:(GWViewerWindowController *)viewer switchToSpatial:(BOOL)spatial
{
  /* The replacement takes the frame before it shows, and the old window
   * closes last (S-VIEW-304).  The default kind stays: only Set Spatial or
   * Browsing as Default changes it (S-VIEW-302). */
  [viewer saveState];
  GWTakeOffForReplacement(viewer);
  GWViewerWindowController *replacement =
      [self addViewerFor:viewer.path
                 spatial:spatial
                   state:nil
                   frame:[NSValue valueWithRect:[[viewer window] frame]]
                viewType:viewer.viewType];
  [replacement noteUserFrameChange];
  [replacement noteKindChosen];
  CarrySelection(viewer, replacement);
  [[viewer window] close];
}

- (void)viewer:(GWViewerWindowController *)viewer setToolbarShown:(BOOL)shown
{
  /* Like View Behavior this leaves the default kind alone.  The new window
   * opens where the folder's record puts it, read before this window writes
   * its own place, and this one closes last (S-VIEW-304). */
  GWFolderViewState *state = [[GWFolderViewState alloc] initWithFolder:viewer.path
                                                               spatial:!shown
                                                              defaults:nil];
  NSValue *place = [viewer placeForReplacementState:state spatial:!shown];
  [viewer saveState];
  GWTakeOffForReplacement(viewer);
  GWViewerWindowController *replacement = [self addViewerFor:viewer.path
                                                     spatial:!shown
                                                       state:state
                                                       frame:place
                                                    viewType:viewer.viewType];
  [replacement noteUserFrameChange];
  [replacement noteKindChosen];
  CarrySelection(viewer, replacement);
  [[viewer window] close];
}

- (void)viewerDidBecomeActive:(GWViewerWindowController *)viewer
{
  /* A window that already closed can still become key on its way out;
   * taken as the active one, the Go menu would show its places in that
   * closed window, where nobody sees them. */
  if ([_viewers indexOfObjectIdenticalTo:viewer] == NSNotFound) {
    return;
  }
  _desktopActive = NO;
  _active = viewer;
  [self noteFocus:viewer];
}

- (void)noteFocus:(GWViewerWindowController *)viewer
{
  [_focusOrder removeObjectIdenticalTo:viewer];
  [_focusOrder insertObject:viewer atIndex:0];
}

/* A volume that went takes the windows that show it or anything on it
 * (S-VIEW-322). */
- (void)volumesChanged:(NSNotification *)note
{
  NSArray *gone = [[note userInfo] objectForKey:GWSidebarVolumesGoneKey];
  for (GWViewerWindowController *viewer in [_viewers copy]) {
    if (GWViewerPathIsOnGoneMount(viewer.path, gone)) {
      [[viewer window] close];
    }
  }
}

- (void)viewerWillClose:(GWViewerWindowController *)viewer
{
  if (_active == viewer) {
    _active = nil;
  }
  BOOL wasKey = [[viewer window] isKeyWindow];
  [_focusOrder removeObjectIdenticalTo:viewer];
  /* Kept alive until the close has finished running. */
  GWViewerWindowController *keep = viewer;
  [_viewers removeObjectIdenticalTo:viewer];
  [keep performSelector:@selector(class) withObject:nil afterDelay:0];
  if (_active == nil) {
    _active = [_focusOrder firstObject];
  }
  if (wasKey) {
    [self handKeyboardToNextViewer];
  }
}

/* The window that was key last takes the keyboard from the closing one; the
 * handover keeps the window manager's late offers from stealing it back
 * (S-VIEW-337). */
- (void)handKeyboardToNextViewer
{
  for (GWViewerWindowController *next in _focusOrder) {
    NSWindow *window = [next window];
    if ([window isVisible] && ![window isMiniaturized]) {
      [[GWKeyHandover sharedHandover] beginForTaker:window at:[GWKeyHandover now]];
      [window makeKeyAndOrderFront:nil];
      return;
    }
  }
}

#pragma mark - Application commands

- (void)newViewerWindow:(id)sender
{
  [self openFolderAtPath:@"/" newBrowser:YES];
}

- (void)cycleWindows:(id)sender
{
  /* Raises the backmost viewer (S-VIEW-307). */
  GWViewerWindowController *back = nil;
  for (GWViewerWindowController *viewer in _focusOrder) {
    if ([[viewer window] isVisible]) {
      back = viewer;
    }
  }
  if (back != nil) {
    [[back window] makeKeyAndOrderFront:sender];
    [self viewerDidBecomeActive:back];
  }
}

/* For every window and the desktop at once: the setting is the user's,
 * not a window's (S-CORE-011). */
- (void)toggleHiddenFiles:(id)sender
{
  [[GWSettings sharedSettings] toggleHideDotFiles];
}

- (void)setBrowsingAsDefault:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:NO forKey:DefaultSpatialKey];
}

/* Go menu places: a browsing window goes there itself, otherwise the
 * place opens as a double click would. */
- (void)goToPlace:(NSString *)path
{
  GWViewerWindowController *viewer = [self activeViewer];
  if (viewer != nil && !viewer.spatial) {
    [viewer showFolder:path selecting:nil];
    return;
  }
  [self openFolderAtPath:path newBrowser:NO];
}

/* The places of the Go menu that have a counterpart: with Option held it
 * is the same place of the other domain (S-VIEW-363).  The menu sends no
 * modifier flags, so the keyboard is asked as well as the event
 * (S-PLAT-403).  Recent folders are not such places and go as they are. */
- (void)goToPlaceOrCounterpart:(NSString *)path
{
  BOOL option = ([[NSApp currentEvent] modifierFlags] & NSAlternateKeyMask) != 0 ||
                [[GWWindowServer sharedServer] optionKeyIsDown];
  [self goToPlace:GWPlaceForOption(path, option)];
}

- (void)goToComputer:(id)sender
{
  [self goToPlaceOrCounterpart:@"/"];
}

- (void)goToHome:(id)sender
{
  [self goToPlaceOrCounterpart:NSHomeDirectory()];
}

- (void)goToApplications:(id)sender
{
  /* The SYSTEM folder; Option turns it into the USER one. */
  NSString *applications = GWSystemApplicationsPath();
  if (applications != nil) {
    [self goToPlaceOrCounterpart:applications];
  }
}

- (void)goToDesktop:(id)sender
{
  NSString *desktop = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
  [[NSFileManager defaultManager] createDirectoryAtPath:desktop
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [self goToPlace:desktop];
}

- (void)goToNetwork:(id)sender
{
  /* Services found on the network appear in this folder; with no
   * discovery running it is simply empty, and never blocks (S-VIEW-312). */
  NSString *network = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"WorkspaceNext-%u/Network",
                                                                (unsigned)getuid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:network
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  GWViewerWindowController *viewer = [self openFolderAtPath:network newBrowser:YES];
  [[viewer window] setTitle:GWLocalized(@"Network", @"window title")];
}

#pragma mark - Operations commands, application wide (S-OPS-501, S-OPS-406)

- (void)undoFileOperation:(id)sender
{
  [[GWOperations sharedOperations] undo];
}

- (void)redoFileOperation:(id)sender
{
  [[GWOperations sharedOperations] redo];
}

- (void)emptyTrash:(id)sender
{
  [[GWOperations sharedOperations] emptyTrash];
}

- (void)operationsDidMakeItems:(NSArray *)names inFolder:(NSString *)folder
{
  NSString *standard = [folder stringByStandardizingPath];
  NSString *desktop = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
  if ([standard isEqual:[desktop stringByStandardizingPath]]) {
    [_desktop selectResultNames:names];
  }
  for (GWViewerWindowController *viewer in _viewers) {
    if ([viewer.path isEqualToString:standard]) {
      [viewer selectResultNames:names];
    }
  }
}

- (void)operationsShowItems:(NSArray *)names inFolder:(NSString *)folder
{
  /* Items on the Desktop stay there; others are shown in their window
   * (S-OPS-603). */
  NSString *desktop = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
  if ([[folder stringByStandardizingPath] isEqual:[desktop stringByStandardizingPath]]) {
    /* They are selected there, so Show Original of an original on the
     * Desktop shows it (S-ALIAS-205). */
    [_desktop selectItemsNamed:names];
    return;
  }
  GWViewerWindowController *viewer = [self openFolderAtPath:folder newBrowser:NO];
  [viewer showFolder:viewer.path selecting:names];
}

/* (T-036) The key window first, then the other windows, then the Desktop
 * (S-OPS-409). */
- (void)operationsDidStartTrashingPaths:(NSArray *)paths
{
  NSMutableArray *windows = [NSMutableArray array];
  for (GWViewerWindowController *viewer in _viewers) {
    if ([[viewer window] isKeyWindow]) {
      [windows insertObject:viewer atIndex:0];
    }
    else {
      [windows addObject:viewer];
    }
  }
  if (_desktop != nil) {
    [windows addObject:_desktop];
  }
  NSMutableArray *sources = [NSMutableArray array];
  for (id window in windows) {
    [sources addObject:GWTrashFlightSourceForWindow(window)];
  }
  [GWTrashFlight flyPaths:paths fromSources:sources toRect:[_dock trashScreenFrame]];
}

#pragma mark - Look Inside and preferences (S-LOOK-001, S-PREF-001)

- (void)lookInside:(id)sender
{
  /* Reached for the desktop, whose items answer like a window's. */
  [[GWLookInsidePanel sharedPreviewPanel] toggleForCollection:[[self commandTarget] collection]
                                                       sender:sender];
}

/* (T-035) Option-Space from a folder window or the Desktop (S-LOOK-002). */
- (void)lookInsideFullScreen:(id)sender
{
  GWItemCollectionController *collection = [sender isKindOfClass:[GWItemCollectionController class]]
                                               ? sender
                                               : [[self commandTarget] collection];
  [[GWLookInsidePanel sharedPreviewPanel] fullScreenForCollection:collection];
}

- (void)showPreferences:(id)sender
{
  NSMutableArray *viewers = [NSMutableArray array];
  for (GWViewerWindowController *viewer in _focusOrder) {
    [viewers addObject:[viewer window]];
  }
  NSWindow *window = [[GWPreferencesWindow sharedWindow] window];
  /* A folder window that just opened may still get the window manager's
   * focus offer; it must not take the keyboard back (S-VIEW-337). */
  [[GWKeyHandover sharedHandover] beginForTaker:window at:[GWKeyHandover now]];
  [GWViewerEffects bringForward:window overFullScreenOf:viewers];
}

/* The toolkit's standard information panel, filled from the bundle's
 * Info-gnustep.plist (the build stamps the release and commit there) and
 * laid out by the theme; asking again brings the same panel forward
 * (Q-B-0112). */
- (void)showAboutPanel:(id)sender
{
  [NSApp orderFrontStandardInfoPanel:nil];
}

- (void)openRecentFolder:(id)sender
{
  NSString *path = [sender representedObject];
  BOOL folder = NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder) {
    [self goToPlace:path];
  }
}

- (void)clearRecentFolders:(id)sender
{
  [[GWRecentFolders sharedRecentFolders] clear];
}

/* The folder of the folder window in front: the key window, else the main
 * window; never the desktop nor any other window (S-VIEW-352). */
- (NSString *)frontFolderPath
{
  for (NSWindow *window in
       @[ [NSApp keyWindow] ?: [NSNull null], [NSApp mainWindow] ?: [NSNull null] ]) {
    for (GWViewerWindowController *viewer in _viewers) {
      if ([viewer window] == window) {
        return viewer.path;
      }
    }
  }
  return nil;
}

- (void)rewind:(id)sender
{
  NSString *folder = [self frontFolderPath];
  if ([GWRewindWindow isAvailableForFolder:folder]) {
    [[GWRewindWindow sharedWindow] showFolder:folder];
  }
}

- (void)showRewindSchedule:(id)sender
{
  [[GWRewindWindow sharedWindow] showSchedule];
}

- (NSArray *)selectedPathsForOpenWith
{
  id target = [self commandTarget];
  return [target respondsToSelector:@selector(selectedPaths)] ? [target selectedPaths] : @[];
}

- (void)openWithApplication:(id)sender
{
  NSArray *paths = [self selectedPathsForOpenWith];
  NSString *application = [sender representedObject];
  id target = [self commandTarget];
  /* Each item grows from its icon as with any other open (S-PLAT-311). */
  GWOpenAnimated([target respondsToSelector:@selector(collection)] ? [target collection] : nil,
                 paths, ^BOOL {
                   return [GWOpenWith openPaths:paths withApplication:application];
                 });
}

- (void)openWithOther:(id)sender
{
  [GWOpenWith chooseApplicationForPaths:[self selectedPathsForOpenWith]];
}

#pragma mark - Tools and Help (T-039)

- (void)runCommand:(id)sender
{
  /* After the menu has let go of its highlight, which a modal dialog
   * started from inside the menu's action would keep lit. */
  [GWRunPanel performSelector:@selector(run) withObject:nil afterDelay:0];
}

/* The pages of the Help menu (S-DESK-048). */
- (void)openHelpLink:(id)sender
{
  NSArray *links = @[
    @"https://github.com/gershwin-desktop/gershwin-desktop/wiki",
    @"https://github.com/orgs/gershwin-desktop/discussions",
    @"https://raw.githubusercontent.com/gershwin-desktop/gershwin-workspace/refs/heads/main/COPYING"
  ];
  NSInteger tag = [sender tag];
  if (tag < 0 || tag >= (NSInteger)[links count] ||
      ![GWLauncher openURL:[NSURL URLWithString:[links objectAtIndex:tag]]]) {
    NSBeep();
  }
}

/* Help > Workspace Help.  The application ships no help book, so it says
 * how to get help on a part of a window (S-DESK-048); after the menu has
 * let go of its highlight, as Run... does. */
- (void)showWorkspaceHelp:(id)sender
{
  [self performSelector:@selector(runWorkspaceHelpAlert) withObject:nil afterDelay:0];
}

- (void)runWorkspaceHelpAlert
{
  GWShowAlert(GWLocalized(@"Workspace Help", @"alert title"),
              GWLocalized(@"You can get help on any part of a window by holding down the Help key "
                          @"(the Super key on most keyboards; the pointer becomes a question mark) "
                          @"and clicking it.",
                          @"help"));
}

/* The toolkit asks the clicked view and then its window for help, so each
 * kind of window answers for everything in it.  The texts are held only
 * while the mode lasts: the toolkit keeps the windows they belong to. */
- (void)contextHelpModeDidActivate:(NSNotification *)note
{
  NSString *folder = GWLocalized(
      @"Shows the items in one folder.  Double-click an item to open it.  "
      @"The toolbar goes back and forward, shows the items as icons, in a list, in columns or "
      @"in Item Flow, and searches.  The sidebar lists the places you use often, and the path "
      @"bar shows where the folder is.  Drag items to another folder, a sidebar place or the "
      @"Trash to move them there.",
      @"help on a folder window");
  NSString *desktop =
      GWLocalized(@"Shows your disks and the items in your Desktop folder.  Double-click an "
                  @"item to open it; drag items here to move them to the Desktop folder.",
                  @"help on the desktop");
  NSString *dock = GWLocalized(
      @"Holds the applications and folders you use often, and the Trash.  Click a "
      @"tile to open it; drag a tile along the Dock to move it, and drag items onto the Trash "
      @"to move them to the Trash.",
      @"help on the Dock");
  NSMutableArray *topics = [NSMutableArray array];
  for (GWViewerWindowController *viewer in _viewers) {
    [topics addObject:@[ [viewer window], GWLocalized(@"Folder Window", @"help topic"), folder ]];
  }
  if (_desktop != nil) {
    [topics addObject:@[ [_desktop window], GWLocalized(@"Desktop", @"help topic"), desktop ]];
  }
  if (_dock != nil) {
    [topics addObject:@[ [_dock window], @"Dock", dock ]];
  }
  NSHelpManager *help = [NSHelpManager sharedHelpManager];
  NSDictionary *heading = @{ NSFontAttributeName : [NSFont boldSystemFontOfSize:16] };
  NSDictionary *body = @{ NSFontAttributeName : [NSFont systemFontOfSize:12] };
  for (NSArray *topic in topics) {
    NSString *words = [@"\n\n" stringByAppendingString:[topic lastObject]];
    NSMutableAttributedString *text =
        [[NSMutableAttributedString alloc] initWithString:[topic objectAtIndex:1]
                                               attributes:heading];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:words attributes:body]];
    [help setContextHelp:text forObject:[topic firstObject]];
    [_helpWindows addObject:[topic firstObject]];
  }
}

- (void)contextHelpModeDidDeactivate:(NSNotification *)note
{
  NSHelpManager *help = [NSHelpManager sharedHelpManager];
  for (NSWindow *window in _helpWindows) {
    [help removeContextHelpForObject:window];
  }
  [_helpWindows removeAllObjects];
}

#pragma mark - Window commands, forwarded to the active viewer

- (BOOL)isApplicationCommand:(SEL)action
{
  return sel_isEqual(action, @selector(newViewerWindow:)) ||
         sel_isEqual(action, @selector(cycleWindows:)) ||
         sel_isEqual(action, @selector(setBrowsingAsDefault:)) ||
         sel_isEqual(action, @selector(goToComputer:)) ||
         sel_isEqual(action, @selector(goToHome:)) ||
         sel_isEqual(action, @selector(goToDesktop:)) ||
         sel_isEqual(action, @selector(goToApplications:)) ||
         sel_isEqual(action, @selector(goToNetwork:)) ||
         sel_isEqual(action, @selector(goToFolder:)) ||
         sel_isEqual(action, @selector(connectToServer:)) ||
         sel_isEqual(action, @selector(writeImageToDisk:)) ||
         sel_isEqual(action, @selector(undoFileOperation:)) ||
         sel_isEqual(action, @selector(redoFileOperation:)) ||
         sel_isEqual(action, @selector(emptyTrash:)) ||
         sel_isEqual(action, @selector(showPreferences:)) ||
         sel_isEqual(action, @selector(showAboutPanel:)) ||
         sel_isEqual(action, @selector(openRecentFolder:)) ||
         sel_isEqual(action, @selector(clearRecentFolders:)) ||
         sel_isEqual(action, @selector(rewind:)) ||
         sel_isEqual(action, @selector(showRewindSchedule:));
}

- (BOOL)respondsToSelector:(SEL)selector
{
  if ([super respondsToSelector:selector]) {
    return YES;
  }
  for (GWCommand *command in [GWCommandTable commands]) {
    if (sel_isEqual(command.action, selector)) {
      return [[self commandTarget] respondsToSelector:selector];
    }
  }
  return NO;
}

- (id)forwardingTargetForSelector:(SEL)selector
{
  return [self commandTarget];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  SEL action = [item action];
  /* Application commands must not act behind a modal dialog: only the
   * text commands stay, and only where the dialog can do them now
   * (S-VIEW-364). */
  NSWindow *modal = [NSApp modalWindow];
  if (modal != nil) {
    return GWModalMenuAllows(action, [modal firstResponder]);
  }
  BOOL answer = NO;
  if ([self validateMainMenuItem:item answer:&answer]) {
    return answer;
  }
  if (sel_isEqual(action, @selector(toggleHiddenFiles:))) {
    [item setTitle:[GWSettings sharedSettings].hideDotFiles
                       ? GWLocalized(@"Show Hidden Files", @"menu item")
                       : GWLocalized(@"Hide Hidden Files", @"menu item")];
    return YES;
  }
  /* (T-039) Tools and Help need nothing in front. */
  if (sel_isEqual(action, @selector(runCommand:)) ||
      sel_isEqual(action, @selector(showWorkspaceHelp:)) ||
      sel_isEqual(action, @selector(openHelpLink:))) {
    return YES;
  }
  if (sel_isEqual(action, @selector(cycleWindows:))) {
    NSUInteger visible = 0;
    for (GWViewerWindowController *viewer in _viewers) {
      visible += [[viewer window] isVisible] ? 1 : 0;
    }
    return visible > 1;
  }
  GWOperations *operations = [GWOperations sharedOperations];
  if (sel_isEqual(action, @selector(undoFileOperation:))) {
    [item setTitle:[operations undoTitle]];
    return [operations canUndo];
  }
  if (sel_isEqual(action, @selector(redoFileOperation:))) {
    [item setTitle:[operations redoTitle]];
    return [operations canRedo];
  }
  if (sel_isEqual(action, @selector(emptyTrash:))) {
    return [operations trashHasItems];
  }
  if (sel_isEqual(action, @selector(lookInside:))) {
    /* Always on offer in the old application; with nothing selected it
     * shows the folder itself (S-LOOK-011). */
    return [GWLookInsidePanel canToggleFromMenuForCollection:[[self commandTarget] collection]];
  }
  if (sel_isEqual(action, @selector(writeImageToDisk:))) {
    return [self canWriteImageToDisk];
  }
  if (sel_isEqual(action, @selector(openWithApplication:)) ||
      sel_isEqual(action, @selector(openWithOther:))) {
    /* Asked of every Open With item on every event: no list of paths. */
    id target = [self commandTarget];
    if ([target respondsToSelector:@selector(hasSelectedPaths)]) {
      return [target hasSelectedPaths];
    }
    return [[self selectedPathsForOpenWith] count] > 0;
  }
  /* The front window may have changed since the Go menu was built. */
  if (sel_isEqual(action, @selector(rewind:))) {
    return [GWRewindWindow isAvailableForFolder:[self frontFolderPath]];
  }
  if (sel_isEqual(action, @selector(showRewindSchedule:))) {
    return [GWRewindWindow isScheduleAvailable];
  }
  if ([self isApplicationCommand:action]) {
    return YES;
  }
  id target = [self commandTarget];
  if (target != nil && [target respondsToSelector:action]) {
    return [target validateMenuItem:item];
  }
  /* Hide, Show All and Bring All to Front are the toolkit's own commands:
   * always on offer, as in the old application. */
  return [NSApp respondsToSelector:action];
}

@end
