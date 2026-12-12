/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSearchResultSet.h"

@implementation GWSearchResultSet

- (void)dealloc
{
  [paths release];
  [known release];
  [super dealloc];
}

- (id)init
{
  self = [super init];
  if (self) {
    paths = [NSMutableArray new];
    known = [NSMutableSet new];
  }
  return self;
}

- (NSArray *)addPaths:(NSArray *)somePaths
{
  NSMutableArray *added = [NSMutableArray array];
  NSString *path;

  for (path in somePaths) {
    if ([known containsObject:path] == NO) {
      [known addObject:path];
      [paths addObject:path];
      [added addObject:path];
    }
  }
  return added;
}

/* Each result is checked once: it goes if it, or a folder above it, is
 * among the paths gone.  Going through all results for every path gone
 * took about a minute for 20000 of 40000. */
- (NSArray *)removePathsAtOrBelow:(NSArray *)gonePaths
{
  NSMutableSet *gone = [NSMutableSet setWithCapacity:[gonePaths count]];
  NSMutableArray *removed = [NSMutableArray array];
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[paths count]];
  NSString *p;

  for (p in gonePaths) {
    /* "/d/" names the same folder as "/d". */
    if ([p length] > 1 && [p hasSuffix:@"/"]) {
      p = [p substringToIndex:[p length] - 1];
    }
    [gone addObject:p];
  }
  for (p in paths) {
    NSString *up = p;
    BOOL isGone = NO;

    while (isGone == NO) {
      NSString *parent = [up stringByDeletingLastPathComponent];

      isGone = [gone containsObject:up];
      if ([parent isEqual:up] || [parent length] == 0) {
        break;
      }
      up = parent;
    }
    if (isGone) {
      [removed addObject:p];
      [known removeObject:p];
    }
    else {
      [kept addObject:p];
    }
  }
  [paths setArray:kept];
  return removed;
}

- (BOOL)containsPath:(NSString *)path
{
  return [known containsObject:path];
}

- (NSArray *)paths
{
  return paths;
}

- (NSUInteger)count
{
  return [paths count];
}

- (void)removeAllPaths
{
  [paths removeAllObjects];
  [known removeAllObjects];
}

@end
