/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderLook.m - the look of a browsing window as the old application
 * shows it (T-040): the standard folders the sidebar lists (S-VIEW-345). */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: folder window look")
    NSString *home;
    NSArray *all;
    NSUInteger i;
    BOOL ok;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* S-VIEW-345: the standard folders the sidebar lists exist; the
     * suites start each application on an emptied home folder. */
    home = NSHomeDirectory();
    ok = YES;
    all = [NSArray arrayWithObjects: @"Applications", @"Documents", @"Downloads", @"Music",
                                     @"Pictures", @"Public", @"Templates", @"Videos", nil];
    for (i = 0; i < [all count]; i++)
      {
        BOOL folder = NO;

        ok = ok && [[NSFileManager defaultManager]
                       fileExistsAtPath: [home stringByAppendingPathComponent: [all objectAtIndex: i]]
                            isDirectory: &folder] && folder;
      }
    PASS(ok, "S-VIEW-345 the home folder has the standard folders the sidebar lists")
  END_SET("Viewers: folder window look")

  [pool release];
  return 0;
}
