/*
 * GWSidebarPlaces.m - the user's own folders the sidebar lists.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSidebarPlaces.h"

static BOOL isFolder(NSString *path)
{
  BOOL isDir = NO;

  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDir] && isDir;
}

NSArray *GWSidebarPlacePaths(NSString *home)
{
  static NSString *const inHome[] = { @"Applications", @"Documents", @"Downloads",
                                      @"Music",        @"Pictures",  @"Videos" };
  NSString *desktop = [home stringByAppendingPathComponent:@"Desktop"];
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;

  /* The Desktop leads, as the place every other one is reached from. */
  if (isFolder(desktop)) {
    [paths addObject:desktop];
  }
  [paths addObject:home];
  for (i = 0; i < sizeof(inHome) / sizeof(inHome[0]); i++) {
    NSString *path = [home stringByAppendingPathComponent:inHome[i]];

    if (isFolder(path)) {
      [paths addObject:path];
    }
  }
  return paths;
}
