/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "MDKIndexStatus.h"

static BOOL pathIsAtOrBelow(NSString *path, NSString *base)
{
  if ([path isEqualToString:base]) {
    return YES;
  }
  if ([base hasSuffix:@"/"]) {
    return [path hasPrefix:base];
  }
  return [path hasPrefix:[base stringByAppendingString:@"/"]];
}

/* The innermost recorded folder at or above path, searched through the
 * nested "subpaths" the indexer keeps for indexable folders inside others. */
static NSDictionary *innermostEntryHolding(NSString *path, NSArray *entries)
{
  NSDictionary *entry;

  for (entry in entries) {
    if (pathIsAtOrBelow(path, [entry objectForKey:@"path"])) {
      NSDictionary *inner = innermostEntryHolding(path, [entry objectForKey:@"subpaths"]);

      return inner ? inner : entry;
    }
  }
  return nil;
}

/* A recorded folder inside path that the indexer has not finished leaves
 * files there out of the index. */
static BOOL hasUnfinishedEntryInside(NSString *path, NSArray *entries)
{
  NSDictionary *entry;

  for (entry in entries) {
    if (pathIsAtOrBelow([entry objectForKey:@"path"], path) &&
        [[entry objectForKey:@"indexed"] boolValue] == NO) {
      return YES;
    }
    if (hasUnfinishedEntryInside(path, [entry objectForKey:@"subpaths"])) {
      return YES;
    }
  }
  return NO;
}

static BOOL indexCoversPath(NSString *path, NSArray *status, NSArray *excludedPaths)
{
  NSDictionary *holder = innermostEntryHolding(path, status);
  NSString *excluded;

  if (holder == nil || [[holder objectForKey:@"indexed"] boolValue] == NO) {
    return NO;
  }
  if (hasUnfinishedEntryInside(path, status)) {
    return NO;
  }
  for (excluded in excludedPaths) {
    if (pathIsAtOrBelow(path, excluded) || pathIsAtOrBelow(excluded, path)) {
      return NO;
    }
  }
  return YES;
}

BOOL MDKIndexCoversPaths(NSArray *paths, NSArray *status, NSArray *excludedPaths)
{
  NSString *path;

  if ([paths count] == 0) {
    return NO;
  }
  for (path in paths) {
    if (indexCoversPath(path, status, excludedPaths) == NO) {
      return NO;
    }
  }
  return YES;
}

BOOL MDKUserIndexCoversPaths(NSArray *paths)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *statusPath;
  NSArray *status;

  [defaults synchronize];
  if ([defaults boolForKey:@"GSMetadataIndexingEnabled"] == NO) {
    return NO;
  }
  /* Where mdextractor records which indexable folders it has finished.
   * It writes the file atomically, so it is read without its lock. */
  statusPath =
      [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject];
  statusPath = [statusPath stringByAppendingPathComponent:@"gmds/.db/status.plist"];
  status = [NSArray arrayWithContentsOfFile:statusPath];
  return MDKIndexCoversPaths(paths, status, [defaults arrayForKey:@"GSMetadataExcludedPaths"]);
}
