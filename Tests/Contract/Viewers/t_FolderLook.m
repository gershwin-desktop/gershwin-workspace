/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderLook.m - the look of a browsing window as the old application
 * shows it (T-040): the standard folders the sidebar lists (S-VIEW-345)
 * and the default frame (S-VIEW-348). */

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

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: folder window look")
    NSString *root, *home;
    NSNumber *w;
    NSDictionary *screen;
    NSArray *tiles, *all;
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

    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: folder window look")

  [pool release];
  return 0;
}
