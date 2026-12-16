/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Keyboard.m - typing in a folder window selects items whichever part
 * has the focus.  Cards: Q-C-0091, Q-C-0131, Q-C-0108. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: keyboard")
    NSString *root, *d;
    NSNumber *w;
    NSArray *names = [NSArray arrayWithObjects: @"alpha.txt", @"beta.txt", @"gamma.txt", nil];
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"keys");
    d = VMkdir(root, @"d");
    for (i = 0; i < [names count]; i++)
      {
        VTouch(d, [names objectAtIndex: i]);
      }

    /* Q-C-0091 / Q-C-0131: a window that was just opened has not been
     * clicked, yet typing reaches its items. */
    w = VOpen(client, d, YES);
    PASS(VFlag(client, w, WTPWindowKey), "Q-C-0091 the new browsing window is the key window")
    [client.app typeKeys: @"g" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, VSelected(client, w, @"gamma.txt")),
         "Q-C-0091 typing a letter in a new window selects the matching item")
    PASS(!VSelected(client, w, @"alpha.txt") && !VSelected(client, w, @"beta.txt"),
         "Q-C-0131 and only that item")
    /* Command shortcuts stay with the window and its menu. */
    VFocus(client, w);
    [client.app typeKeys: @"{cmd+a}" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, VSelected(client, w, @"alpha.txt") && VSelected(client, w, @"beta.txt")
                        && VSelected(client, w, @"gamma.txt")),
         "Q-C-0131 Command+A is the window's Select All, not typed text")

    /* The same in the list view. */
    VMenu(client, @"View > as List");
    VFocus(client, w);
    [client.app typeKeys: @"a" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, VSelected(client, w, @"alpha.txt") && !VSelected(client, w, @"gamma.txt")),
         "Q-C-0131 typing selects in the list view as well")
    VClose(client, w);

    /* Q-C-0108: in the carousel view the keyboard goes to the list under
     * it and the carousel follows the selection. */
    w = VOpen(client, d, YES);
    {
      NSDictionary *a = [client.app setViewType: WTPViewTypeFlow ofWindow: w];

      [client waitUntilIdle: 20.0];
      PASS([WTPClient succeeded: a], "Q-C-0108 the flow view can be chosen (%s)", WTPStr(a))
      if (![WTPClient succeeded: a])
        {
          SKIP("the flow view cannot be chosen, nothing more to check")
        }
      VFocus(client, w);
      [client.app typeKeys: @"g" inWindow: w];
      [client waitUntilIdle: 20.0];
      PASS(VPOLL(5.0, VSelected(client, w, @"gamma.txt")),
           "Q-C-0108 typing in the flow view selects through the list below it")
      [client.app typeKeys: @"{up}" inWindow: w];
      [client waitUntilIdle: 20.0];
      PASS(VPOLL(5.0, VSelected(client, w, @"beta.txt")),
           "Q-C-0108 the arrow keys move the selection of that list")
    }
    VClose(client, w);

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: keyboard")

  [pool release];
  return 0;
}
