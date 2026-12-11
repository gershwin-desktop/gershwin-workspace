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

- (NSArray *)removePathsAtOrBelow:(NSString *)path
{
  NSString *below = [path hasSuffix:@"/"] ? path : [path stringByAppendingString:@"/"];
  NSMutableArray *removed = [NSMutableArray array];
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[paths count]];
  NSString *p;

  for (p in paths) {
    if ([p isEqual:path] || [p hasPrefix:below]) {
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
