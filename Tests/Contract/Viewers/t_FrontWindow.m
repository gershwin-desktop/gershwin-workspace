/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FrontWindow.m - commands act on the front window only, window cycling,
 * the single view options panel, window kinds and frame inheritance.
 * Cards: Q-B-0099, Q-B-0246, Q-C-0247, Q-C-0251, Q-C-0147, Q-C-0140,
 * Q-C-0088. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: front window")
    NSString *root;
    NSString *pa, *pb, *pc;
    NSNumber *wa, *wb, *wc;
    NSDictionary *answer;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    root = VTempRoot(@"front");
    pa = VMkdir(root, @"A");
    pb = VMkdir(root, @"B");
    pc = VMkdir(root, @"C");
    VTouch(pa, @"a.txt");
    VTouch(pb, @"b.txt");
    VTouch(pc, @"c.txt");

    wa = VOpen(client, pa, YES);
    wb = VOpen(client, pb, YES);
    wc = VOpen(client, pc, YES);
    PASS(wa != nil && wb != nil && wc != nil, "three browsing windows open")

    /* Q-B-0099: a view command lands on the window the user looks at. */
    VFocus(client, wb);
    PASS(VMenu(client, @"View > as List"), "Q-B-0099 View > as List is performed")
    PASS([VProp(client, wb, WTPWindowViewType) isEqual: WTPViewTypeList],
         "Q-B-0099 the front window B shows a list")
    PASS([VProp(client, wa, WTPWindowViewType) isEqual: WTPViewTypeIcon]
             && [VProp(client, wc, WTPWindowViewType) isEqual: WTPViewTypeIcon],
         "Q-B-0099 the windows behind it keep their view (%s, %s)",
         WTPStr(VProp(client, wa, WTPWindowViewType)), WTPStr(VProp(client, wc, WTPWindowViewType)))
    VFocus(client, wa);
    VMenu(client, @"View > as Columns");
    PASS([VProp(client, wa, WTPWindowViewType) isEqual: WTPViewTypeColumn]
             && [VProp(client, wb, WTPWindowViewType) isEqual: WTPViewTypeList]
             && [VProp(client, wc, WTPWindowViewType) isEqual: WTPViewTypeIcon],
         "Q-B-0099 switching the front window A leaves B and C as they were (%s, %s, %s)",
         WTPStr(VProp(client, wa, WTPWindowViewType)), WTPStr(VProp(client, wb, WTPWindowViewType)),
         WTPStr(VProp(client, wc, WTPWindowViewType)))

    /* Q-B-0246: Cycle Through Windows raises the backmost window.  Focus
     * order A, B, C leaves A at the back. */
    VFocus(client, wa);
    VFocus(client, wb);
    VFocus(client, wc);
    PASS(VFlag(client, wc, WTPWindowKey), "Q-B-0246 C is the front window before cycling")
    PASS(VMenuEnabled(client, @"Window > Cycle Through Windows"),
         "Q-B-0246 Cycle Through Windows is enabled with several windows")
    PASS(VMenu(client, @"Window > Cycle Through Windows"), "Q-B-0246 the command is performed")
    PASS(VPOLL(5.0, VFlag(client, wa, WTPWindowKey)),
         "Q-B-0246 the backmost window A becomes the key window")
    VMenu(client, @"Window > Cycle Through Windows");
    PASS(VPOLL(5.0, VFlag(client, wb, WTPWindowKey)),
         "Q-B-0246 the next cycle reaches B, so every window is reached in turn")
    VMenu(client, @"Window > Cycle Through Windows");
    PASS(VPOLL(5.0, VFlag(client, wc, WTPWindowKey)),
         "Q-B-0246 the third cycle reaches C")

    /* Q-C-0247: one view options panel follows the front viewer window. */
    VFocus(client, wa);
    PASS(VMenuEnabled(client, @"View > Show View Options"),
         "Q-C-0247 Show View Options is enabled for a viewer")
    {
      NSUInteger before = 0, after, i;
      NSArray *all = [client.app windows];

      for (i = 0; i < [all count]; i++)
        {
          before += [[[all objectAtIndex: i] objectForKey: WTPWindowKind] isEqual: WTPKindPanel]
                        && [[[all objectAtIndex: i] objectForKey: WTPWindowVisible] boolValue]
                    ? 1
                    : 0;
        }
      VMenu(client, @"View > Show View Options");
      VFocus(client, wb);
      VMenu(client, @"View > Show View Options");
      VFocus(client, wc);
      VMenu(client, @"View > Show View Options");
      all = [client.app windows];
      after = 0;
      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindPanel]
              && [[w objectForKey: WTPWindowVisible] boolValue]
              && [[w objectForKey: WTPWindowTitle] rangeOfString: @"Workspace"].location == NSNotFound
              && [[w objectForKey: WTPWindowTitle] rangeOfString: @"View"].location != NSNotFound)
            {
              after++;
            }
        }
      PASS(after == 1, "Q-C-0247 asking for the panel from three windows leaves one panel (%lu, before %lu)",
           (unsigned long)after, (unsigned long)before);
    }

    /* Q-C-0251: only the width of the panel is adjustable. */
    {
      NSArray *all = [client.app windows];
      NSNumber *panel = nil;
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindPanel]
              && [[w objectForKey: WTPWindowTitle] rangeOfString: @"View"].location != NSNotFound
              && [[w objectForKey: WTPWindowTitle] rangeOfString: @"Workspace"].location == NSNotFound)
            {
              panel = [w objectForKey: WTPWindowNumber];
            }
        }
      if (panel == nil)
        {
          PASS(NO, "Q-C-0251 the view options panel is found among the windows")
        }
      else
        {
          NSRect f0 = VFrame(client, panel);
          NSRect f1;

          [client.app setFrame: NSStringFromRect(NSMakeRect(f0.origin.x, f0.origin.y, 40, f0.size.height))
                      ofWindow: panel];
          [client waitUntilIdle: 20.0];
          f1 = VFrame(client, panel);
          PASS(f1.size.width >= 100 && f1.size.width > 40,
               "Q-C-0251 a tiny requested width is raised to a minimum (%g)", f1.size.width);
          [client.app setFrame: NSStringFromRect(NSMakeRect(f0.origin.x, f0.origin.y, f0.size.width,
                                                            f0.size.height + 150))
                      ofWindow: panel];
          [client waitUntilIdle: 20.0];
          PASS(VFrame(client, panel).size.height == f0.size.height,
               "Q-C-0251 the height of the panel cannot be changed (%g, was %g)",
               VFrame(client, panel).size.height, f0.size.height);
          [client.app closeWindow: panel];
          [client waitUntilIdle: 20.0];
        }
    }

    /* Q-C-0147: a browsing window never satisfies a request for a spatial
     * one, and the other way round. */
    {
      NSString *pd = VMkdir(root, @"D");
      NSNumber *w1, *w2;
      NSArray *showing;

      VTouch(pd, @"d.txt");
      w1 = VOpen(client, pd, YES);
      VFocus(client, w1);
      PASS(VMenu(client, @"View > View Behavior > Spatial"), "Q-C-0147 the window switches to spatial")
      showing = VViewersShowing(client, pd);
      PASS([showing count] == 1, "Q-C-0147 one window shows D after the switch (%lu)",
           (unsigned long)[showing count]);
      w1 = [showing lastObject];
      PASS(VFlag(client, w1, WTPWindowSpatial), "Q-C-0147 D is shown in a spatial window")
      w2 = VOpen(client, pd, YES);
      PASS(w2 != nil && ![w2 isEqual: w1] && !VFlag(client, w2, WTPWindowSpatial),
           "Q-C-0147 asking for a browsing window creates one instead of reusing the spatial window")
      PASS(VWin(client, w1) != nil && VFlag(client, w1, WTPWindowSpatial),
           "Q-C-0147 the spatial window stays spatial")
      /* S-VIEW-302: switching one window leaves the default kind alone; only
       * Set Spatial as Default changes it. */
      {
        NSString *pg = VMkdir(root, @"G");
        NSNumber *w3;

        VTouch(pg, @"g.txt");
        w3 = VOpen(client, pg, NO);
        PASS(w3 != nil && !VFlag(client, w3, WTPWindowSpatial),
             "S-VIEW-302 a folder without a stored kind still opens browsing after the switch")
        VClose(client, w3);
      }
      VClose(client, w2);
      VClose(client, w1);
    }

    /* Q-C-0140: a replacement window takes over the frame of the one it
     * replaces. */
    {
      NSString *pe = VMkdir(root, @"E");
      NSNumber *w1;
      NSRect f = NSMakeRect(60, 120, 520, 330);
      NSArray *showing;
      NSRect g;

      VTouch(pe, @"e.txt");
      w1 = VOpen(client, pe, YES);
      [client.app setFrame: NSStringFromRect(f) ofWindow: w1];
      [client waitUntilIdle: 20.0];
      f = VFrame(client, w1);
      VFocus(client, w1);
      VMenu(client, @"View > View Behavior > Spatial");
      showing = VViewersShowing(client, pe);
      PASS([showing count] == 1, "Q-C-0140 one window remains after the mode switch (%lu)",
           (unsigned long)[showing count]);
      g = VFrame(client, [showing lastObject]);
      WTP_PASS_FIXED(fabs(g.origin.x - f.origin.x) <= 2 && fabs(g.size.width - f.size.width) <= 2
                         && fabs(g.size.height - f.size.height) <= 2,
                     "Q-C-0140", "the replacement keeps the frame, the old one gives it its own place (%s -> %s)",
                     WTPStr(NSStringFromRect(f)), WTPStr(NSStringFromRect(g)));
      VCloseAllUnder(client, root);
    }

    /* Q-C-0088: a second browsing window onto the same folder steps down
     * and to the right. */
    {
      NSString *pf = VMkdir(root, @"F");
      NSNumber *w1, *w2;
      NSRect f1, f2;

      VTouch(pf, @"f.txt");
      /* Give the folder a stored place: place a window, change something so
       * the folder's record is written, close it, open it again. */
      w1 = VOpen(client, pf, YES);
      [client.app setFrame: NSStringFromRect(NSMakeRect(40, 160, 420, 300)) ofWindow: w1];
      [client waitUntilIdle: 20.0];
      VFocus(client, w1);
      VMenu(client, @"View > as List");
      VClose(client, w1);
      w1 = VOpen(client, pf, YES);
      w2 = VOpen(client, pf, YES);
      f1 = VFrame(client, w1);
      f2 = VFrame(client, w2);
      PASS(w2 != nil && ![w2 isEqual: w1], "Q-C-0088 a second window opens for the same folder")
      PASS(fabs(f1.origin.x - 40) <= 3 && fabs(f1.size.width - 420) <= 3,
           "Q-C-0088 the first window opens at the stored place (%s)", WTPStr(NSStringFromRect(f1)))
      PASS(f2.origin.x > f1.origin.x && NSMaxY(f2) < NSMaxY(f1),
           "Q-C-0088 it steps right and down (%s vs %s)", WTPStr(NSStringFromRect(f2)), WTPStr(NSStringFromRect(f1)))
      VCloseAllUnder(client, root);
    }

    answer = nil;
    (void)answer;
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: front window")

  [pool release];
  return 0;
}
