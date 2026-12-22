/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WindowParity.m - window memory and placement: a large window reopens at
 * the size it was closed with (S-VIEW-330), the root disk window is titled by
 * the disk's own name (S-VIEW-306), spatial windows step 100 points past a
 * taken corner (S-VIEW-323) and a spatial window is no narrower than 344
 * (S-VIEW-319). */

#import "ViewersCommon.h"

static BOOL Near(CGFloat got, CGFloat want)
{
  return fabs(got - want) <= 2;
}

/* The name the Desktop gives the root disk. */
static NSString *DiskName(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i, k;

  for (i = 0; i < [all count]; i++) {
    NSDictionary *w = [all objectAtIndex:i];
    if (![[w objectForKey:WTPWindowKind] isEqual:WTPKindDesktop]) {
      continue;
    }
    NSArray *items = [c.app itemsInWindow:[w objectForKey:WTPWindowNumber]];
    for (k = 0; k < [items count]; k++) {
      NSDictionary *item = [items objectAtIndex:k];
      if ([[item objectForKey:WTPItemPath] isEqual:@"/"]) {
        return [NSString stringWithString:[item objectForKey:WTPItemName]];
      }
    }
  }
  return nil;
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

/* The top of the Dock's tiles: the room the free area leaves at the bottom. */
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

/* Whether next lies where a spatial window lands that steps past the corner
 * of last (S-VIEW-323): 100 right, kept clear of the right edge, and 100 down
 * or, short of room, as far as the free area allows (how high its bottom is
 * differs with what the Dock holds). */
static BOOL Stepped(NSRect last, NSRect next, NSRect screen)
{
  CGFloat x = MIN(NSMinX(last) + 100, NSWidth(screen) - NSWidth(next) - 50);
  CGFloat down = NSMaxY(last) - NSMaxY(next);
  return Near(NSMinX(next), x) && down >= -2 && down <= 102;
}

static void CloseViewers(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowKind] isEqual:WTPKindViewer]) {
      [c.app closeWindow:[[all objectAtIndex:i] objectForKey:WTPWindowNumber]];
    }
  }
  [c waitUntilIdle:20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: window parity")
  NSString *root, *big, *a, *b, *c3, *d4, *narrow, *disk;
  NSNumber *w, *wa, *wb, *wc, *wd;
  NSRect closed, again, screen, fb, fc, fd;
  CGFloat dockTop;
  NSRect sizes[2];
  NSUInteger i;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  CloseViewers(client);
  root = VTempRoot(@"parity");
  screen = ScreenFrame(client);
  dockTop = DockTop(client);

  /* S-VIEW-330: large windows come back as large as they were closed. */
  sizes[0] = NSMakeRect(0, 64, 700, 720);
  sizes[1] = NSMakeRect(0, 0, 1300, 900);
  for (i = 0; i < 2; i++) {
    big = VMkdir(root, [NSString stringWithFormat:@"big%lu", (unsigned long)i]);
    VTouch(big, @"a.txt");
    w = VOpen(client, big, YES);
    [client.app setFrame:NSStringFromRect(sizes[i]) ofWindow:w];
    [client waitUntilIdle:20.0];
    [NSThread sleepForTimeInterval:1.5];
    closed = VFrame(client, w);
    VFocus(client, w);
    VMenu(client, @"View > as List");
    VClose(client, w);
    w = VOpen(client, big, YES);
    [NSThread sleepForTimeInterval:1.5];
    again = VFrame(client, w);
    /* Only the free area limits it: the screen less the Dock, and less the
     * menu bar where one is shown. */
    PASS(Near(NSWidth(again), NSWidth(closed)) && NSHeight(again) <= NSHeight(closed) + 2 &&
             NSHeight(again) >= MIN(NSHeight(closed), NSHeight(screen) - dockTop - 22) - 2,
         "S-VIEW-330 a %gx%g window reopens at the closed size (%s after %s)", NSWidth(sizes[i]),
         NSHeight(sizes[i]), WTPStr(NSStringFromRect(again)), WTPStr(NSStringFromRect(closed)))
    VClose(client, w);
  }

  /* S-VIEW-306: the root disk is titled by its own name. */
  disk = DiskName(client);
  w = VOpen(client, @"/", YES);
  PASS(disk != nil && [VProp(client, w, WTPWindowTitle) isEqual:disk],
       "S-VIEW-306 the root disk window is titled %s (%s)", WTPStr(disk),
       WTPStr(VProp(client, w, WTPWindowTitle)))
  VClose(client, w);
  CloseViewers(client);

  /* Spatial windows from here on. */
  PASS(VMenu(client, @"View > View Behavior > Set Spatial as Default"),
       "Set Spatial as Default is chosen")
  a = VMkdir(root, @"a");
  b = VMkdir(root, @"b");
  c3 = VMkdir(root, @"c");
  d4 = VMkdir(root, @"d");
  narrow = VMkdir(root, @"narrow");

  /* S-VIEW-323: with the corner taken the window steps another 100. */
  wa = VOpen(client, a, NO);
  VFocus(client, wa);
  wb = VOpen(client, b, NO);
  VFocus(client, wa);
  wc = VOpen(client, c3, NO);
  fb = VFrame(client, wb);
  fc = VFrame(client, wc);
  PASS(Stepped(fb, fc, screen), "S-VIEW-323 a taken corner is stepped past by 100 (%s after %s)",
       WTPStr(NSStringFromRect(fc)), WTPStr(NSStringFromRect(fb)))
  VFocus(client, wa);
  wd = VOpen(client, d4, NO);
  fd = VFrame(client, wd);
  PASS(Stepped(fc, fd, screen), "S-VIEW-323 a second taken corner too (%s after %s)",
       WTPStr(NSStringFromRect(fd)), WTPStr(NSStringFromRect(fc)))
  CloseViewers(client);

  /* S-VIEW-319: the narrowest spatial window. */
  w = VOpen(client, narrow, NO);
  [client.app setFrame:NSStringFromRect(NSMakeRect(100, 300, 300, 300)) ofWindow:w];
  [client waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
  PASS(Near(NSWidth(VFrame(client, w)), 344),
       "S-VIEW-319 a spatial window is at least 344 wide (%s)",
       WTPStr(NSStringFromRect(VFrame(client, w))))
  CloseViewers(client);
  VMenu(client, @"View > View Behavior > Set Browsing as Default");
  VRemove(root);
  END_SET("Viewers: window parity")
  [pool release];
  return 0;
}
