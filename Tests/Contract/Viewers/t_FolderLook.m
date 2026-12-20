/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderLook.m - the look of a browsing window as the old application
 * shows it (T-040): the standard folders the sidebar lists (S-VIEW-345)
 * the default frame (S-VIEW-348), the toolbar (S-VIEW-347), the icon
 * grid (S-VIEW-001, S-VIEW-349), the list's cells and metrics (S-VIEW-105,
 * S-VIEW-118, S-VIEW-121, S-VIEW-127) and the column rows (S-VIEW-202). */

#import "ViewersCommon.h"

/* A difference of at most one point, for metrics measured on screen. */
static BOOL LNear(CGFloat got, CGFloat want)
{
  return fabs(got - want) <= 1.0;
}

static NSRect LRect(NSDictionary *d, NSString *key)
{
  return NSRectFromString(WTPPlain([d objectForKey: key]));
}

static NSDictionary *LWindowOfKind(WTPClient *c, NSString *kind)
{
  NSArray *all = WTPPlain([c.app windows]);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPWindowKind] isEqual: kind])
        {
          return [all objectAtIndex: i];
        }
    }
  return nil;
}

static NSDictionary *LToolbarItem(NSArray *items, NSString *label)
{
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPToolbarLabel] isEqual: label])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

static void LShow(WTPClient *c, NSNumber *w, NSString *viewType)
{
  [c.app setViewType: viewType ofWindow: w];
  [c waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: folder window look")
    NSString *root, *zero, *date, *home;
    NSNumber *w;
    NSDictionary *screen, *row, *cells, *back, *search, *view, *look, *action, *first, *second,
        *fifth;
    NSArray *tiles, *toolbar, *columns, *all;
    NSRect frame, r;
    CGFloat dockTop = 0;
    NSUInteger i;
    BOOL ok;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* S-VIEW-345: the standard folders the sidebar lists exist; the
     * suites start each application on an emptied home folder. */
    home = NSHomeDirectory();
    ok = YES;
    all = [NSArray arrayWithObjects: @"Applications", @"Documents", @"Downloads", @"Music",
                                     @"Pictures", @"Public", @"Templates", @"Videos", nil];
    for (i = 0; i < [all count]; i++)
      {
        BOOL folder = NO;

        ok = ok && [[NSFileManager defaultManager]
                       fileExistsAtPath: [home stringByAppendingPathComponent: [all objectAtIndex: i]]
                            isDirectory: &folder] && folder;
      }
    PASS(ok, "S-VIEW-345 the home folder has the standard folders the sidebar lists")

    root = VTempRoot(@"folderlook");
    zero = [root stringByAppendingPathComponent: @"zero.txt"];
    [[NSData data] writeToFile: zero atomically: NO];
    for (i = 1; i < 6; i++)
      {
        VTouch(root, [NSString stringWithFormat: @"item%lu", (unsigned long)i]);
      }

    /* S-VIEW-348: with no stored frame the window fills the work area.
     * Other viewers would make it cascade, so they close first. */
    all = WTPPlain([client.app windows]);
    for (i = 0; i < [all count]; i++)
      {
        if ([[[all objectAtIndex: i] objectForKey: WTPWindowKind] isEqual: WTPKindViewer])
          {
            [client.app closeWindow: [[all objectAtIndex: i] objectForKey: WTPWindowNumber]];
          }
      }
    [client waitUntilIdle: 20.0];
    w = VOpen(client, root, YES);
    PASS(w != nil, "the folder opens in a browsing window")
    frame = VFrame(client, w);
    screen = LWindowOfKind(client, WTPKindDesktop);
    tiles = WTPPlain([client.app dockTiles]);
    for (i = 0; i < [tiles count]; i++)
      {
        dockTop = MAX(dockTop, NSMaxY(LRect([tiles objectAtIndex: i], WTPTileFrame)));
      }
    r = LRect(screen, WTPWindowFrame);
    PASS(screen != nil && LNear(NSMinX(frame), NSMinX(r)) && LNear(NSWidth(frame), NSWidth(r)),
         "S-VIEW-348 the window is as wide as the screen (%s)", WTPStr(NSStringFromRect(frame)))
    /* Only the menu bar and, where the window manager reserves it, the
     * Dock are left out. */
    PASS(NSHeight(frame) + dockTop + 22 >= NSHeight(r) - 1,
         "S-VIEW-348 the window fills the height of the work area (%s, Dock top %g)",
         WTPStr(NSStringFromRect(frame)), dockTop)

    /* S-VIEW-347: the toolbar's controls. */
    toolbar = WTPPlain([client.app toolbarItemsInWindow: w]);
    back = LToolbarItem(toolbar, @"Back");
    search = LToolbarItem(toolbar, @"Search");
    view = LToolbarItem(toolbar, @"View");
    look = LToolbarItem(toolbar, @"Look Inside");
    action = LToolbarItem(toolbar, @"Action");
    PASS(back != nil && LNear(NSMinX(LRect(back, WTPToolbarFrame)) - NSMinX(frame), 10)
         && LNear(NSHeight(LRect(back, WTPToolbarFrame)), 22),
         "S-VIEW-347 Back is a 22-point control 10 points from the left (%s)", WTPStr(toolbar))
    PASS(search != nil && LNear(NSWidth(LRect(search, WTPToolbarFrame)), 240)
         && LNear(NSMaxX(frame) - NSMaxX(LRect(search, WTPToolbarFrame)), 11),
         "S-VIEW-347 the search field is 240 wide and ends 11 points from the right")
    PASS(view != nil && look != nil && action != nil
         && LNear(NSWidth(LRect(look, WTPToolbarFrame)), 57)
         && LNear(NSWidth(LRect(action, WTPToolbarFrame)), 57)
         && LNear(NSMinX(LRect(look, WTPToolbarFrame)) - NSMaxX(LRect(view, WTPToolbarFrame)), 20)
         && LNear(NSMinX(LRect(action, WTPToolbarFrame)) - NSMaxX(LRect(look, WTPToolbarFrame)), 20),
         "S-VIEW-347 the view control, Look Inside and Action stand 20 points apart, 57 wide")

    /* S-VIEW-001: wide cells, packed from the left. */
    LShow(client, w, WTPViewTypeIcon);
    first = [client itemNamed: @"item1" inWindow: w];
    second = [client itemNamed: @"item2" inWindow: w];
    fifth = [client itemNamed: @"item5" inWindow: w];
    r = LRect(first, WTPItemIconFrame);
    PASS(LNear(NSWidth(r), 48), "S-VIEW-349 a folder without records shows 48-point icons (%s)",
         WTPStr(NSStringFromRect(r)))
    PASS(LNear(NSMidX(LRect(second, WTPItemIconFrame)) - NSMidX(r), 140)
         && LNear(NSMidY(r) - NSMidY(LRect(fifth, WTPItemIconFrame)), 90),
         "S-VIEW-001 the cells are 140 by 90 at 48 points")
    PASS(LNear(NSMidX(r) - NSMinX(frame), 166 + 94),
         "S-VIEW-001 the first icon's centre is 94 points into the area")
    /* S-VIEW-105, S-VIEW-118, S-VIEW-121, S-VIEW-127: the list. */
    LShow(client, w, WTPViewTypeList);
    row = [client itemNamed: @"zero.txt" inWindow: w];
    cells = WTPPlain([row objectForKey: WTPItemCells]);
    date = [cells objectForKey: @"dateModified"];
    /* The old application's protocol has no list cells and reports the
     * list's and columns' geometry otherwise; its screenshots show the
     * same (T-040), so these dash there. */
    WTP_PASS_FIXED([[cells objectForKey: @"size"] isEqual: @"Zero bytes"], "T-040",
                   "S-VIEW-121 an empty file's size reads Zero bytes (%s)", WTPStr(cells));
    WTP_PASS_FIXED(date != nil && [date rangeOfString: @","].location == NSNotFound
                   && [date rangeOfString: @" "].location != NSNotFound, "T-040",
                   "S-VIEW-118 the date and time are joined by a space, not a comma");
    WTP_PASS_FIXED([cells objectForKey: @"kind"] != nil
                   && [cells objectForKey: @"description"] != nil, "T-040",
                   "S-VIEW-105 the list shows Kind and Description");
    WTP_PASS_FIXED(LNear(NSHeight(LRect(row, WTPItemFrame)), 19)
                   && LNear(NSMinX(LRect(row, WTPItemIconFrame)) - NSMinX(frame), 166 + 27),
                   "T-040", "S-VIEW-127 rows are 19 tall and the icon starts 27 points in (%s)",
                   WTPStr(row));
    PASS(!VFlag(client, w, WTPWindowHasHScroller),
         "S-VIEW-127 a list that fits shows no horizontal scroller")

    /* S-VIEW-202: the column rows. */
    LShow(client, w, WTPViewTypeColumn);
    columns = WTPPlain([client.app columnsInWindow: w]);
    row = [client itemNamed: @"zero.txt" inWindow: w];
    WTP_PASS_FIXED([columns count] > 0
                   && LNear(NSMinX(LRect(row, WTPItemIconFrame))
                            - NSMinX(LRect([columns objectAtIndex: 0], WTPColumnFrame)), 3),
                   "T-040", "S-VIEW-202 a row's icon starts 3 points into its column (%s)",
                   WTPStr(row));
    WTP_PASS_FIXED(!VFlag(client, w, WTPWindowHasHScroller), "T-040",
                   "S-VIEW-127 columns that fit show no horizontal scroller");

    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: folder window look")

  [pool release];
  return 0;
}
