/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWShellServices.h"
#import "GWAlert.h"
#import "GWDesktopWindowController.h"
#import "GWDiskRename.h"
#import "GWDockWindowController.h"
#import "GWFilePanels.h"
#import "GWGoToFolderPanel.h"
#import "GWInspector.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import "GWTerminalChoice.h"

#import <GWPlatform/GWPlatform.h>

@interface GWShellServices () <GWFileManagerDelegate>
@end

static GWShellServices *Shared;

@implementation GWShellServices {
  __weak GWAppDelegate *_owner;
  GWFileManagerService *_bus;
  GWFilePanels *_filePanels;
  GWVolumes *_volumes;
  NSMutableSet *_renaming; /* mount points of disks being renamed */
}

+ (void)startForOwner:(GWAppDelegate *)owner
{
  if (Shared != nil) {
    return;
  }
  Shared = [[GWShellServices alloc] initWithOwner:owner];
}

- (instancetype)initWithOwner:(GWAppDelegate *)owner
{
  self = [super init];
  if (self != nil) {
    _owner = owner;
    /* Another file manager may own the name; the windows work without it. */
    _bus = [[GWFileManagerService alloc] initWithDelegate:self];
    if (![_bus registerAtAddress:nil]) {
      NSLog(@"WorkspaceNext: the file manager bus service is not available");
      _bus = nil;
    }
    /* Open and save panels for programs of other toolkits (S-PLAT-710);
     * another holder of the name keeps it. */
    _filePanels = [[GWFilePanels alloc] init];
    if (![_filePanels start]) {
      _filePanels = nil;
    }
    _volumes = [GWVolumes systemVolumes];
    _renaming = [NSMutableSet set];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(diskWillRename:)
                   name:GWDiskWillRenameNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(diskDidRename:)
                   name:GWDiskDidRenameNotification
                 object:nil];
    __weak GWShellServices *weakSelf = self;
    [_volumes startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
      [weakSelf volumesDisappeared:changes.disappeared];
    }];
  }
  return self;
}

+ (void)stop
{
  /* Callers waiting for a panel get Cancel, and the name is free for the
   * next session (S-PLAT-715). */
  if (Shared != nil) {
    [Shared->_filePanels stop];
  }
}

#pragma mark - FileManager1 (S-PLAT-701)

- (void)showFolders:(NSArray *)paths
{
  GWAppDelegate *owner = _owner;
  for (NSString *path in paths) {
    [owner openFolderAtPath:path newBrowser:NO];
  }
  if ([paths count] > 0) {
    [NSApp activateIgnoringOtherApps:YES];
  }
}

- (void)showItems:(NSDictionary *)itemsByParent
{
  GWAppDelegate *owner = _owner;
  for (NSString *parent in itemsByParent) {
    NSArray *names = [[itemsByParent objectForKey:parent] valueForKey:@"lastPathComponent"];
    GWViewerWindowController *viewer = [owner openFolderAtPath:parent newBrowser:NO];
    [viewer showFolder:viewer.path selecting:names];
  }
  if ([itemsByParent count] > 0) {
    [NSApp activateIgnoringOtherApps:YES];
  }
}

- (void)showItemProperties:(NSArray *)paths
{
  /* The same Info windows as the menu opens (S-INSP-304). */
  [[GWInspector sharedInspector] showInfoForPaths:paths];
  if ([paths count] > 0) {
    [NSApp activateIgnoringOtherApps:YES];
  }
}

/* Launcher entry signals go to the Dock's tiles (S-PLAT-706). */
- (void)launcherEntry:(NSString *)applicationURI didUpdate:(NSDictionary *)properties
{
  [[_owner dock] launcherEntry:applicationURI didUpdate:properties];
}

#pragma mark - Volumes (S-PLAT-608)

/* Browsing windows navigate, so every viewer inside the volume goes, not
 * only one opened on its root. */
- (void)volumesDisappeared:(NSArray *)gone
{
  for (GWVolume *volume in gone) {
    if (![volume.mountPoint isEqualToString:@"/"] &&
        ![_renaming containsObject:volume.mountPoint]) {
      [self closeViewersInside:volume.mountPoint];
    }
  }
}

- (void)closeViewersInside:(NSString *)mountPoint
{
  for (GWViewerWindowController *viewer in [_owner viewers]) {
    if (GWPathIsAtOrInside(viewer.path, mountPoint)) {
      [[viewer window] close];
    }
  }
}

