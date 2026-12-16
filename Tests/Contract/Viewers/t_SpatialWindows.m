/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SpatialWindows.m - spatial windows: no chrome, placement before they
 * appear, closing and reusing them.  Cards: Q-C-0078, Q-C-0073, Q-C-0079,
 * Q-C-0080. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: spatial windows")
    NSString *root, *d, *e;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"spatial");
    d = VMkdir(root, @"d");
    e = VMkdir(root, @"e");
    VTouch(d, @"a.txt");
    VTouch(e, @"a.txt");

    /* Q-C-0078 */
    w = VOpenSpatial(client, d);
    PASS(w != nil && VFlag(client, w, WTPWindowSpatial), "Q-C-0078 the folder opens in a spatial window")
    PASS(!VFlag(client, w, WTPWindowToolbar) && !VFlag(client, w, WTPWindowSidebar),
         "Q-C-0078 it has no toolbar or sidebar (%d %d)", VFlag(client, w, WTPWindowToolbar),
         VFlag(client, w, WTPWindowSidebar))
    PASS(!VFlag(client, w, WTPWindowPathBar), "Q-C-0078 it has no path bar")
    PASS(VFlag(client, w, WTPWindowStatusBar), "Q-C-0078 it shows the count line")

    /* Q-C-0079: closing a spatial window works and leaves the application
     * answering; Q-C-0080: the folder can be shown again and the window
     * handles being key. */
    VClose(client, w);
    PASS(VViewersShowing(client, d).count == 0, "Q-C-0079 the spatial window closes")
    PASS([client.app wtpVersion] == 1, "Q-C-0079 the application still answers after the close")
    w = VOpenSpatial(client, d);
    PASS(w != nil && VFlag(client, w, WTPWindowSpatial), "Q-C-0080 the folder opens spatially again")
    VFocus(client, w);
    PASS(VFlag(client, w, WTPWindowKey) && VFlag(client, w, WTPWindowMain),
         "Q-C-0080 the reopened window becomes key and main")
    VClose(client, w);

    /* Q-C-0073: a folder with no stored place appears where it stays. */
    {
      NSDictionary *a = [client.app openFolder: e newBrowser: YES];
      NSNumber *n = [a objectForKey: WTPKeyWindow];
      NSString *first = VProp(client, n, WTPWindowFrame);

      [client waitUntilIdle: 20.0];
      PASS(first != nil && [first isEqual: VProp(client, n, WTPWindowFrame)],
           "Q-C-0073 the window frame is final when it first appears (%s -> %s)", WTPStr(first),
           WTPStr(VProp(client, n, WTPWindowFrame)))
      VClose(client, n);
    }

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: spatial windows")

  [pool release];
  return 0;
}
