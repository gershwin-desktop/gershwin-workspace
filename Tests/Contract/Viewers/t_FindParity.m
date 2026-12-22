/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FindParity.m - the window of a search lays out as the old application's
 * does: a few results never need a vertical scroller (S-SRCH-400, S-VIEW-343),
 * and the folder's own Find starts from File > Find. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: find parity")
    NSString *root;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"findparity");
    VTouch(root, @"file1.txt");
    VTouch(root, @"file2.txt");
    VTouch(root, @"other.txt");

    w = VOpen(client, root, YES);
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    VFocus(client, w);
    VMenu(client, @"File > Find");
    [client.app typeIntoSearchField: @"file" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(10.0, [[client itemNamesInWindow: w] count] == 2), "the search finds the two files")
    PASS([VProp(client, w, WTPWindowTitle) hasPrefix: @"Searching"], "the window is a search")
    PASS(!VFlag(client, w, WTPWindowHasVScroller),
         "S-VIEW-343 two results need no vertical scroller")

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: find parity")

  [pool release];
  return 0;
}
