/*
 * GWSidebarVolumes.m - the disks the sidebar lists under Volumes.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSidebarVolumes.h"
#import "FSNode.h"
#import <sys/stat.h>
#import <sys/types.h>

#ifdef _WIN32
/* MinGW has no lstat(); plain stat() is what we want there anyway. */
#define lstat stat
/* GNUstep's -fileSystemRepresentation returns UTF-16 on Windows, but lstat
 * takes a narrow string. */
#define GW_FSREP(path) [(path) UTF8String]
#else
#define GW_FSREP(path) [(path) fileSystemRepresentation]
#endif

static NSComparisonResult compareVolumeNames(id a, id b, void *names)
{
  NSDictionary *byPath = (NSDictionary *)names;

  return [[byPath objectForKey:a] caseInsensitiveCompare:[byPath objectForKey:b]];
}

NSArray *GWSidebarVolumePaths(NSArray *mountRoots, NSSet *excluded)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  NSMutableArray *mounted = [NSMutableArray array];

  for (NSString *root in mountRoots) {
    struct stat rootSt;

    if (lstat(GW_FSREP(root), &rootSt) != 0 || !S_ISDIR(rootSt.st_mode)) {
      continue;
    }
    for (NSString *name in [fm contentsOfDirectoryAtPath:root error:NULL]) {
      NSString *path = [root stringByAppendingPathComponent:name];
      struct stat st;

      if ([name hasPrefix:@"."] || [names objectForKey:path] != nil ||
          [excluded containsObject:path]) {
        continue;
      }
      /* On the same device as its root nothing is mounted there: it is a
       * stub folder left by a disk that went away. */
      if (lstat(GW_FSREP(path), &st) != 0 || !S_ISDIR(st.st_mode) || st.st_dev == rootSt.st_dev) {
        continue;
      }
      /* The disk's name, as the Desktop shows it, not its folder's. */
      [names setObject:[[FSNode nodeWithPath:path] name] forKey:path];
      [mounted addObject:path];
    }
  }
  [mounted sortUsingFunction:compareVolumeNames context:names];
  /* The disk the system runs from comes first, as it does on the Desktop. */
  [mounted insertObject:@"/" atIndex:0];
  return mounted;
}