/* A disk unmounted to write its label keeps its windows; they follow it
 * to the folder it is mounted on again (S-PLAT-611). */
- (void)diskWillRename:(NSNotification *)note
{
  [_renaming addObject:[[note userInfo] objectForKey:@"path"]];
}

- (void)diskDidRename:(NSNotification *)note
{
  NSString *old = [[note userInfo] objectForKey:@"path"];
  NSString *now = [[note userInfo] objectForKey:@"newPath"];
  [_renaming removeObject:old];
  for (GWViewerWindowController *viewer in [_owner viewers]) {
    if (now != nil && ![now isEqual:old] && GWPathIsAtOrInside(viewer.path, old)) {
      [viewer showFolder:[now stringByAppendingString:[viewer.path substringFromIndex:[old length]]]
               selecting:nil];
    }
  }
  /* A disk that could not be mounted again is gone after all. */
  if (now == nil && ![[[_volumes volumeAtPath:old] mountPoint] isEqual:old]) {
    [self closeViewersInside:old];
  }
}

#pragma mark - Terminal (S-PREF-101, S-PREF-402)

+ (void)openTerminalAt:(NSString *)folder
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *preference = [defaults stringForKey:@"defxterm"];
  /* The desktop's own Terminal, as in the old application; the program of
   * the preferences is the fallback, and the choice of one of the user's
   * own (S-PREF-402).  Terminal takes no folder to open, so a process of
   * its own starts in the folder, where its window's shell then runs. */
  BOOL installed = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"Terminal"] != nil;
  if (GWTerminalUsesApplication([defaults boolForKey:@"terminal_services"], preference,
                                installed) &&
      [GWLauncher startApplication:@"Terminal" inDirectory:folder]) {
    return;
  }
  NSString *program = GWTerminalProgramName(preference);
  NSString *launchPath = GWTerminalProgram(preference);
  if (launchPath == nil) {
    GWShowAlert(GWLocalized(@"Open in Terminal", @"alert title"),
                [NSString stringWithFormat:GWLocalized(@"The terminal program \"%@\" cannot be "
                                                       @"found.",
                                                       @"alert: program"),
                                           program]);
    return;
  }
  GWLaunchOutcome outcome = [GWLauncher
      launchProgramAtPath:launchPath
                arguments:GWTerminalArguments([defaults stringForKey:@"defaultxtermargs"])
                directory:folder];
  /* A refused binary has told the user why already. */
  if (outcome == GWLaunchFailed) {
    GWShowAlert(GWLocalized(@"Open in Terminal", @"alert title"),
                [NSString stringWithFormat:GWLocalized(@"The terminal program \"%@\" cannot be "
                                                       @"started.",
                                                       @"alert: program"),
                                           program]);
  }
}

@end

@implementation GWAppDelegate (GWShell)

- (void)goToFolder:(id)sender
{
  GWViewerWindowController *viewer = [self activeViewer];
  BOOL shown = [[viewer window] isVisible];
  NSString *path = [GWGoToFolderPanel runWithBase:shown ? viewer.path : nil];
  BOOL folder = NO;
  if (path == nil || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder]) {
    return;
  }
  if (!folder) {
    GWViewerWindowController *parent =
        [self openFolderAtPath:[path stringByDeletingLastPathComponent] newBrowser:NO];
    [parent showFolder:parent.path selecting:@[ [path lastPathComponent] ]];
    return;
  }
  /* As the Go menu places: a browsing window goes there itself. */
  if (shown && !viewer.spatial) {
    [viewer showFolder:path selecting:nil];
    return;
  }
  [self openFolderAtPath:path newBrowser:NO];
}

@end

@implementation GWViewerWindowController (GWShell)

- (void)openInTerminal:(id)sender
{
  NSArray *selected = [self.collection selectedItems];
  GWItem *item = [selected firstObject];
  [GWShellServices openTerminalAt:GWTerminalFolder(self.path, [selected valueForKey:@"path"],
                                                   item.kind == GWItemKindFolder)];
}

@end

@implementation GWDesktopWindowController (GWShell)

/* The folder the item is, or the Desktop folder with nothing selected. */
- (void)openInTerminal:(id)sender
{
  NSArray *paths = [self selectedPaths];
  BOOL folder = NO;
  if ([paths count] > 0) {
    [[NSFileManager defaultManager] fileExistsAtPath:[paths firstObject] isDirectory:&folder];
  }
  [GWShellServices
      openTerminalAt:GWTerminalFolder([NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"],
                                      paths, folder)];
}

@end
