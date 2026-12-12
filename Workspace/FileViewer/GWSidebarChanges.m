/*
 * GWSidebarChanges.m - which file operations change what the sidebar lists.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSidebarChanges.h"

/* path itself, or a folder that holds it. */
static BOOL isAtOrAbove(NSString *path, NSString *listed)
{
  return [listed isEqualToString:path] ||
         [listed hasPrefix:[path isEqualToString:@"/"] ? path
                                                       : [path stringByAppendingString:@"/"]];
}

BOOL GWSidebarChangeAffects(NSDictionary *opinfo, NSArray *shownPaths, NSArray *mountRoots)
{
  NSString *operation = [opinfo objectForKey:@"operation"];
  NSArray *files = [opinfo objectForKey:@"files"];
  NSArray *folders;
  NSMutableSet *holders;
  NSUInteger i, j;

  if ([operation isEqualToString:@"MountOperation"] ||
      [operation isEqualToString:@"UnmountOperation"]) {
    return YES;
  }

  /* Where a listed item can appear or vanish: beside one already listed
   * (a new Music folder in the home folder) and in a mount root. */
  holders = [NSMutableSet setWithArray:mountRoots];
  for (i = 0; i < [shownPaths count]; i++) {
    [holders addObject:[[shownPaths objectAtIndex:i] stringByDeletingLastPathComponent]];
  }

  folders = [NSArray arrayWithObjects:[opinfo objectForKey:@"source"],
                                      [opinfo objectForKey:@"destination"], nil];
  for (i = 0; i < [folders count]; i++) {
    NSString *folder = [folders objectAtIndex:i];

    if ([holders containsObject:folder]) {
      return YES;
    }
    for (j = 0; j < [files count]; j++) {
      NSString *path = [folder stringByAppendingPathComponent:[files objectAtIndex:j]];
      NSUInteger k;

      for (k = 0; k < [shownPaths count]; k++) {
        if (isAtOrAbove(path, [shownPaths objectAtIndex:k])) {
          return YES;
        }
      }
    }
  }
  return NO;
}
