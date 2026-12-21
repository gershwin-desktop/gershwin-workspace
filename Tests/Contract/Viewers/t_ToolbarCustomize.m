/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ToolbarCustomize.m - View > Customize Toolbar... and the default set of
 * the toolbar (S-VIEW-309).  Cards: Q-C-0128, Q-C-0129.  The palette itself
 * (dragging items) is not reachable over WTP; its result, stored under
 * "NSToolbar Config GWBrowsingViewerToolbar" with the item identifiers of
 * GWViewerToolbarModel, is covered by the unit test of the rewrite. */

#import "ViewersCommon.h"

static NSString *const Customize = @"View > Customize Toolbar...";

/* The size of the control with that label, or NSZeroSize. */
static NSSize TSize(WTPClient *c, NSNumber *w, NSString *label)
{
  NSDictionary *item;

  for (item in WTPPlain([c.app toolbarItemsInWindow: w]))
    {
      if ([[item objectForKey: WTPToolbarLabel] isEqual: label])
        {
          return NSRectFromString(WTPPlain([item objectForKey: WTPToolbarFrame])).size;
        }
    }
  return NSZeroSize;
}

/* The left edge of the control with that label, or -1. */
static CGFloat TLeft(WTPClient *c, NSNumber *w, NSString *label)
{
  NSDictionary *item;

  for (item in WTPPlain([c.app toolbarItemsInWindow: w]))
    {
      if ([[item objectForKey: WTPToolbarLabel] isEqual: label])
        {
          return NSMinX(NSRectFromString(WTPPlain([item objectForKey: WTPToolbarFrame])));
        }
    }
  return -1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: customize the toolbar")
    NSString *root, *d;
    NSNumber *w;
    NSArray *labels;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"tbcustom");
    d = VMkdir(root, @"d");
    VTouch(d, @"a.txt");
    w = VOpen(client, d, YES);
    VFocus(client, w);

    /* Q-C-0128: the default set, left to right (the old application lists
     * the second segment of Back/Forward and the spaces under no label). */
    PASS(TLeft(client, w, @"Back") >= 0 && TLeft(client, w, @"Back") < TLeft(client, w, @"View")
             && TLeft(client, w, @"View") < TLeft(client, w, @"Look Inside")
             && TLeft(client, w, @"Look Inside") < TLeft(client, w, @"Action")
             && TLeft(client, w, @"Action") < TLeft(client, w, @"Search"),
         "Q-C-0128 the default set is Back, view, Look Inside, Action, Search, left to right (%s)",
         WTPStr([client.app toolbarItemsInWindow: w]))

    /* The pictures of the buttons are the same size in both applications. */
    PASS(TSize(client, w, @"Look Inside").width == 57 && TSize(client, w, @"Look Inside").height == 22 &&
             TSize(client, w, @"Action").width == 57 && TSize(client, w, @"Action").height == 22 &&
             TSize(client, w, @"Back").height == 22,
         "Q-C-0128 Look Inside and Action are 57 by 22 points, Back 22 high")

    /* The item is there, and dimmed or not by what the front window has. */
    PASS(VMenuEnabled(client, Customize),
         "View > Customize Toolbar... is enabled with a toolbar in front")
    PASS(VMenu(client, @"View > Hide Toolbar"), "the toolbar is hidden")
    PASS(VPOLL(5.0, !VMenuEnabled(client, Customize)), "and the item is dimmed while it is hidden")

    /* Hiding the toolbar turns the window into a spatial one, which opens
     * where the folder's record puts it, not where the browsing window was
     * (S-VIEW-304): a folder with no record gets the default size of a
     * spatial window, 516 by 322 points with its title bar. */
    {
      NSArray *showing = VViewersShowing(client, d);
      NSNumber *spatial = [showing lastObject];
      NSRect frame = VFrame(client, spatial);

      PASS([showing count] == 1 && VFlag(client, spatial, WTPWindowSpatial),
           "Hide Toolbar leaves one spatial window of the folder (%lu)", (unsigned long)[showing count])
      PASS(fabs(frame.size.width - 516) <= 2 && fabs(frame.size.height - 322) <= 2,
           "and it has the default size of a spatial window (%s)", WTPStr(NSStringFromRect(frame)))
      PASS(VMenuEnabled(client, @"View > Show Toolbar") && !VMenuEnabled(client, @"View > Show Sidebar")
               && VMenuState(client, @"View > Show Sidebar") == VStateOn
               && VMenuState(client, @"View > Show Path Bar") == VStateOn,
           "the menu offers Show Toolbar; the Sidebar item waits, still marked, and the path bar mark stays")

      PASS(VMenu(client, @"View > Show Toolbar"), "the toolbar is shown again")
      showing = VViewersShowing(client, d);
      w = [showing lastObject];
      PASS([showing count] == 1 && !VFlag(client, w, WTPWindowSpatial) && VFlag(client, w, WTPWindowToolbar),
           "Show Toolbar leaves one browsing window with a toolbar (%lu)", (unsigned long)[showing count])
    }
    PASS(VPOLL(5.0, VMenuEnabled(client, Customize)), "and the item is enabled again")

    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: customize the toolbar")

  [pool release];
  return 0;
}
