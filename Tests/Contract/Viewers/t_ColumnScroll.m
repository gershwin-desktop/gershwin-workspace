/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ColumnScroll.m - each column of a column view scrolls on its own.  A
 * folder at the bottom of a long column, selected with real keys, shows
 * its contents at the top of the next column, not scrolled out of sight
 * along with the long column.  Cards: S-VIEW-202, S-VIEW-203, S-VIEW-216. */

#import "ViewersCommon.h"
#import "../DragSupport.h"

static WTPClient *client;

static void Key(NSString *key)
{
  DGXdo([NSString stringWithFormat: @"key %@", key]);
  [client waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 0.6];
}

/* The paths a window has selected, by last component. */
static NSString *Selection(NSNumber *w)
{
  NSArray *paths = [VWin(client, w) objectForKey: WTPWindowSelectedPaths];
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      [names addObject: [[paths objectAtIndex: i] lastPathComponent]];
    }
  return [names componentsJoinedByString: @","];
}

/* Whether every item of the window's last listing column is reported shown
 * and lies inside the window's content, and the names are those wanted. */
static BOOL ItemsShown(NSNumber *w, NSArray *wanted, NSString **why)
{
  NSArray *items = WTPPlain([client.app itemsInWindow: w]);
  NSRect content = VContent(client, w);
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;
  BOOL ok = YES;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];
      NSRect r = NSRectFromString([it objectForKey: WTPItemFrame]);

      [names addObject: [it objectForKey: WTPItemName]];
      if (![[it objectForKey: WTPItemVisible] boolValue]
          || !NSContainsRect(content, r))
        {
          ok = NO;
        }
    }
  *why = [NSString stringWithFormat: @"%@ in %@", items, NSStringFromRect(content)];
  return ok && [[NSSet setWithArray: names] isEqual: [NSSet setWithArray: wanted]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Viewers: columns scroll on their own")
    NSString *root, *sub, *why = nil;
    NSNumber *w;
    NSArray *inside = [NSArray arrayWithObjects: @"deeper", @"inner.txt", nil];
    int i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"colscroll");
    for (i = 1; i <= 40; i++)
      {
        VTouch(root, [NSString stringWithFormat: @"item%02d.txt", i]);
      }
    /* Sorts after the files, so it is the last row of a column that has
     * to scroll to show it. */
    sub = VMkdir(root, @"zsub");
    VMkdir(sub, @"deeper");
    VTouch(sub, @"inner.txt");

    w = VOpen(client, root, YES);
    [client.app setFrame: @"{{0, 64}, {800, 420}}" ofWindow: w];
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    VFocus(client, w);
    [client.app selectItems: [NSArray arrayWithObject: @"zsub"] inWindow: w];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.6];
    PASS(VPOLL(5.0, ItemsShown(w, inside, &why)),
         "S-VIEW-202 a folder selected at the bottom of a long column shows its items "
         "in the next column (%s)", WTPStr(why))

    /* Into the folder, down, right on a file, and back up with Left: the
     * folder is selected again and its column shows its items again. */
    Key(@"Right");
    Key(@"Down");
    Key(@"Right");
    Key(@"Left");
    Key(@"Left");
    PASS(VPOLL(5.0, [Selection(w) isEqual: @"zsub"]),
         "S-VIEW-216 Right, Down, Right, Left, Left selects the folder again (%s)",
         WTPStr(Selection(w)))
    PASS(VPOLL(5.0, ItemsShown(w, inside, &why)),
         "S-VIEW-202 the column after it shows the folder's items, scrolled to "
         "their top (%s)", WTPStr(why))

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: columns scroll on their own")

  [pool release];
  return 0;
}
