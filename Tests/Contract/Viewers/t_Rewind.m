/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Rewind.m - the Go menu's Rewind items and the Rewind window, on
 * snapshots faked as a plain .zfs/snapshot folder (S-VIEW-350, S-VIEW-352,
 * S-VIEW-353, S-VIEW-355).  Cards: Q-B-0096, Q-C-0063. */

#import "ViewersCommon.h"

static NSArray *RGoTitles(WTPClient *c)
{
  return [WTPPlain([c.app menuItemsUnder: @"Go"]) valueForKey: WTPMenuTitle];
}

/* The number of the window titled title, or nil. */
static NSNumber *RWindowTitled(WTPClient *c, NSString *title)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowTitle] isEqual: title] && [[w objectForKey: WTPWindowVisible] boolValue])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: Rewind")
    NSString *root, *plain, *dataset, *folder, *snapshot;
    NSNumber *w, *panel, *shown;
    NSArray *titles;
    NSUInteger connect;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"rewind");
    plain = VMkdir(root, @"plain");
    dataset = VMkdir(root, @"ds");
    folder = VMkdir(dataset, @"f");
    VTouch(folder, @"now.txt");
    snapshot = VMkdir(dataset, @".zfs/snapshot/rewind-20261201-120000/f");
    VTouch(snapshot, @"then.txt");

    w = VOpen(client, plain, YES);
    VFocus(client, w);
    titles = RGoTitles(client);
    PASS(![titles containsObject: @"Rewind..."] && ![titles containsObject: @"Rewind Schedule..."],
         "S-VIEW-352 no Rewind item for a folder without snapshots (%s)", WTPStr(titles))
    VClose(client, w);

    w = VOpen(client, folder, YES);
    VFocus(client, w);
    titles = RGoTitles(client);
    connect = [titles indexOfObject: @"Connect to Server..."];
    PASS(connect != NSNotFound && [titles indexOfObject: @"Rewind..."] > connect
         && [[titles lastObject] isEqual: @"Rewind..."],
         "S-VIEW-352 Rewind... ends the Go menu, after Connect to Server... (%s)",
         WTPStr(titles))
    PASS(VMenuEnabled(client, @"Go > Rewind...")
         && [[[client menuItem: @"Go > Rewind..."] objectForKey: WTPMenuKey] length] == 0,
         "S-VIEW-352 it is enabled and has no key equivalent")
    PASS(![titles containsObject: @"Rewind Schedule..."],
         "S-VIEW-352 no schedule without the snapshot job and a home dataset")

    PASS(VMenu(client, @"Go > Rewind..."), "Rewind... is performed")
    PASS(VPOLL(10.0, (panel = RWindowTitled(client, @"Rewind")) != nil),
         "S-VIEW-353 the Rewind window shows")
    [NSThread sleepForTimeInterval: 1.0];
    [client waitUntilIdle: 20.0];
    [client.app pressButton: @"Show Snapshot" inWindow: panel];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(10.0, [VViewersShowing(client, snapshot) count] > 0),
         "S-VIEW-355 Show Snapshot opens a window on the newest snapshot's copy")
    shown = [VViewersShowing(client, snapshot) lastObject];
    if (shown != nil)
      {
        VFocus(client, shown);
        titles = RGoTitles(client);
        PASS(![titles containsObject: @"Rewind..."],
             "S-VIEW-350 a snapshot has no snapshots of its own (%s)", WTPStr(titles))
      }
    VCloseAllUnder(client, root);
    if (RWindowTitled(client, @"Rewind") != nil)
      {
        [client.app closeWindow: RWindowTitled(client, @"Rewind")];
        [client waitUntilIdle: 20.0];
      }
    VRemove(root);
  END_SET("Viewers: Rewind")

  [pool release];
  return 0;
}
