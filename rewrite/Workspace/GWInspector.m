/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The elevation follows the sudo(8) manual: -A asks through the askpass
 * program of the session.
 */

#import "GWInspector.h"
#import "GWDesktopWindowController.h"
#import "GWInspectorSummary.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWLocalization.h"
#import "GWViewerWindowController.h"
#import "GWWindowPlace.h"
#import <GWCore/GWCore.h>

#include <stdlib.h>
#include <unistd.h>

/* More items than this get the summary window (S-INSP-001). */
static const NSUInteger MaximumInfoWindows = 10;
/* The step of the cascade (S-INSP-003). */
static const CGFloat CascadeStep = 22;

@implementation GWInspector {
  NSMutableArray *_windows;
  /* The top left corner of the window placed last. */
  NSPoint _lastTopLeft;
  BOOL _hasPlaced;
  NSMutableDictionary *_lockRequests;
  /* The live Inspector (S-INSP-501): one window at a time, an Info window
   * for one item or a summary for several, in one place. */
  NSMenu *_fileMenu;
  NSMenuItem *_liveItem;
  GWInspectorWindowController *_live;
  GWInspectorSummary *_liveSummary;
  NSWindow *_liveShown;
  /* The window that keeps the keys while the window manager focuses the
   * presentation just shown. */
  NSWindow *_keyAfterSwap;
  BOOL _liveOpen;
  BOOL _followPending;
}

+ (instancetype)sharedInspector
{
  static GWInspector *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _windows = [NSMutableArray array];
    _lockRequests = [NSMutableDictionary dictionary];
    /* Info windows follow the change notices of S-OPS-601, not each other
     * (S-INSP-303). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(fileSystemDidChange:)
                                                 name:GWFileSystemDidChangeNotification
                                               object:nil];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(settingsDidChange:)
                   name:GWSettingsDidChangeNotification
                 object:nil];
    /* The selection changes in a window, or another window becomes the
     * one the commands act on. */
    [center addObserver:self
               selector:@selector(selectionMayHaveChanged:)
                   name:GWItemCollectionSelectionDidChangeNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(windowDidBecomeKey:)
                   name:NSWindowDidBecomeKeyNotification
                 object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSArray *)infoWindows
{
  NSMutableArray *windows = [NSMutableArray array];
  for (GWInspectorWindowController *controller in _windows) {
    [windows addObject:[controller window]];
  }
  return windows;
}

- (GWInspectorWindowController *)controllerForPath:(NSString *)path
{
  for (GWInspectorWindowController *controller in _windows) {
    if ([controller.path isEqualToString:path]) {
      return controller;
    }
  }
  return nil;
}

#pragma mark - Opening

- (void)showInfoForPaths:(NSArray *)paths
{
  NSArray *items = GWUniqueStandardPaths(paths);
  if ([items count] == 0) {
    return;
  }
  if ([items count] > MaximumInfoWindows) {
    [[GWInspectorSummary sharedSummary] showPaths:items];
    return;
  }
  for (NSString *path in items) {
    GWInspectorWindowController *controller = [self controllerForPath:path];
    if (controller == nil) {
      controller = [[GWInspectorWindowController alloc] initWithPath:path owner:self];
      if (controller == nil) {
        continue;
      }
      [self place:[controller window]];
      [_windows addObject:controller];
    }
    /* An item with a window gets that window forward, not a second one. */
    [[controller window] makeKeyAndOrderFront:nil];
  }
}

/* Each window steps down and to the right of the last one; a tall window
 * steps on while its upper half shows, and the steps start over at the
 * top when one would not fit (S-INSP-003). */
- (void)place:(NSWindow *)window
{
  NSPoint topLeft = GWCascadeTopLeft(_lastTopLeft, _hasPlaced, [window frame].size,
                                     [[NSScreen mainScreen] visibleFrame], CascadeStep);
  [window setFrameTopLeftPoint:topLeft];
  _lastTopLeft = topLeft;
  /* Closing windows does not send the next one back to the start. */
  _hasPlaced = YES;
}

#pragma mark - GWInspectorOwner

- (void)infoWindowWillClose:(GWInspectorWindowController *)controller
{
  /* Released on the next turn of the loop, not inside its own close. */
  GWInspectorWindowController *keep = controller;
  [_windows removeObjectIdenticalTo:controller];
  [keep performSelector:@selector(self) withObject:nil afterDelay:0];
  if (controller == _live) {
    _live = nil;
    [self liveWindowClosed:[controller window]
                  itemGone:[GWItemInfo infoForPath:controller.path] == nil];
  }
}

/* Linux lets only a privileged process set the immutable flag: the
 * application runs itself through the elevation tool and its password
 * window, as an administrator operation does (S-INSP-205). */
- (void)infoWindow:(GWInspectorWindowController *)controller
         setLocked:(BOOL)locked
            ofPath:(NSString *)path
{
  NSArray *command = [self lockCommandForLocked:locked path:path];
  if (command == nil) {
    [controller reportFailure:GWLocalized(@"Locking this item needs administrator rights.",
                                          @"Info window")];
    [controller refresh];
    return;
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:[command firstObject]];
  [task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
  /* What a helper that could not start wrote is what the user is told. */
  [task setStandardError:[NSPipe pipe]];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(lockTaskEnded:)
                                               name:NSTaskDidTerminateNotification
                                             object:task];
  NSValue *key = [NSValue valueWithNonretainedObject:task];
  /* The task and the window live until the task ended. */
  [_lockRequests setObject:@[ task, controller ] forKey:key];
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:task];
    [_lockRequests removeObjectForKey:key];
    [controller reportFailure:nil];
  }
}

