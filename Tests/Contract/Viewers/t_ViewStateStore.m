/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ViewStateStore.m - where a folder's view settings live on disk and in
 * which order they are read and written.  A folder's window and view
 * records sit in the .DS_Store of its parent (under the folder's name), its
 * icon positions in its own .DS_Store, a read-only parent falls back to the
 * per-volume cache, and the rest goes to the defaults.  Stores come from
 * the repository's Finder fixtures (Tests/GWMetadata/interop/fixtures) or
 * from the application itself and are moved between folders as bytes, so
 * the test needs no knowledge of the record format.
 * Cards: Q-C-0069, Q-C-0070, Q-C-0071, Q-C-0074, Q-C-0082, Q-C-0083,
 * Q-C-0089, Q-C-0095, Q-C-0098, Q-C-0100. */

#import "ViewersCommon.h"

static NSString *const kStore = @".DS_Store";
/* The Finder fixture whose parent store holds a record for a folder "k1":
 * window bounds 500 x 422 at 300,68 with the path bar switched off. */
static NSString *const kFixtureK1 =
    @"Tests/GWMetadata/interop/fixtures/finder106/E8-list-view-lsvp.parent.DS_Store";
static NSString *const kFixtureIcons = @"Tests/FileViewer/ds_icon.DS_Store";

static BOOL VNear(NSRect a, NSRect b, CGFloat tol)
{
  return fabs(a.origin.x - b.origin.x) <= tol && fabs(a.origin.y - b.origin.y) <= tol
         && fabs(a.size.width - b.size.width) <= tol && fabs(a.size.height - b.size.height) <= tol;
}

/* Reads the defaults file of the application's user as a dictionary. */
static NSDictionary *VDefaults(void)
{
  NSString *p = [NSHomeDirectory()
      stringByAppendingPathComponent: @"Library/Preferences/org.gnustep.Workspace.plist"];

  return [NSDictionary dictionaryWithContentsOfFile: p];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: view state store")
    NSString *root;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *fixK1, *fixIcons;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    fixK1 = VRepoFile(kFixtureK1);
    fixIcons = VRepoFile(kFixtureIcons);
    if (fixK1 == nil || fixIcons == nil)
      {
        SKIP("the Finder fixtures are not reachable from this test (set WTP_REPO)")
      }
    root = VTempRoot(@"store");

    /* Q-C-0069: the store is read first and wins over the defaults. */
    {
      NSString *parent = VMkdir(root, @"p1");
      NSString *k1 = VMkdir(parent, @"k1");
      NSData *fixture = VRead(fixK1);
      NSString *other = VMkdir(root, @"p1b");
      NSString *k1b = VMkdir(other, @"k1");
      NSData *appStore;
      NSRect f;

      VTouch(k1, @"a.txt");
      VTouch(k1b, @"a.txt");
      [fixture writeToFile: [parent stringByAppendingPathComponent: kStore] atomically: NO];
      w = VOpen(client, k1, YES);
      f = VContent(client, w);
      /* Finder wrote 500 x 422: the window is 22 points taller than its
       * content (S-VIEW-329, evidence E7), so the content is 500 x 400. */
      WTP_PASS_FIXED(fabs(f.size.width - 500) <= 2 && fabs(f.size.height - 400) <= 2, "Q-C-0069",
                     "a browsing window takes the bounds recorded in the parent's store (%s)",
                     WTPStr(NSStringFromRect(f)));
      VClose(client, w);

      /* The same folder opened spatially. */
      w = VOpenSpatial(client, k1);
      f = VContent(client, w);
      WTP_PASS_FIXED(fabs(f.size.width - 500) <= 2 && fabs(f.size.height - 400) <= 2, "Q-C-0069",
                     "a spatial window takes them as well (%s)", WTPStr(NSStringFromRect(f)));
      VCloseAllUnder(client, root);

      /* A store written by the application for another frame replaces the
       * fixture: the window is built from what is on disk at the time. */
      w = VOpen(client, k1b, YES);
      [client.app setFrame: NSStringFromRect(NSMakeRect(60, 100, 420, 300)) ofWindow: w];
      [client waitUntilIdle: 20.0];
      f = VContent(client, w);
      VFocus(client, w);
      VMenu(client, @"View > as List");
      VClose(client, w);
      appStore = VRead([other stringByAppendingPathComponent: kStore]);
      PASS([appStore length] > 0, "Q-C-0083 the application wrote a store into the parent folder")
      [appStore writeToFile: [parent stringByAppendingPathComponent: kStore] atomically: NO];
      w = VOpen(client, k1, YES);
      /* The content size set before saving comes back: the record holds
       * the content plus 22 points and restore adds the real extents. */
      PASS(fabs(VContent(client, w).size.width - f.size.width) <= 2
               && fabs(VContent(client, w).size.height - f.size.height) <= 2,
           "Q-C-0069 the store is read again before the folder is shown again (%s vs %s)",
           WTPStr(NSStringFromRect(VContent(client, w))), WTPStr(NSStringFromRect(f)))
      VClose(client, w);
    }

    /* Q-C-0095: the bar flags in a record are never applied on read.  The
     * fixture says the path bar is off. */
    {
      NSString *parent = VMkdir(root, @"p2");
      NSString *k1 = VMkdir(parent, @"k1");

      VTouch(k1, @"a.txt");
      [VRead(fixK1) writeToFile: [parent stringByAppendingPathComponent: kStore] atomically: NO];
      w = VOpen(client, k1, YES);
      PASS(VFlag(client, w, WTPWindowPathBar) && VFlag(client, w, WTPWindowStatusBar),
           "Q-C-0095 a record that hides the path bar does not hide it (path %d, status %d)",
           VFlag(client, w, WTPWindowPathBar), VFlag(client, w, WTPWindowStatusBar))
      VClose(client, w);
    }

    /* Q-C-0098: opening a folder changes nothing on disk. */
    {
      NSString *parent = VMkdir(root, @"p3");
      NSString *k1 = VMkdir(parent, @"k1");
      NSString *bare = VMkdir(root, @"p3b");
      NSUInteger n;
      NSString *child = VMkdir(bare, @"child");
      NSData *parentBefore, *ownBefore;

      /* Every entry the stores mention exists, so nothing is stale. */
      VMkdir(parent, @"h2");
      for (n = 0; n < 4; n++)
        {
          VTouch(k1, [NSString stringWithFormat: @"%c.txt", (char)('a' + n)]);
        }
      VTouch(child, @"a.txt");
      [VRead(fixK1) writeToFile: [parent stringByAppendingPathComponent: kStore] atomically: NO];
      [VRead(fixIcons) writeToFile: [k1 stringByAppendingPathComponent: kStore] atomically: NO];
      parentBefore = VRead([parent stringByAppendingPathComponent: kStore]);
      ownBefore = VRead([k1 stringByAppendingPathComponent: kStore]);
      w = VOpen(client, k1, YES);
      VClose(client, w);
      WTP_PASS_FIXED([parentBefore isEqual: VRead([parent stringByAppendingPathComponent: kStore])],
                     "Q-C-0098", "the parent's store keeps its bytes when a folder is opened and closed");
      WTP_PASS_FIXED([ownBefore isEqual: VRead([k1 stringByAppendingPathComponent: kStore])],
                     "Q-C-0098", "the folder's own store keeps its bytes when it is opened and closed");
      w = VOpen(client, child, YES);
      PASS(![fm fileExistsAtPath: [bare stringByAppendingPathComponent: kStore]]
               && ![fm fileExistsAtPath: [child stringByAppendingPathComponent: kStore]],
           "Q-C-0098 opening a folder creates no store while it is open")
      VClose(client, w);
      WTP_PASS_FIXED(![fm fileExistsAtPath: [bare stringByAppendingPathComponent: kStore]]
                         && ![fm fileExistsAtPath: [child stringByAppendingPathComponent: kStore]],
                     "Q-C-0098", "closing an untouched folder must not create stores, the old app writes one (%s)",
                     WTPStr([fm contentsOfDirectoryAtPath: child error: NULL]));
    }

    /* Q-C-0082: an outside change of the folder's own store reaches the
     * open window. */
    {
      NSString *d = VMkdir(root, @"p4");
      NSArray *names = [NSArray arrayWithObjects: @"a.txt", @"b.txt", @"c.txt", @"d.txt", nil];
      NSUInteger i;
      NSString *ref = VMkdir(root, @"p4ref");
      NSString *before, *after = nil, *want;
      NSNumber *wref;

      for (i = 0; i < [names count]; i++)
        {
          VTouch(d, [names objectAtIndex: i]);
          VTouch(ref, [names objectAtIndex: i]);
        }
      /* The reference window shows the positions the fixture stores. */
      [VRead(fixIcons) writeToFile: [ref stringByAppendingPathComponent: kStore] atomically: NO];
      wref = VOpen(client, ref, YES);
      want = [[client itemNamed: @"c.txt" inWindow: wref] objectForKey: WTPItemFrame];
      VClose(client, wref);
      w = VOpen(client, d, YES);
      before = [[client itemNamed: @"c.txt" inWindow: w] objectForKey: WTPItemFrame];
      [VRead(fixIcons) writeToFile: [d stringByAppendingPathComponent: kStore] atomically: YES];
      WTP_PASS_FIXED(VPOLL(15.0, (after = [[client itemNamed: @"c.txt" inWindow: w]
                                      objectForKey: WTPItemFrame]) != nil
                                      && [after isEqual: want]),
                     "Q-C-0082", "icon positions follow a store replaced by another program (%s -> %s, stored %s)",
                     WTPStr(before), WTPStr(after), WTPStr(want));
      VClose(client, w);
    }

    /* Q-C-0083: parent store first, per-volume cache when the parent
     * cannot take it, the rest in the defaults without the geometry. */
    {
      NSString *parent = VMkdir(root, @"p5");
      NSString *k1 = VMkdir(parent, @"k1");
      NSString *ro = VMkdir(root, @"p5ro");
      NSString *roChild = VMkdir(ro, @"k1");
      NSRect f, g;
      NSDictionary *defs;
      NSString *key;
      NSString *caches = [NSHomeDirectory()
          stringByAppendingPathComponent: @"Library/Caches/com.apple.finder"];

      VTouch(k1, @"a.txt");
      VTouch(roChild, @"a.txt");
      w = VOpen(client, k1, YES);
      [client.app setFrame: NSStringFromRect(NSMakeRect(80, 140, 440, 320)) ofWindow: w];
      [client waitUntilIdle: 20.0];
      f = VFrame(client, w);
      VFocus(client, w);
      VMenu(client, @"View > as List");
      VClose(client, w);
      PASS([VRead([parent stringByAppendingPathComponent: kStore]) length] > 0,
           "Q-C-0083 the record goes to the parent's .DS_Store first")
      w = VOpen(client, k1, YES);
      PASS(VNear(VFrame(client, w), f, 2), "Q-C-0083 and is read back from it (%s vs %s)",
           WTPStr(NSStringFromRect(VFrame(client, w))), WTPStr(NSStringFromRect(f)))
      VClose(client, w);

      key = [@"viewer_at_" stringByAppendingString: k1];
      PASS(VPOLL(10.0, [VDefaults() objectForKey: key] != nil),
           "Q-C-0083 the remainder is kept in the defaults under the folder's path")
      defs = VDefaults();
      PASS([[defs objectForKey: key] objectForKey: @"geometry"] == nil
               && [[defs objectForKey: key] objectForKey: @"frame"] == nil,
           "Q-C-0083 without the window geometry (%s)", WTPStr([[defs objectForKey: key] allKeys]))

      chmod([ro fileSystemRepresentation], 0555);
      w = VOpen(client, roChild, YES);
      [client.app setFrame: NSStringFromRect(NSMakeRect(90, 150, 450, 330)) ofWindow: w];
      [client waitUntilIdle: 20.0];
      g = VFrame(client, w);
      VFocus(client, w);
      VMenu(client, @"View > as List");
      VClose(client, w);
      PASS(![fm fileExistsAtPath: [ro stringByAppendingPathComponent: kStore]],
           "Q-C-0083 nothing is written into the read-only parent")
      PASS([[fm contentsOfDirectoryAtPath: caches error: NULL] count] > 0,
           "Q-C-0083 a per-volume cache file exists (%s)", WTPStr([fm contentsOfDirectoryAtPath: caches error: NULL]))
      w = VOpen(client, roChild, YES);
      PASS(VNear(VFrame(client, w), g, 2),
           "Q-C-0083 the cache restores the frame (%s vs %s)", WTPStr(NSStringFromRect(VFrame(client, w))),
           WTPStr(NSStringFromRect(g)))
      VClose(client, w);
      chmod([ro fileSystemRepresentation], 0755);
    }

    /* Q-C-0074: the preview switch is remembered per view type. */
    {
      NSString *d = VMkdir(root, @"p6");
      NSInteger iconBefore;

      VTouch(d, @"a.txt");
      w = VOpen(client, d, YES);
      VFocus(client, w);
      VMenu(client, @"View > as Icons");
      iconBefore = VMenuState(client, @"View > Show Preview");
      VMenu(client, @"View > Show Preview");
      PASS(VMenuState(client, @"View > Show Preview") != iconBefore,
           "Q-C-0074 Show Preview toggles in the icon view")
      VMenu(client, @"View > as List");
      WTP_PASS_FIXED(VMenuState(client, @"View > Show Preview") == VStateOff, "Q-C-0074",
                     "the list view has its own preview setting, still off; the old app shares one");
      VMenu(client, @"View > as Icons");
      PASS(VMenuState(client, @"View > Show Preview") != iconBefore,
           "Q-C-0074 back in the icon view the switch is remembered")
      VMenu(client, @"View > Show Preview");
      VMenu(client, @"View > as List");
      if (VMenuState(client, @"View > Show Preview") != VStateOff)
        {
          VMenu(client, @"View > Show Preview");
        }
      VClose(client, w);
    }

    /* Q-C-0070: a legacy per-folder settings file is folded in once and
     * deleted. */
    {
      NSString *d = VMkdir(root, @"p7");
      NSString *legacy = [d stringByAppendingPathComponent: @".gwdir"];
      NSDictionary *old = [NSDictionary dictionaryWithObjectsAndKeys: @"List", @"viewtype",
                                        [NSNumber numberWithInt: 48], @"iconsize", nil];

      VTouch(d, @"a.txt");
      [old writeToFile: legacy atomically: NO];
      w = VOpenSpatial(client, d);
      VCloseAllUnder(client, root);
      PASS(VPOLL(10.0, !VExists(legacy)), "Q-C-0070 the legacy .gwdir is deleted once the folder was shown")
      w = VOpenSpatial(client, d);
      PASS(!VExists(legacy), "Q-C-0070 it is not written again")
      VCloseAllUnder(client, root);
    }

    /* Q-C-0071 / Q-C-0100 / Q-C-0089: the stored frame does not drift,
     * on the first opening of a session or any later one. */
    {
      NSString *parent = VMkdir(root, @"p8");
      NSString *d = VMkdir(parent, @"frame");
      NSRect want = NSMakeRect(70, 150, 430, 310);
      NSRect f[4];
      NSInteger i;
      BOOL stable = YES;

      VTouch(d, @"a.txt");
      w = VOpen(client, d, YES);
      [client.app setFrame: NSStringFromRect(want) ofWindow: w];
      [client waitUntilIdle: 20.0];
      f[0] = VFrame(client, w);
      VFocus(client, w);
      VMenu(client, @"View > as List");
      VClose(client, w);
      for (i = 1; i < 4; i++)
        {
          w = VOpen(client, d, YES);
          f[i] = VFrame(client, w);
          VClose(client, w);
          stable = stable && VNear(f[i], f[0], 2);
        }
      PASS(stable, "Q-C-0100 three reopenings return the frame that was closed (%s %s %s %s)",
           WTPStr(NSStringFromRect(f[0])), WTPStr(NSStringFromRect(f[1])), WTPStr(NSStringFromRect(f[2])),
           WTPStr(NSStringFromRect(f[3])))
      PASS(fabs(f[1].size.height - f[2].size.height) < 1 && fabs(f[2].size.height - f[3].size.height) < 1,
           "Q-C-0071 the first and the later openings have the same height")
      PASS(fabs(f[3].size.height - f[0].size.height) <= 2,
           "Q-C-0089 the toolbar does not change the restored size (%g vs %g)", f[3].size.height,
           f[0].size.height)
    }

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: view state store")

  [pool release];
  return 0;
}
