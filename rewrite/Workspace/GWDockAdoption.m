/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockAdoption.h"
#import "GWDockWindowMatch.h"
#import <GWPlatform/GWPlatform.h>

NSArray *GWInstalledApplicationPaths(void)
{
  NSMutableArray *paths = [NSMutableArray array];
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *folder in NSSearchPathForDirectoriesInDomains(NSAllApplicationsDirectory,
                                                               NSAllDomainsMask, YES)) {
    for (NSString *entry in [files contentsOfDirectoryAtPath:folder error:NULL]) {
      if ([[entry pathExtension] isEqualToString:@"app"]) {
        [paths addObject:[folder stringByAppendingPathComponent:entry]];
      }
    }
  }
  return paths;
}

NSArray *GWAdoptionsForWindows(NSArray *windows, NSArray *bundlePaths)
{
  NSMutableArray *matchers = [NSMutableArray array];
  NSMutableDictionary *pathOfMatcher = [NSMutableDictionary dictionary];
  for (NSString *path in bundlePaths) {
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    GWApplicationMatcher *matcher =
        [[GWApplicationMatcher alloc] initWithBundleName:name
                                           windowClasses:GWWindowClassNamesOfBundle(path)];
    [matchers addObject:matcher];
    [pathOfMatcher setObject:path forKey:[NSValue valueWithPointer:(__bridge void *)matcher]];
  }
  NSMutableArray *adoptions = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  for (GWClientWindow *window in windows) {
    if (window.skipsTaskbar || window.pid <= 0) {
      continue;
    }
    GWApplicationMatcher *matcher =
        [GWApplicationMatcher uniqueMatcherForWindow:window amongMatchers:matchers];
    NSValue *key = [NSValue valueWithPointer:(__bridge void *)matcher];
    NSString *path = [pathOfMatcher objectForKey:key];
    if (path != nil && ![seen containsObject:path]) {
      [seen addObject:path];
      [adoptions addObject:@{ @"path" : path, @"pid" : @(window.pid) }];
    }
  }
  return adoptions;
}

NSArray *GWAdoptionsToApply(NSArray *adoptions,
                            NSUInteger scan,
                            NSUInteger current,
                            NSDictionary *knownPids)
{
  NSMutableArray *wanted = [NSMutableArray array];
  if (scan != current) {
    return wanted;
  }
  for (NSDictionary *adoption in adoptions) {
    int known = [[knownPids objectForKey:[adoption objectForKey:@"path"]] intValue];
    if (!GWLaunchNoticeIsRedundant(known)) {
      [wanted addObject:adoption];
    }
  }
  return wanted;
}

BOOL GWLaunchNoticeIsRedundant(int knownPid)
{
  return knownPid > 0;
}

BOOL GWStartupRescanIsDue(NSTimeInterval delay)
{
  return delay >= 0 && delay < GWScanDelayCap;
}

NSArray *GWMinimizedWindowsToAdopt(NSArray *windows, NSSet *iconic, NSSet *putAway, int ownPid,
                                   NSUInteger limit)
{
  NSMutableArray *adopted = [NSMutableArray array];
  for (GWClientWindow *window in windows) {
    if ([adopted count] >= limit) {
      break;
    }
    NSNumber *number = @(window.windowID);
    BOOL minimized = window.hidden || (!window.mapped && [iconic containsObject:number]);
    if (minimized && !window.secondary && (ownPid <= 0 || window.pid != ownPid) &&
        ![putAway containsObject:number]) {
      [adopted addObject:number];
    }
  }
  return adopted;
}