- (NSArray *)lockCommandForLocked:(BOOL)locked path:(NSString *)path
{
  /* As an administrator operation is run: the elevation tool clears the
   * environment, and the command names the library folders itself. */
  return GWAdministratorCommandWithArguments([[NSBundle mainBundle] executablePath],
                                             @[ @"--set-locked", locked ? @"1" : @"0", path ]);
}

- (void)lockTaskEnded:(NSNotification *)note
{
  NSTask *task = [note object];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSTaskDidTerminateNotification
                                                object:task];
  NSValue *key = [NSValue valueWithNonretainedObject:task];
  GWInspectorWindowController *controller = [[_lockRequests objectForKey:key] lastObject];
  [_lockRequests removeObjectForKey:key];
  if (controller == nil) {
    return;
  }
  /* The same rule as an administrator operation (S-OPS-013): a refused
   * password was told by the password prompt; a helper that ran and
   * failed says nothing useful, one that could not start says why. */
  int status = [task terminationStatus];
  NSData *written = [[[task standardError] fileHandleForReading] readDataToEndOfFile];
  if (GWElevatedEndForExitStatus(status) == GWElevatedEndFailed) {
    NSString *text = [[[NSString alloc] initWithData:written encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL said = status != GWElevatedHelperFailedStatus && [text length] > 0;
    [controller reportFailure:said ? text : nil];
  }
  [controller refresh];
}

#pragma mark - The live Inspector (S-INSP-501, S-INSP-502)

- (BOOL)liveInspectorEnabled
{
  return [[NSUserDefaults standardUserDefaults] boolForKey:GWLiveInspectorKey];
}

- (void)attachToFileMenu:(NSMenu *)menu
{
  _fileMenu = menu;
  [self applyLiveSetting];
}

- (void)settingsDidChange:(NSNotification *)note
{
  NSString *key = [[note userInfo] objectForKey:GWSettingsKeyKey];
  if (key == nil || [key isEqualToString:GWLiveInspectorKey]) {
    [self applyLiveSetting];
  }
}

/* The setting applies at once: off takes the command away and closes the
 * live Inspector, so Option-Command-I does nothing, as in the old
 * application. */
- (void)applyLiveSetting
{
  if (![self liveInspectorEnabled]) {
    [self closeLiveInspector];
    [[_liveItem menu] removeItem:_liveItem];
    _liveItem = nil;
    return;
  }
  if (_liveItem != nil || _fileMenu == nil) {
    return;
  }
  _liveItem = [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Show Inspector", @"menu item")
                                         action:@selector(showInspector:)
                                  keyEquivalent:@"i"];
  [_liveItem setKeyEquivalentModifierMask:NSCommandKeyMask | NSAlternateKeyMask];
  [_liveItem setTarget:self];
  /* After Get Summary Info, found by its command: the toolkit's lookup by
   * target and action does not match an item without a target. */
  NSInteger index = [_fileMenu numberOfItems];
  for (NSInteger i = 0; i < [_fileMenu numberOfItems]; i++) {
    if (sel_isEqual([[_fileMenu itemAtIndex:i] action], NSSelectorFromString(@"getSummaryInfo:"))) {
      index = i + 1;
    }
  }
  [_fileMenu insertItem:_liveItem atIndex:index];
}

- (void)showInspector:(id)sender
{
  if (![self liveInspectorEnabled]) {
    return;
  }
  if (_liveOpen) {
    [self closeLiveInspector];
    return;
  }
  _liveOpen = YES;
  [self followSelection];
}

- (NSWindow *)liveInspectorWindow
{
  return _liveOpen ? _liveShown : nil;
}

- (void)closeLiveInspector
{
  _liveOpen = NO;
  _liveShown = nil;
  [_live close];
  [[_liveSummary window] close];
}

/* Coalesced: a click that changes the selection and the key window at once
 * shows the outcome once. */
- (void)selectionMayHaveChanged:(NSNotification *)note
{
  if (!_liveOpen || _followPending) {
    return;
  }
  _followPending = YES;
  [self performSelector:@selector(followSelection) withObject:nil afterDelay:0];
}

- (void)followSelection
{
  _followPending = NO;
  NSArray *paths = GWUniqueStandardPaths(_selectionSource != nil ? _selectionSource() : @[]);
  /* With nothing to show the window keeps what it shows. */
  if (!_liveOpen || [paths count] == 0) {
    return;
  }
  NSWindow *next = nil;
  if ([paths count] == 1) {
    if (_live == nil) {
      _live = [[GWInspectorWindowController alloc] initWithPath:[paths firstObject] owner:self];
    }
    else {
      [_live showItemAtPath:[paths firstObject]];
    }
    next = [_live window];
  }
  else {
    if (_liveSummary == nil) {
      _liveSummary = [[GWInspectorSummary alloc] init];
      [[NSNotificationCenter defaultCenter] addObserver:self
                                               selector:@selector(liveSummaryWillClose:)
                                                   name:NSWindowWillCloseNotification
                                                 object:[_liveSummary window]];
    }
    /* A closed summary stopped its counting; it starts again. */
    if (![[_liveSummary window] isVisible] || ![paths isEqualToArray:_liveSummary.paths]) {
      [_liveSummary presentPaths:paths];
    }
    next = [_liveSummary window];
  }
  if (next == nil || next == _liveShown) {
    return;
  }
  /* The other presentation takes the place of the one shown, which closes:
   * to the user it is one window. */
  NSWindow *shown = _liveShown;
  _liveShown = next;
  if (shown != nil) {
    [next setFrameTopLeftPoint:NSMakePoint(NSMinX([shown frame]), NSMaxY([shown frame]))];
    [shown close];
  }
  else {
    [next setFrameTopLeftPoint:GWCascadeTopLeft(NSZeroPoint, NO, [next frame].size,
                                                [[NSScreen mainScreen] visibleFrame], CascadeStep)];
  }
  /* In front, but the keys stay with the window whose selection it shows.
   * The window manager focuses a window it maps a moment later, more than
   * once; for a second that focus is handed back (windowDidBecomeKey:). */
  NSWindow *key = [NSApp keyWindow];
  [next orderFront:nil];
  if (key != nil && key != next && key != shown) {
    [key makeKeyWindow];
    _keyAfterSwap = key;
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(forgetKeyAfterSwap)
                                               object:nil];
    [self performSelector:@selector(forgetKeyAfterSwap) withObject:nil afterDelay:1.0];
  }
}

