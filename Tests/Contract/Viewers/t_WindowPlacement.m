/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WindowPlacement.m - where a folder window with no stored place opens
 * (S-VIEW-323): a browsing window is 860 by 600 inside, so 860 by 622 with
 * the title bar, a spatial one 516 by 322 with it; both open 100 points
 * from the top left of the screen, and each further window steps 100 points
 * right and 141 (browsing) or 100 (spatial) down from the one in front;
 * always within the screen, shrunk to the room the menu bar and the Dock
 * leave on a small one.  A folder with a stored place opens there
 * (S-VIEW-329). */

#import "ViewersCommon.h"

static BOOL Near(CGFloat got, CGFloat want)
{
  return fabs(got - want) <= 1.5;
}

static NSRect ScreenFrame(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowKind] isEqual:WTPKindDesktop]) {
      return NSRectFromString([[all objectAtIndex:i] objectForKey:WTPWindowFrame]);
    }
  }
  return NSZeroRect;
}

/* The top of the Dock's tiles: the least room the free area leaves at the
 * bottom. */
static CGFloat DockTop(WTPClient *c)
{
  NSArray *tiles = [c.app dockTiles];
  CGFloat top = 0;
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++) {
    top = MAX(top, NSMaxY(NSRectFromString([[tiles objectAtIndex:i] objectForKey:WTPTileFrame])));
  }
  return top;
}

/* Checks the first window of a kind; answers its frame. */
static NSRect CheckFirst(WTPClient *c, NSNumber *w, NSRect screen, CGFloat dockTop, BOOL spatial)
{
  NSRect f = VFrame(c, w);
  CGFloat width = spatial ? 516 : 860;
  CGFloat height = spatial ? 322 : 622;
  CGFloat wantW = MIN(width, NSWidth(screen));
  CGFloat wantH = MIN(height, NSHeight(screen) - 22 - dockTop);

  PASS(Near(NSWidth(f), wantW) && Near(NSHeight(f), wantH),
       "S-VIEW-323 the first %s window is %g by %g or fills the free area (%s)",
       spatial ? "spatial" : "browsing", width, height, WTPStr(NSStringFromRect(f)))
  if (NSWidth(screen) >= width + 150) {
    PASS(Near(NSMinX(f), 100), "S-VIEW-323 it is 100 points in from the left (%s)",
         WTPStr(NSStringFromRect(f)))
    if (NSHeight(screen) - 100 - height >= dockTop + 50) {
      PASS(Near(NSMaxY(f), NSHeight(screen) - 100), "S-VIEW-323 it is 100 points from the top")
    }
  }
  PASS(NSMinX(f) >= -1 && NSMaxX(f) <= NSWidth(screen) + 1 &&
           NSMaxY(f) <= NSHeight(screen) - 22 + 1,
       "S-VIEW-323 it lies on the screen below the menu bar")
  return f;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: window placement")
  NSString *root, *a, *b, *c3, *d4, *stored;
  NSNumber *w1, *w2;
  NSRect screen, f1, f2;
  CGFloat dockTop;
  NSArray *all;
  NSUInteger i;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  root = VTempRoot(@"place");
  a = VMkdir(root, @"a");
  b = VMkdir(root, @"b");
  c3 = VMkdir(root, @"c");
  d4 = VMkdir(root, @"d");
  stored = VMkdir(root, @"stored");
  VTouch(a, @"x.txt");
  VTouch(b, @"x.txt");
  VTouch(c3, @"x.txt");
  VTouch(d4, @"x.txt");
  VTouch(stored, @"x.txt");

  /* Other viewers would make the first one cascade. */
  all = [client.app windows];
  for (i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowKind] isEqual:WTPKindViewer]) {
      [client.app closeWindow:[[all objectAtIndex:i] objectForKey:WTPWindowNumber]];
    }
  }
  [client waitUntilIdle:20.0];
  screen = ScreenFrame(client);
  dockTop = DockTop(client);

  w1 = VOpen(client, a, YES);
  PASS(w1 != nil, "a browsing window opens")
  f1 = CheckFirst(client, w1, screen, dockTop, NO);
  VFocus(client, w1);
  w2 = VOpen(client, b, YES);
  f2 = VFrame(client, w2);
  PASS(NSMinX(f2) >= NSMinX(f1) - 1 && NSMaxY(f2) <= NSMaxY(f1) + 1,
       "S-VIEW-323 the next window is no further left nor higher (%s after %s)",
       WTPStr(NSStringFromRect(f2)), WTPStr(NSStringFromRect(f1)))
  if (NSWidth(screen) >= 100 + 860 + 150 + 100 &&
      NSHeight(screen) >= 100 + 141 + 622 + dockTop + 50) {
    PASS(Near(NSMinX(f2) - NSMinX(f1), 100) && Near(NSMaxY(f1) - NSMaxY(f2), 141),
         "S-VIEW-323 it steps 100 right and 141 down (%s after %s)", WTPStr(NSStringFromRect(f2)),
         WTPStr(NSStringFromRect(f1)))
  }
  VCloseAllUnder(client, root);

  /* Folders that open spatially because that is the default; switching a
   * browsing window over would keep its frame (Q-C-0140). */
  PASS(VMenu(client, @"View > View Behavior > Set Spatial as Default"),
       "Set Spatial as Default is chosen")
  w1 = VOpen(client, c3, NO);
  PASS(w1 != nil && VFlag(client, w1, WTPWindowSpatial), "a spatial window opens")
  f1 = CheckFirst(client, w1, screen, dockTop, YES);
  VFocus(client, w1);
  w2 = VOpen(client, d4, NO);
  f2 = VFrame(client, w2);
  PASS(NSMinX(f2) >= NSMinX(f1) - 1 && NSMaxY(f2) <= NSMaxY(f1) + 1,
       "S-VIEW-323 the next spatial window is no further left nor higher (%s after %s)",
       WTPStr(NSStringFromRect(f2)), WTPStr(NSStringFromRect(f1)))
  if (NSWidth(screen) >= 100 + 516 + 150 + 100 &&
      NSHeight(screen) >= 100 + 100 + 322 + dockTop + 50) {
    PASS(Near(NSMinX(f2) - NSMinX(f1), 100) && Near(NSMaxY(f1) - NSMaxY(f2), 100),
         "S-VIEW-323 it steps 100 right and 100 down (%s after %s)", WTPStr(NSStringFromRect(f2)),
         WTPStr(NSStringFromRect(f1)))
  }
  VCloseAllUnder(client, root);
  VMenu(client, @"View > View Behavior > Set Browsing as Default");

  /* S-VIEW-329: a stored place wins over the default one. */
  w1 = VOpen(client, stored, YES);
  [client.app setFrame:NSStringFromRect(NSMakeRect(40, 160, 420, 300)) ofWindow:w1];
  [client waitUntilIdle:20.0];
  VFocus(client, w1);
  VMenu(client, @"View > as List");
  VClose(client, w1);
  w1 = VOpen(client, stored, YES);
  f1 = VFrame(client, w1);
  PASS(Near(NSMinX(f1), 40) && Near(NSWidth(f1), 420),
       "S-VIEW-329 a folder with a stored place opens there (%s)", WTPStr(NSStringFromRect(f1)))
  VCloseAllUnder(client, root);
  VRemove(root);
  END_SET("Viewers: window placement")
  [pool release];
  return 0;
}
