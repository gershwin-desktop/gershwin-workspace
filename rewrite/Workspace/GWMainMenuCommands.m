/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWMainMenuCommands.h"
#import "GWCommandTable.h"
#import "GWExternalTool.h"
#import "GWHistoryWindow.h"
#import "GWInspectorSummary.h"
#import "GWPlaceCounterpart.h"

static NSString *const DefaultSpatialKey = @"GWDefaultViewerSpatial";

/* Declared by GWAppDelegate.m. */
@interface GWAppDelegate (GWPlaces)
- (void)goToPlace:(NSString *)path;
- (void)goToPlaceOrCounterpart:(NSString *)path;
@end

@implementation GWAppDelegate (GWMainMenuCommands)

- (void)attachToolkitMenus
{
  [NSApp setServicesMenu:[[GWCommandTable menuItemAtPath:@"Workspace > Services"] submenu]];
  [NSApp setWindowsMenu:[[GWCommandTable menuItemAtPath:@"Window"] submenu]];
}

#pragma mark - Go: the standard places

/* A folder of the home folder, made when it is missing as the sidebar does
 * (S-VIEW-345), so the item never opens nothing. */
- (void)goToHomeFolderNamed:(NSString *)name
{
  NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:name];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [self goToPlace:path];
}

- (void)goToDocuments:(id)sender
{
  [self goToHomeFolderNamed:@"Documents"];
}

- (void)goToDownloads:(id)sender
{
  [self goToHomeFolderNamed:@"Downloads"];
}

- (void)goToMusic:(id)sender
{
  [self goToHomeFolderNamed:@"Music"];
}

- (void)goToPictures:(id)sender
{
  [self goToHomeFolderNamed:@"Pictures"];
}

- (void)goToVideos:(id)sender
{
  [self goToHomeFolderNamed:@"Videos"];
}

- (void)goToUtilities:(id)sender
{
  /* The Utilities folder of the Applications folder in force: the system
   * one, or with Option the user's. */
  NSString *applications = GWSystemApplicationsPath();
  if (applications != nil) {
    [self goToPlaceOrCounterpart:[applications stringByAppendingPathComponent:@"Utilities"]];
  }
}

- (void)goToRecents:(id)sender
{
  [[GWHistoryWindow sharedHistory] showForOwner:self];
}

#pragma mark - File

/* With nothing selected the summary describes the window's folder, as Get
 * Info does. */
- (void)getSummaryInfo:(id)sender
{
  id target = [self commandTarget];
  NSArray *paths =
      [target respondsToSelector:@selector(selectedPaths)] ? [target selectedPaths] : @[];
  if ([paths count] == 0) {
    NSString *folder = [target respondsToSelector:@selector(path)] ? [target path] : nil;
    paths = @[ folder ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"] ];
  }
  [[GWInspectorSummary sharedSummary] showPaths:paths];
}

- (NSArray *)selectedPlainFiles
{
  id target = [self commandTarget];
  NSArray *paths =
      [target respondsToSelector:@selector(selectedPaths)] ? [target selectedPaths] : @[];
  NSMutableArray *files = [NSMutableArray array];
  for (NSString *path in paths) {
    BOOL folder = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && !folder) {
      [files addObject:path];
    }
  }
  return files;
}

/* Whether Print has a file to print; asked of the menu on every event, so it stops
 * at the first plain file instead of listing the whole selection. */
- (BOOL)hasSelectedPlainFile
{
  id collection = [[self commandTarget] collection];
  return [collection firstSelectedItemPassing:^BOOL(GWItem *item) {
           BOOL folder = NO;
           return [[NSFileManager defaultManager] fileExistsAtPath:item.path isDirectory:&folder] &&
                  !folder;
         }] != nil;
}

/* Runs lp for each file, off the main thread: the tool blocks while the
 * print system takes the job. */
- (void)runPrintTool:(NSArray *)files
{
  @autoreleasepool {
    NSString *lp = GWFindTool(@"lp");
    for (NSString *file in files) {
      if (lp == nil || !GWRunTool(lp, @[ file ], 30)) {
        [self performSelectorOnMainThread:@selector(beep) withObject:nil waitUntilDone:NO];
      }
    }
  }
}

- (void)beep
{
  NSBeep();
}

- (void)printFiles:(id)sender
{
  NSArray *files = [self selectedPlainFiles];
  if ([files count] == 0) {
    NSBeep();
    return;
  }
  [NSThread detachNewThreadSelector:@selector(runPrintTool:) toTarget:self withObject:files];
}

#pragma mark - View > View Behavior

- (void)setSpatialAsDefault:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:YES forKey:DefaultSpatialKey];
}

#pragma mark - Validation

- (BOOL)validateMainMenuItem:(NSMenuItem *)item answer:(BOOL *)answer
{
  SEL action = [item action];
  if (sel_isEqual(action, @selector(setBrowsingAsDefault:)) ||
      sel_isEqual(action, @selector(setSpatialAsDefault:))) {
    BOOL spatial = [[NSUserDefaults standardUserDefaults] boolForKey:DefaultSpatialKey];
    BOOL browsing = sel_isEqual(action, @selector(setBrowsingAsDefault:));
    [item setState:spatial != browsing ? NSOnState : NSOffState];
    *answer = YES;
    return YES;
  }
  if (sel_isEqual(action, @selector(printFiles:))) {
    /* The desktop's Print is always there, as in the old application. */
    *answer = [self commandTarget] == [self desktop] || [self hasSelectedPlainFile];
    return YES;
  }
  if (sel_isEqual(action, @selector(goToRecents:)) ||
      sel_isEqual(action, @selector(goToDocuments:)) ||
      sel_isEqual(action, @selector(goToDownloads:)) ||
      sel_isEqual(action, @selector(goToMusic:)) || sel_isEqual(action, @selector(goToPictures:)) ||
      sel_isEqual(action, @selector(goToVideos:)) ||
      sel_isEqual(action, @selector(goToUtilities:)) ||
      sel_isEqual(action, @selector(getSummaryInfo:))) {
    *answer = YES;
    return YES;
  }
  return NO;
}

@end
