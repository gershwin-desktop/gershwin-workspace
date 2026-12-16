/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Pointer.m - what the pointer and the toolbar do in a folder window:
 * the context menu of a right click, the toolbar's state and search field,
 * and the scroll position a folder is reopened with.  Cards: Q-C-0107,
 * Q-C-0109, Q-C-0092, Q-C-0122, Q-C-0125, Q-C-0094. */

#import "ViewersCommon.h"

static NSString *VTitles(NSArray *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [menu count]; i++)
    {
      [titles addObject: [NSString stringWithString:
                                     [[menu objectAtIndex: i] objectForKey: WTPMenuTitle]]];
    }
  return [titles description];
}

static BOOL VHasTitle(NSArray *menu, NSString *prefix)
{
  NSUInteger i;

  for (i = 0; i < [menu count]; i++)
    {
      if ([[[menu objectAtIndex: i] objectForKey: WTPMenuTitle] hasPrefix: prefix])
        {
          return YES;
        }
    }
  return NO;
}

/* The middle of an item, as a point string. */
static NSString *VCenter(WTPClient *c, NSNumber *w, NSString *name)
{
  NSRect r = NSRectFromString([[c itemNamed: name inWindow: w] objectForKey: WTPItemFrame]);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

/* A point in the window's empty space below and right of the items. */
static NSString *VEmptySpace(WTPClient *c, NSNumber *w)
{
  NSRect f = VFrame(c, w);

  return NSStringFromPoint(NSMakePoint(NSMaxX(f) - 30, NSMinY(f) + 50));
}

static BOOL VToolbarEnabled(WTPClient *c, NSNumber *w, NSString *label)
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

static NSUInteger VItemCount(WTPClient *c, NSNumber *w)
{
  return [[c.app itemsInWindow: w] count];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: context menu of a right click")
    NSString *root, *d;
    NSNumber *w;
    NSArray *menu;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"ptr");
    d = VMkdir(root, @"d");
    for (i = 0; i < 6; i++)
      {
        VTouch(d, [NSString stringWithFormat: @"f%u.txt", (unsigned)i]);
      }
    w = VOpen(client, d, YES);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];

    /* Q-C-0107: the click lands on empty space that a left click would
     * clear; the menu is the one of empty space, not the icons' menu. */
    [client.app selectItems: [NSArray arrayWithObject: @"f1.txt"] inWindow: w];
    PASS(VSelected(client, w, @"f1.txt"), "Q-C-0107 an icon is selected first")
    menu = [client.app contextMenuItemsAtPoint: VEmptySpace(client, w) inWindow: w];
    PASS(VHasTitle(menu, @"New Folder") && !VHasTitle(menu, @"Move to Trash"),
         "Q-C-0107 a right click on empty space gives the empty-space menu (%s)",
         WTPStr(VTitles(menu)))
    PASS(!VSelected(client, w, @"f1.txt"), "Q-C-0107 and clears the selection as a click there does")

    /* Q-C-0109: in the list view, a right click on an unselected row makes
     * that row the selection before the menu is built. */
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    [client.app selectItems: [NSArray arrayWithObject: @"f1.txt"] inWindow: w];
    menu = [client.app contextMenuItemsAtPoint: VCenter(client, w, @"f4.txt") inWindow: w];
    PASS(VSelected(client, w, @"f4.txt") && !VSelected(client, w, @"f1.txt"),
         "Q-C-0109 the right-clicked row is the selection, the other is not")
    PASS(VHasTitle(menu, @"Open") && VHasTitle(menu, @"Compress “f4.txt”"),
         "Q-C-0109 and the menu is about that row alone (%s)", WTPStr(VTitles(menu)))
    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: context menu of a right click")

  START_SET("Viewers: toolbar")
    NSString *root, *d;
    NSNumber *w;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"tb");
    d = VMkdir(root, @"d");
    for (i = 0; i < 6; i++)
      {
        VTouch(d, [NSString stringWithFormat: @"f%u.txt", (unsigned)i]);
      }
    VMkdir(d, @"sub");
    w = VOpen(client, d, YES);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS([[client.app toolbarItemsInWindow: w] count] > 0, "the window has a toolbar with items")

    /* Q-C-0122: every item, those with a view of their own included, is
     * enabled by the window's own validation: Look Inside needs a selection. */
    [client.app selectItems: [NSArray array] inWindow: w];
    PASS(VPOLL(5.0, !VToolbarEnabled(client, w, @"Look Inside")),
         "Q-C-0122 Look Inside is disabled with nothing selected")
    [client.app selectItems: [NSArray arrayWithObject: @"f2.txt"] inWindow: w];
    PASS(VPOLL(5.0, VToolbarEnabled(client, w, @"Look Inside")),
         "Q-C-0122 and enabled once something is selected")

    /* Q-C-0092: a change that arrives without an event in the window (a
     * menu command) revalidates the items as well. */
    [client.app selectItems: [NSArray array] inWindow: w];
    PASS(VMenu(client, @"Edit > Select All"), "Edit > Select All is performed")
    PASS(VPOLL(5.0, VToolbarEnabled(client, w, @"Look Inside")),
         "Q-C-0092 Look Inside is enabled after a selection made from the menu")

    /* Q-C-0125: the search follows the text of the field itself. */
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS([WTPClient succeeded: [client.app typeIntoSearchField: @"f" inWindow: w]],
         "text is typed into the search field")
    PASS(VPOLL(10.0, VItemCount(client, w) == 6), "Q-C-0125 typing f finds the six f files (%u)",
         (unsigned)VItemCount(client, w))
    [client.app typeIntoSearchField: @"f3" inWindow: w];
    PASS(VPOLL(10.0, VItemCount(client, w) == 1
                         && [client itemNamed: @"f3.txt" inWindow: w] != nil),
         "Q-C-0125 the longer text narrows the result to f3.txt (%s)",
         WTPStr([client itemNamesInWindow: w]))
    [client.app typeIntoSearchField: @"" inWindow: w];
    PASS(VPOLL(10.0, VItemCount(client, w) == 7), "Q-C-0125 clearing the field shows the folder again (%u)",
         (unsigned)VItemCount(client, w))
    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: toolbar")

  START_SET("Viewers: scroll position")
    NSString *root, *d;
    NSNumber *w;
    NSUInteger i;
    NSPoint before, after;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"scr");
    d = VMkdir(root, @"d");
    for (i = 0; i < 120; i++)
      {
        VTouch(d, [NSString stringWithFormat: @"file%03u.txt", (unsigned)i]);
      }
    w = VOpen(client, d, YES);
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];

    /* Q-C-0094: the position a folder was left at is restored, and not
     * dropped by the scroll to the top that opening ends with. */
    PASS([WTPClient succeeded: [client.app scrollWindow: w toOffset: @"{0, 400}"]],
         "the list is scrolled")
    [client waitUntilIdle: 20.0];
    before = NSPointFromString(VProp(client, w, WTPWindowScrollOffset));
    PASS(before.y > 300, "the list shows the part 400 points down (%s)", WTPStr(NSStringFromPoint(before)))
    VClose(client, w);
    usleep(500000);
    w = VOpen(client, d, YES);
    [client waitUntilIdle: 20.0];
    after = NSPointFromString(VProp(client, w, WTPWindowScrollOffset));
    WTP_PASS_FIXED(fabs(after.y - before.y) < 2.0, "Q-C-0094",
                   "a reopened folder shows the part it was left at (%s, was %s)",
                   WTPStr(NSStringFromPoint(after)), WTPStr(NSStringFromPoint(before)));
    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: scroll position")

  [pool release];
  return 0;
}
