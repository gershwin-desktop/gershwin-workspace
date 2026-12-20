/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderLook.m - the look of a browsing window as the old application
 * shows it (T-040): the standard folders the sidebar lists (S-VIEW-345)
 * the default frame (S-VIEW-348) and the toolbar (S-VIEW-347). */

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

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: folder window look")
    NSString *root, *home;
    NSNumber *w;
    NSDictionary *screen, *back, *search, *view, *look, *action;
    NSArray *tiles, *toolbar, *all;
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

    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: folder window look")

  [pool release];
  return 0;
}
