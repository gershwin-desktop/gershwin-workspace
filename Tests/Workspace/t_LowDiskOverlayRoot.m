/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A root that is an overlay or union over read-only layers has no room of
 * its own to run low on: it is told by the type the mount table gives "/". */

#import <AppKit/AppKit.h>
#import "Testing.h"

#include "../../Workspace/LowDiskWarn.m"
#import "FSNMountTable.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *table = [NSString stringWithContentsOfFile: @"/proc/self/mounts"
                                              encoding: NSUTF8StringEncoding
                                                 error: NULL];

  PASS(FSIsOverlayFSType(@"overlay") && FSIsOverlayFSType(@"fuse.unionfs")
       && FSIsOverlayFSType(@"aufs"), "overlay and union types are overlays");
  PASS(FSIsOverlayFSType(@"ext4") == NO && FSIsOverlayFSType(@"squashfs") == NO,
       "disk file systems are not");

  /* Only Linux has a table file to read the expected answer from. */
  if (table != nil)
    {
      NSString *rootType = nil;

      for (NSDictionary *entry in FSNMountEntriesInTable(table))
        {
          if ([[entry objectForKey: @"mountPoint"] isEqual: @"/"])
            {
              rootType = [entry objectForKey: @"fsType"];
              break;
            }
        }
      /* In a chroot the table may not list "/" at all. */
      PASS(FSIsOverlayRoot() == (rootType != nil && FSIsOverlayFSType(rootType)),
           "the root counts as an overlay exactly when its type is one");
    }

  [arp release];
  return 0;
}
