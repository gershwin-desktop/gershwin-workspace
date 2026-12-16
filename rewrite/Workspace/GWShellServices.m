/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWShellServices.h"
#import "GWDockWindowController.h"
#import "GWGoToFolderPanel.h"
#import "GWInspector.h"

#import <GWPlatform/GWPlatform.h>

/* What the terminal preference holds when nothing was chosen. */
static NSString *const DefaultTerminal = @"xterm";

@interface GWShellServices () <GWFileManagerDelegate>
@end

static GWShellServices *Shared;

@implementation GWShellServices {
  __weak GWAppDelegate *_owner;
  GWFileManagerService *_bus;
  GWVolumes *_volumes;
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
    _volumes = [GWVolumes systemVolumes];
    __weak GWShellServices *weakSelf = self;
    [_volumes startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
      [weakSelf volumesDisappeared:changes.disappeared];
    }];
  }
  return self;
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
  if ([gone count] == 0) {
    return;
  }
  for (GWViewerWindowController *viewer in [_owner viewers]) {
    for (GWVolume *volume in gone) {
      if (![volume.mountPoint isEqualToString:@"/"] &&
          GWPathIsAtOrInside(viewer.path, volume.mountPoint)) {
        [[viewer window] close];
        break;
      }
    }
  }
}

#pragma mark - Terminal (S-PREF-101, S-PREF-402)

static NSString *ExecutableInPath(NSString *program)
{
  NSFileManager *files = [NSFileManager defaultManager];
  if ([program isAbsolutePath]) {
    return [files isExecutableFileAtPath:program] ? program : nil;
  }
  NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  for (NSString *folder in [search componentsSeparatedByString:@":"]) {
    NSString *candidate = [folder stringByAppendingPathComponent:program];
    if ([folder length] > 0 && [files isExecutableFileAtPath:candidate]) {
      return candidate;
    }
  }
  return nil;
}

+ (void)openTerminalAt:(NSString *)folder
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([defaults boolForKey:@"terminal_services"] &&
      [[NSWorkspace sharedWorkspace] openFile:folder withApplication:@"Terminal"]) {
    return;
  }
  NSString *program = [defaults stringForKey:@"defxterm"];
  if ([program length] == 0) {
    program = DefaultTerminal;
  }
  NSString *launchPath = ExecutableInPath(program);
  if (launchPath == nil) {
    NSRunAlertPanel(@"Open in Terminal", @"The terminal program \"%@\" cannot be found.", @"OK",
                    nil, nil, program);
    return;
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:launchPath];
  [task setArguments:GWTerminalArguments([defaults stringForKey:@"defaultxtermargs"])];
  [task setCurrentDirectoryPath:folder];
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    NSRunAlertPanel(@"Open in Terminal", @"The terminal program \"%@\" cannot be started.", @"OK",
                    nil, nil, program);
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
  NSString *folder = self.path;
  if ([selected count] == 1 && item.kind == GWItemKindFolder) {
    folder = item.path;
  }
  [GWShellServices openTerminalAt:folder];
}

@end
