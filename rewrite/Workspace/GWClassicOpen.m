/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWClassicOpen.h"
#import "GWAlert.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* A resource fork larger than this is no resource fork. */
static const unsigned long long ForkFileMax = 64 << 20;

NSString *GWClassicApplication(void)
{
  NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:@"Blue"];
  return path != nil && [[NSFileManager defaultManager] fileExistsAtPath:path] ? @"Blue" : nil;
}

BOOL GWOpensInClassicEnvironment(NSString *path)
{
  if (GWClassicApplication() == nil) {
    return NO;
  }
  if (GWIsClassicDiskImage(path)) {
    return YES;
  }
  GWClassicRole role = GWClassicRoleOfFile(path);
  /* "SimpleText 1.4" has an extension in name only. */
  NSString *extension = [path pathExtension];
  if ([extension length] > 0 && role != GWClassicRoleApplication) {
    NSString *claimed = [[NSWorkspace sharedWorkspace] getBestAppInRole:nil forExtension:extension];
    if (claimed != nil && ![claimed hasPrefix:@"Blue"]) {
      return NO;
    }
  }
  return role != GWClassicRoleNone;
}

#pragma mark - Starting a program

/* Opens an application in the environment the user starts, or in one that can
 * run it when that one cannot. */
static void RunInClassic(NSString *path)
{
  NSBundle *blue = [NSBundle
      bundleWithPath:[[NSWorkspace sharedWorkspace] fullPathForApplication:GWClassicApplication()]];
  NSMutableArray *backends = [NSMutableArray array];
  for (NSString *each in [blue pathsForResourcesOfType:@"backend" inDirectory:@"Backends"]) {
    [backends addObject:[[each lastPathComponent] stringByDeletingPathExtension]];
  }
  [[NSUserDefaults standardUserDefaults] synchronize];
  NSString *chosen = [[[NSUserDefaults standardUserDefaults] persistentDomainForName:@"Blue"]
      objectForKey:@"BlueBackend"];
  NSString *backend = GWClassicBackendOverride(GWClassicNeedsPowerPC(path), chosen, backends);
  if (backend != nil && [blue executablePath] != nil) {
    [GWLauncher launchProgramAtPath:[blue executablePath]
                          arguments:@[ @"-BlueBackend", backend, @"-GSFilePath", path ]
                          directory:nil];
    return;
  }
  [GWLauncher openFile:path withApplication:GWClassicApplication()];
}

#pragma mark - Resource fork files

static NSData *FinderInfoOf(const char *type, const char *creator)
{
  NSMutableData *info = [NSMutableData dataWithLength:32];
  memcpy([info mutableBytes], type, 4);
  memcpy((char *)[info mutableBytes] + 4, creator, 4);
  return info;
}