- (void)forgetKeyAfterSwap
{
  _keyAfterSwap = nil;
}

- (void)windowDidBecomeKey:(NSNotification *)note
{
  if (_keyAfterSwap != nil && [note object] == _liveShown) {
    /* After the toolkit has finished making the presentation key. */
    [_keyAfterSwap performSelector:@selector(makeKeyWindow) withObject:nil afterDelay:0];
    return;
  }
  [self selectionMayHaveChanged:note];
}

/* The user closed the live Inspector: it stays closed until Show Inspector.
 * An item that went away closes its window too; then the Inspector shows
 * the selection again. */
- (void)liveWindowClosed:(NSWindow *)window itemGone:(BOOL)gone
{
  if (!_liveOpen || window != _liveShown) {
    return;
  }
  _liveShown = nil;
  if (gone) {
    [self selectionMayHaveChanged:nil];
  }
  else {
    _liveOpen = NO;
  }
}

- (void)liveSummaryWillClose:(NSNotification *)note
{
  [self liveWindowClosed:[note object] itemGone:NO];
}

#pragma mark - Live updates (S-INSP-302)

- (void)fileSystemDidChange:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  NSString *operation = [info objectForKey:GWFileSystemOperationKey];
  NSString *source = [info objectForKey:GWFileSystemSourceKey];
  NSString *destination = [info objectForKey:GWFileSystemDestinationKey];
  NSArray *files = [info objectForKey:GWFileSystemFilesKey];
  NSArray *origfiles = [info objectForKey:GWFileSystemOrigFilesKey];
  if ([destination length] == 0) {
    destination = source;
  }
  BOOL moves = [operation isEqualToString:@"rename"] || [operation isEqualToString:@"move"];
  /* The live Inspector's window follows its item like any other. */
  NSArray *controllers = _live != nil ? [_windows arrayByAddingObject:_live] : [_windows copy];
  for (GWInspectorWindowController *controller in controllers) {
    NSString *path = controller.path;
    NSString *moved = nil;
    if (moves && [files count] == [origfiles count]) {
      for (NSUInteger i = 0; i < [origfiles count] && moved == nil; i++) {
        NSString *before = [source stringByAppendingPathComponent:[origfiles objectAtIndex:i]];
        NSString *after = [destination stringByAppendingPathComponent:[files objectAtIndex:i]];
        if ([path isEqualToString:before]) {
          moved = after;
        }
        else if ([path hasPrefix:[before stringByAppendingString:@"/"]]) {
          /* An enclosing folder moved: the item moved with it. */
          moved = [after stringByAppendingString:[path substringFromIndex:[before length]]];
        }
      }
    }
    if (moved != nil && ![moved isEqualToString:path]) {
      [controller followToPath:moved];
    }
    else {
      /* A deleted or trashed item closes its window there. */
      [controller refresh];
    }
  }
}

