/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderInfoState.m - folder state that comes from or goes to other
 * systems besides the bwsp and vstl records: the window rectangle of a
 * folder's own Finder information, which opens a folder without records
 * there and is never written (S-VIEW-325).  Black box: stores are seeded and parsed with the DSStore
 * library, the application is driven through WTP. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"
#include <sys/xattr.h>

static WTPClient *client;

static NSData *finderInfo(NSString *path)
{
  char buf[64];
  ssize_t n = getxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", buf, sizeof buf);

  return n > 0 ? [NSData dataWithBytes: buf length: n] : nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("S-VIEW-325 a folder's Finder information places its window")
    NSString *root, *folder;
    NSNumber *win = nil;
    NSDictionary *w;
    NSRect frame;
    NSData *seeded;
    unsigned char raw[32] = { 0 };

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"folderinfo");
    folder = [root stringByAppendingPathComponent: @"placed"];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    MSWriteFile(folder, @"a.txt", @"x");
    /* frRect top 100, left 50, bottom 400, right 650 (y down); frView list. */
    raw[1] = 100; raw[3] = 50; raw[4] = 0x01; raw[5] = 0x90; raw[6] = 0x02; raw[7] = 0x8a;
    raw[15] = 1;
    seeded = [NSData dataWithBytes: raw length: 32];
    if (setxattr([folder fileSystemRepresentation], "user.com.apple.FinderInfo", raw, 32, 0) != 0)
      {
        SKIP("the file system keeps no extended attributes")
      }
    MSOpen(client, folder, YES, &win);
    /* The old application may answer before its window is up. */
    MS_POLL(win != nil && [MSPlain([client windowNumbered: win]) objectForKey: WTPWindowFrame] != nil,
            10.0);
    w = win != nil ? MSPlain([client windowNumbered: win]) : nil;
    frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
    /* The content rectangle is 50, 100 to 650, 400 from the top of the
     * 600 point screen; the old application reports no content rectangle,
     * its frame shares the left, bottom and width with it. */
    PASS(fabs(frame.origin.x - 50) <= 2 && fabs(frame.origin.y - 200) <= 2
         && fabs(frame.size.width - 600) <= 2,
         "S-VIEW-325 a folder without records opens where its Finder information says (%s)",
         WTPStr([w objectForKey: WTPWindowFrame]))
    PASS([[w objectForKey: WTPWindowViewType] isEqual: WTPViewTypeIcon],
         "S-VIEW-325 its view code chooses no view (%s)", WTPStr([w objectForKey: WTPWindowViewType]))
    if (win != nil)
      {
        [client.app closeWindow: win];
        [client waitUntilIdle: 30.0];
      }
    sleep(1);
    PASS([finderInfo(folder) isEqual: seeded],
         "S-VIEW-325 closing the window leaves the Finder information as it was")
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-VIEW-325 a folder's Finder information places its window")

  [pool release];
  return 0;
}
