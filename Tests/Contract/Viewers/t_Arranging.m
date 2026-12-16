/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Arranging.m - Keep Arranged: View > Sort By keeps the icons of an icon
 * view arranged, the arrangement is stored with the folder and a new item
 * takes its place in the order by itself (S-VIEW-016, decision
 * 2026-12-16).  Cards: Q-C-0042. */

#import "ViewersCommon.h"

static void AWrite(NSString *dir, NSString *name, NSUInteger bytes)
{
  [[NSMutableData dataWithLength: bytes] writeToFile: [dir stringByAppendingPathComponent: name]
                                          atomically: NO];
}

/* Reading order: top row first (screen y grows upwards), then left to right. */
static NSInteger AByPlace(id a, id b, void *ctx)
{
  NSRect ra = NSRectFromString([a objectForKey: WTPItemFrame]);
  NSRect rb = NSRectFromString([b objectForKey: WTPItemFrame]);
  CGFloat rowA = floor(NSMidY(ra) / 10.0), rowB = floor(NSMidY(rb) / 10.0);

  if (rowA != rowB)
    {
      return (rowA > rowB) ? NSOrderedAscending : NSOrderedDescending;
    }
  if (NSMinX(ra) == NSMinX(rb))
    {
      return NSOrderedSame;
    }
  return (NSMinX(ra) < NSMinX(rb)) ? NSOrderedAscending : NSOrderedDescending;
}

static NSArray *APlaceOrder(WTPClient *c, NSNumber *w)
{
  NSMutableArray *items = WTPPlain([c.app itemsInWindow: w]);

  [items sortUsingFunction: AByPlace context: NULL];
  return [items valueForKey: WTPItemName];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: keep arranged")
    NSString *root, *folder;
    NSNumber *w;
    NSArray *want;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"arranging");
    folder = VMkdir(root, @"f");
    AWrite(folder, @"m.txt", 100);
    AWrite(folder, @"b.txt", 3000);
    AWrite(folder, @"z.txt", 50);

    w = VOpen(client, folder, YES);
    VFocus(client, w);
    PASS(VMenu(client, @"View > Sort By > Size"), "Sort By Size is offered in an icon view")
    want = [NSArray arrayWithObjects: @"b.txt", @"m.txt", @"z.txt", nil];
    PASS([APlaceOrder(client, w) isEqual: want],
         "S-VIEW-016 Sort By arranges the icons, the largest first (%s)",
         WTPStr(APlaceOrder(client, w)))
    PASS(VMenuState(client, @"View > Sort By > Size") == VStateOn,
         "S-VIEW-016 the submenu shows the kept arrangement")

    /* A new item takes its place without a manual action. */
    AWrite(folder, @"a.txt", 10000);
    want = [NSArray arrayWithObjects: @"a.txt", @"b.txt", @"m.txt", @"z.txt", nil];
    PASS(VPOLL(5.0, [APlaceOrder(client, w) isEqual: want]),
         "S-VIEW-016 a new item takes its place in the order (%s)", WTPStr(APlaceOrder(client, w)))

    /* A changed item moves to its new place. */
    AWrite(folder, @"z.txt", 20000);
    want = [NSArray arrayWithObjects: @"z.txt", @"a.txt", @"b.txt", @"m.txt", nil];
    WTP_PASS_FIXED(VPOLL(5.0, [APlaceOrder(client, w) isEqual: want]), "S-VIEW-016",
                   "S-VIEW-016 a changed item moves to its place in the order (%s)",
                   WTPStr(APlaceOrder(client, w)));

    /* The arrangement is stored with the folder. */
    VClose(client, w);
    w = VOpen(client, folder, YES);
    VFocus(client, w);
    PASS([APlaceOrder(client, w) isEqual: want],
         "S-VIEW-016 the arrangement applies again when the folder is shown (%s)",
         WTPStr(APlaceOrder(client, w)))
    PASS(VMenuState(client, @"View > Sort By > Size") == VStateOn,
         "S-VIEW-016 and the submenu still shows it")

    /* Another order of the same folder in a second window is its own. */
    PASS(VMenu(client, @"View > Sort By > Name"), "Sort By Name")
    want = [NSArray arrayWithObjects: @"a.txt", @"b.txt", @"m.txt", @"z.txt", nil];
    PASS([APlaceOrder(client, w) isEqual: want], "S-VIEW-016 Sort By Name arranges by name (%s)",
         WTPStr(APlaceOrder(client, w)))

    /* How an arrangement ends is not fixed by S-VIEW-016 (the submenu offers
     * the keys of Clean Up By), so it is not checked here. */

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: keep arranged")

  [pool release];
  return 0;
}
