/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInsideMenu.m - File > Look Inside and File > Close Window as the old
 * application answers them in a folder window (S-LOOK-011): the menu item is
 * always on offer, and with nothing selected it shows the folder itself in
 * the panel; choosing it again closes the panel.  The toolbar's button, by
 * contrast, still needs a selection (Q-C-0122). */

#import "ViewersCommon.h"

/* The windows that are neither viewers, the desktop, the dock nor panels:
 * the Look Inside window is one of them. */
static NSArray *OtherWindows(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindOther]
          && [[w objectForKey: WTPWindowVisible] boolValue])
        {
          [r addObject: [NSString stringWithString: [w objectForKey: WTPWindowTitle]]];
        }
    }
  return r;
}

static BOOL ToolbarEnabled(WTPClient *c, NSNumber *w, NSString *label)
{
  NSArray *items = [c.app toolbarItemsInWindow: w];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];

      if ([[item objectForKey: WTPToolbarLabel] isEqual: label])
        {
          return [[item objectForKey: WTPToolbarEnabled] boolValue];
        }
    }
  return NO;
}

/* Chooses File > Look Inside and answers the titles of the windows it leaves
 * open besides the folder windows. */
static NSArray *LookInside(WTPClient *c)
{
  VMenu(c, @"File > Look Inside");
  [NSThread sleepForTimeInterval: 1.0];
  [c waitUntilIdle: 20.0];
  return OtherWindows(c);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: File > Look Inside with nothing selected")
    NSString *root, *d;
    NSNumber *w;
    NSArray *shown;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"lookmenu");
    d = VMkdir(root, @"d");
    VTouch(d, @"a.txt");

    /* A browsing window. */
    w = VOpen(client, d, YES);
    VFocus(client, w);
    PASS(VMenuEnabled(client, @"File > Look Inside"),
         "S-LOOK-011 Look Inside is on offer in a browsing window with nothing selected")
    PASS(!ToolbarEnabled(client, w, @"Look Inside"),
         "Q-C-0122 while the toolbar's button waits for a selection")
    PASS(VMenuEnabled(client, @"File > Close Window"), "Close Window is on offer")
    shown = LookInside(client);
    PASS([shown containsObject: @"d"],
         "S-LOOK-011 it opens the panel on the folder itself (%s)", WTPStr([shown description]))
    shown = LookInside(client);
    PASS(![shown containsObject: @"d"], "and choosing it again closes the panel")
    VClose(client, w);

    /* A spatial window. */
    w = VOpenSpatial(client, d);
    VFocus(client, w);
    PASS(VMenuEnabled(client, @"File > Look Inside"),
         "S-LOOK-011 Look Inside is on offer in a spatial window with nothing selected")
    shown = LookInside(client);
    PASS([shown containsObject: @"d"], "and opens the panel on the folder itself (%s)",
         WTPStr([shown description]))
    shown = LookInside(client);
    PASS(![shown containsObject: @"d"], "and closes it again")
    VClose(client, w);

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: File > Look Inside with nothing selected")

  [pool release];
  return 0;
}
