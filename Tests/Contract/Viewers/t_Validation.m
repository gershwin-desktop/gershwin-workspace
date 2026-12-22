/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Validation.m - what the menus offer follows the folder and the
 * selection, also when the folder's permissions change under an open
 * window. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: menu validation")
    NSString *root, *d, *sub;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"validation");
    d = VMkdir(root, @"d");
    sub = VMkdir(root, @"target");
    VTouch(d, @"plain.txt");
    symlink([sub fileSystemRepresentation],
            [[d stringByAppendingPathComponent: @"link"] fileSystemRepresentation]);

    w = VOpen(client, d, YES);
    VFocus(client, w);
    PASS(VPOLL(5.0, VMenuEnabled(client, @"File > New Folder")),
         "New Folder is offered in a writable folder")
    PASS(!VMenuEnabled(client, @"File > Show Original"),
         "no original to show with nothing selected")
    [client.app selectItems: [NSArray arrayWithObject: @"link"] inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, VMenuEnabled(client, @"File > Show Original")),
         "a link has an original to show")
    [client.app selectItems: [NSArray arrayWithObject: @"plain.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, !VMenuEnabled(client, @"File > Show Original")),
         "a plain file has none")

    chmod([d fileSystemRepresentation], 0555);
    WTP_PASS_FIXED(VPOLL(10.0, !VMenuEnabled(client, @"File > New Folder")), "S-CORE-038",
                   "New Folder is withdrawn once the folder is read-only");
    chmod([d fileSystemRepresentation], 0755);
    PASS(VPOLL(10.0, VMenuEnabled(client, @"File > New Folder")),
         "and offered again once it can be written")
    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: menu validation")

  [pool release];
  return 0;
}