@end

#pragma mark - File > Get Info

@implementation GWViewerWindowController (GWInspector)

/* With nothing selected the command describes the window's own folder, the
 * item the window stands for. */
- (void)getInfo:(id)sender
{
  NSArray *paths = [self selectedPaths];
  [[GWInspector sharedInspector] showInfoForPaths:[paths count] > 0 ? paths : @[ self.path ]];
}

@end

@implementation GWDesktopWindowController (GWInspector)

- (void)getInfo:(id)sender
{
  NSArray *paths = [self selectedPaths];
  if ([paths count] == 0) {
    paths = @[ [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"] ];
  }
  [[GWInspector sharedInspector] showInfoForPaths:paths];
}

@end

#pragma mark - The privileged helper

int GWInspectorLockHelperMain(const char *flag, const char *path)
{
  @autoreleasepool {
    /* Only through the elevation tool, which names the user it acts for. */
    /* Never the status of a refused password (GWElevatedEndForExitStatus). */
    const int failed = GWElevatedHelperFailedStatus;
    const char *invoker = getenv("SUDO_UID");
    if (geteuid() != 0 || invoker == NULL || flag == NULL || path == NULL) {
      return failed;
    }
    char *end = NULL;
    unsigned long uid = strtoul(invoker, &end, 10);
    if (end == invoker || *end != '\0') {
      return failed;
    }
    BOOL locked = strcmp(flag, "1") == 0;
    if (!locked && strcmp(flag, "0") != 0) {
      return failed;
    }
    NSString *target =
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                    length:strlen(path)];
    return [GWItemInfo helperSetLocked:locked ofPath:target invokingUser:(uid_t)uid] == 0 ? 0
                                                                                          : failed;
  }
}
