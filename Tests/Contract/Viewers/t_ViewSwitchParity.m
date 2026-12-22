/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ViewSwitchParity.m - a window that turns spatial keeps what was selected
 * in it (S-VIEW-304). */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: view switch parity")
    NSString *root, *folder;
    NSNumber *w;
    NSArray *showing;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"viewswitch");
    folder = VMkdir(root, @"F");
    VTouch(folder, @"one.txt");
    VTouch(folder, @"two.txt");
    VTouch(folder, @"three.txt");

    w = VOpen(client, folder, YES);
    VFocus(client, w);
    [client.app selectItems: [NSArray arrayWithObject: @"two.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VMenu(client, @"View > Hide Toolbar"), "the window turns into a spatial one")
    showing = VViewersShowing(client, folder);
    w = [showing lastObject];
    PASS([showing count] == 1 && VFlag(client, w, WTPWindowSpatial),
         "one spatial window shows the folder")
    WTP_PASS_FIXED(VPOLL(3.0, VSelected(client, w, @"two.txt")) &&
                   !VSelected(client, w, @"one.txt"), "S-VIEW-304",
                   "S-VIEW-304 the spatial window keeps the selection");

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: view switch parity")

  [pool release];
  return 0;
}