/* Writes the helper files Blue reads beside path. */
static BOOL GiveClassicHelpers(NSString *path, NSData *fork, NSData *info)
{
  NSArray *data = @[ info ?: [NSData data], fork ];
  NSArray *kinds = GWClassicHelperNames();
  for (NSUInteger i = 0; i < [kinds count]; i++) {
    if ([[data objectAtIndex:i] length] == 0) {
      continue;
    }
    NSString *helper = GWClassicHelperPath(path, [kinds objectAtIndex:i]);
    [[NSFileManager defaultManager] createDirectoryAtPath:[helper stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    if (![[data objectAtIndex:i] writeToFile:helper atomically:YES]) {
      return NO;
    }
  }
  return YES;
}

/* The pair of a fork file that has no data file, built where it clutters
 * nothing. */
static NSString *StandIn(NSString *path, NSData *fork, NSData *info)
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  NSString *folder =
      [[[NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject]
          stringByAppendingPathComponent:@"WorkspaceNext/Classic"]
          stringByAppendingPathComponent:[NSString
                                             stringWithFormat:@"%lx", (unsigned long)[path hash]]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files removeItemAtPath:folder error:NULL];
  NSString *item = [folder stringByAppendingPathComponent:name];
  if (![files createDirectoryAtPath:folder
          withIntermediateDirectories:YES
                           attributes:nil
                                error:NULL] ||
      ![[NSData data] writeToFile:item atomically:NO] || !GiveClassicHelpers(item, fork, info)) {
    return nil;
  }
  return item;
}

/* "PICT, snd" */
static NSString *Kinds(NSDictionary *types)
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *type in [[types allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    [names
        addObject:[type stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
  }
  return [names componentsJoinedByString:@", "];
}

static BOOL OpenForkFile(NSString *path)
{
  NSDictionary *attributes = [[NSFileManager defaultManager] fileAttributesAtPath:path
                                                                     traverseLink:YES];
  NSData *fork = nil;
  NSData *info = nil;
  if ([attributes fileSize] > ForkFileMax ||
      !GWClassicForkFile([NSData dataWithContentsOfFile:path], &fork, &info)) {
    return NO;
  }
  BOOL application = GWClassicForkIsApplication(fork, info);
  if (info == nil && application) {
    info = FinderInfoOf("APPL", "????");
  }
  NSString *owner = GWClassicForkOwner(path);
  if (owner != nil) {
    /* The data file takes over its fork, when it has none of its own. */
    if (GWClassicResourceFork(owner) == nil && GWClassicFinderInfo(owner) == nil) {
      GiveClassicHelpers(owner, fork, info);
    }
    [GWLauncher openFile:owner];
    return YES;
  }
  NSString *name = [path lastPathComponent];
  NSString *title =
      [NSString stringWithFormat:GWLocalized(@"\u201c%@\u201d is the resource fork of a classic "
                                             @"file.",
                                             @"alert"),
                                 name];
  NSString *classic = GWClassicApplication();
  if (application) {
    NSString *item = classic != nil ? StandIn(path, fork, info) : nil;
    /* A program for the PowerPC keeps its code in the data file. */
    if (item != nil && !GWClassicNeedsPowerPC(item)) {
      RunInClassic(item);
      return YES;
    }
    GWShowAlert(title,
                classic == nil
                    ? GWLocalized(@"It is an application, and Blue is needed to run it.", @"alert")
                    : GWLocalized(@"It is an application whose program is in its other "
                                  @"file, which is missing.",
                                  @"alert"));
    return YES;
  }
  NSString *text = [NSString
      stringWithFormat:GWLocalized(@"It holds these kinds of resources: %@. There is no file "
                                   @"next to it that they belong to.",
                                   @"alert"),
                       Kinds(GWClassicResourceTypes(fork))];
  NSArray *buttons =
      classic != nil ? @[ GWLocalized(@"OK", @"button"), GWLocalized(@"Open in Blue", @"button") ]
                     : @[ GWLocalized(@"OK", @"button") ];
  if (GWRunAlert(title, text, buttons, 0) == 1) {
    /* ResEdit's own type and creator: Blue's system opens it with that. */
    NSString *item = StandIn(path, fork, info ?: FinderInfoOf("rsrc", "RSED"));
    if (item != nil) {
      [GWLauncher openFile:item withApplication:classic];
    }
  }
  return YES;
}

#pragma mark -

BOOL GWOpenClassicPath(NSString *path)
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || folder) {
    return NO;
  }
  if ([[[path pathExtension] lowercaseString] isEqualToString:@"rsrc"] && OpenForkFile(path)) {
    return YES;
  }
  if (GWArchiveKindOfPath(path) == GWArchiveKindClassic) {
    id delegate = [NSApp delegate];
    if (GWArchiveToolPath(@"unar", nil) != nil && GWArchiveToolPath(@"lsar", nil) != nil &&
        [delegate respondsToSelector:@selector(expandClassicArchiveAtPath:)]) {
      [(id<GWClassicArchiveExpander>)delegate expandClassicArchiveAtPath:path];
      return YES;
    }
    /* Blue's system expands it with its own tools. */
    if (GWClassicApplication() != nil) {
      [GWLauncher openFile:path withApplication:GWClassicApplication()];
      return YES;
    }
    /* Extract names the program that is missing. */
    return NO;
  }
  if (GWClassicApplication() != nil && GWClassicRoleOfFile(path) == GWClassicRoleApplication) {
    RunInClassic(path);
    return YES;
  }
  return NO;
}
