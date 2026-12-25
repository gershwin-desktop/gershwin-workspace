/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Browsing.m - browsing window behaviour: preview safety, opening,
 * following the folder, dragging from a list, menu validation, network.
 * Cards: Q-C-0081, Q-C-0132, Q-C-0093, Q-C-0138, Q-C-0086, Q-C-0167,
 * Q-C-0116, Q-C-0123, Q-C-0124. */

#import "ViewersCommon.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: browsing")
    NSString *root, *d;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"browse");

    /* Q-C-0081: the preview never breaks selection or opening. */
    {
      NSString *p = VMkdir(root, @"preview");
      NSArray *odd = [NSArray arrayWithObjects: @"empty.txt", @"secret.txt", @"dangling", @"sub",
                              @"data.bin", nil];
      NSUInteger i;
      BOOL allSelected = YES;
      NSInteger before;

      [fm createFileAtPath: [p stringByAppendingPathComponent: @"empty.txt"] contents: [NSData data]
                attributes: nil];
      VTouch(p, @"secret.txt");
      chmod([[p stringByAppendingPathComponent: @"secret.txt"] fileSystemRepresentation], 0000);
      symlink("/nonexistent/target", [[p stringByAppendingPathComponent: @"dangling"] fileSystemRepresentation]);
      VMkdir(p, @"sub");
      [fm createFileAtPath: [p stringByAppendingPathComponent: @"data.bin"]
                  contents: [NSData dataWithBytes: "\0\1\2\3\377\376" length: 6]
                attributes: nil];
      w = VOpen(client, p, YES);
      VFocus(client, w);
      before = VMenuState(client, @"View > Show Preview");
      if (before != VStateOn)
        {
          VMenu(client, @"View > Show Preview");
        }
      PASS(VMenuState(client, @"View > Show Preview") == VStateOn, "Q-C-0081 the preview is switched on")
      for (i = 0; i < [odd count]; i++)
        {
          NSString *n = [odd objectAtIndex: i];

          [client.app selectItems: [NSArray arrayWithObject: n] inWindow: w];
          [client waitUntilIdle: 20.0];
          allSelected = allSelected && VSelected(client, w, n);
        }
      PASS(allSelected, "Q-C-0081 each odd item can be selected with the preview shown")
      PASS(VWin(client, w) != nil && [client.app wtpVersion] == 1,
           "Q-C-0081 the window and the application are still alive")
      [client.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: w];
      [client waitUntilIdle: 20.0];
      PASS(VMenu(client, @"File > Open"), "Q-C-0081 opening still works with the preview shown")
      PASS(VPOLL(5.0, [VViewersShowing(client, [p stringByAppendingPathComponent: @"sub"]) count] > 0),
           "Q-C-0132 File > Open on a folder shows that folder in a viewer")
      VCloseAllUnder(client, root);
      w = VOpen(client, p, YES);
      VFocus(client, w);
      if (VMenuState(client, @"View > Show Preview") != before)
        {
          VMenu(client, @"View > Show Preview");
        }
      VClose(client, w);
      chmod([[p stringByAppendingPathComponent: @"secret.txt"] fileSystemRepresentation], 0644);
    }

    /* Q-C-0132: every way of opening reaches the same result; a package
     * opens as a folder when asked. */
    {
      NSString *p = VMkdir(root, @"open");
      NSString *pkg = VMkdir(p, @"thing.app");
      NSNumber *viaApi, *viaMenu;

      VTouch(pkg, @"inside.txt");
      VMkdir(p, @"plain");
      viaApi = VOpen(client, [p stringByAppendingPathComponent: @"plain"], YES);
      PASS(viaApi != nil && [VViewersShowing(client, [p stringByAppendingPathComponent: @"plain"]) count] == 1,
           "Q-C-0132 opening a folder through the protocol shows it")
      VClose(client, viaApi);
      w = VOpen(client, p, YES);
      [client.app selectItems: [NSArray arrayWithObject: @"plain"] inWindow: w];
      [client waitUntilIdle: 20.0];
      VMenu(client, @"File > Open");
      viaMenu = [[VViewersShowing(client, [p stringByAppendingPathComponent: @"plain"]) lastObject] retain];
      PASS(viaMenu != nil, "Q-C-0132 File > Open shows the same folder")
      [viaMenu release];
      VCloseAllUnder(client, root);
      w = VOpen(client, p, YES);
      [client.app selectItems: [NSArray arrayWithObject: @"thing.app"] inWindow: w];
      [client waitUntilIdle: 20.0];
      PASS(VMenuEnabled(client, @"File > Open as Folder"), "Q-C-0132 Open as Folder is enabled for a package")
      VMenu(client, @"File > Open as Folder");
      PASS(VPOLL(5.0, [VViewersShowing(client, pkg) count] > 0),
           "Q-C-0132 Open as Folder shows the package's contents")
      VCloseAllUnder(client, root);
    }

    /* Q-C-0093 / Q-C-0138: the window follows the folder, also for changes
     * that are not selection changes, and survives bursts of them. */
    d = VMkdir(root, @"live");
    VTouch(d, @"a.txt");
    w = VOpen(client, d, YES);
    /* The file is written once the window has settled on the folder: the
     * old application missed one written in the moment after it opened
     * (Arch at 787671e7), before it watched the folder. */
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    VTouch(d, @"b.txt");
    PASS(VPOLL(10.0, [[client itemNamesInWindow: w] containsObject: @"b.txt"]),
         "Q-C-0093 a file written by another program appears")
    [fm removeItemAtPath: [d stringByAppendingPathComponent: @"a.txt"] error: NULL];
    PASS(VPOLL(10.0, ![[client itemNamesInWindow: w] containsObject: @"a.txt"]),
         "Q-C-0093 a file removed by another program vanishes")
    {
      NSUInteger i;
      NSArray *names;

      for (i = 0; i < 30; i++)
        {
          VTouch(d, [NSString stringWithFormat: @"burst%02lu.txt", (unsigned long)i]);
          if (i % 3 == 0)
            {
              [fm removeItemAtPath: [d stringByAppendingPathComponent: [NSString stringWithFormat: @"burst%02lu.txt", (unsigned long)i]]
                             error: NULL];
            }
        }
      names = [fm contentsOfDirectoryAtPath: d error: NULL];
      PASS(VPOLL(15.0, [[[client itemNamesInWindow: w] sortedArrayUsingSelector: @selector(compare:)]
                           isEqual: [[names filteredArrayUsingPredicate:
                                                [NSPredicate predicateWithFormat: @"NOT SELF BEGINSWITH '.'"]]
                                        sortedArrayUsingSelector: @selector(compare:)]]),
           "Q-C-0138 after a burst of changes the window lists exactly the folder's files")
    }

    /* Q-C-0086: closing windows while the folder keeps changing must not
     * hurt the application. */
    VClose(client, w);
    VTouch(d, @"late.txt");
    [fm removeItemAtPath: [d stringByAppendingPathComponent: @"late.txt"] error: NULL];
    [client waitUntilIdle: 20.0];
    PASS([client.app wtpVersion] == 1, "Q-C-0086 changes after the window closed do not harm the application")

    /* Q-C-0167: a drag starts from a row that was not selected. */
    {
      NSString *p = VMkdir(root, @"drag");
      NSString *sub = VMkdir(p, @"target");

      VTouch(p, @"mover.txt");
      w = VOpen(client, p, YES);
      VFocus(client, w);
      VMenu(client, @"View > as List");
      VFocus(client, w);
      PASS(!VSelected(client, w, @"mover.txt"), "Q-C-0167 nothing is selected before the drag")
      [client.app dragItems: [NSArray arrayWithObject: @"mover.txt"] inWindow: w toPath: sub modifiers: @""];
      PASS(VPOLL(10.0, VExists([sub stringByAppendingPathComponent: @"mover.txt"])),
           "Q-C-0167 dragging an unselected row of the list moves it")
      VClose(client, w);
    }

    /* Q-C-0123 / Q-C-0124: window commands and application commands are
     * enabled by the same validation as the menus show, following the
     * selection and the front window. */
    {
      NSString *p = VMkdir(root, @"valid");

      VTouch(p, @"a.txt");
      w = VOpen(client, p, YES);
      VFocus(client, w);
      PASS(!VMenuEnabled(client, @"Edit > Cut") && !VMenuEnabled(client, @"File > Duplicate"),
           "Q-C-0123 Cut and Duplicate are off with nothing selected")
      [client.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: w];
      [client waitUntilIdle: 20.0];
      PASS(VMenuEnabled(client, @"Edit > Cut") && VMenuEnabled(client, @"File > Duplicate"),
           "Q-C-0123 they come on with a selection")
      PASS(VMenuEnabled(client, @"File > Close Window") && VMenuEnabled(client, @"View > as List"),
           "Q-C-0124 window commands are enabled while a viewer is front")
      VClose(client, w);
      PASS(!VMenuEnabled(client, @"View > as List"),
           "Q-C-0124 and off again when no viewer is left")
      PASS(VMenuEnabled(client, @"File > New Workspace Window"),
           "Q-C-0124 application commands stay enabled")
    }

    /* Q-C-0116: browsing the network works although no discovery daemon
     * runs in this session. */
    {
      NSUInteger before = VViewerCount(client);
      BOOL ok = VMenu(client, @"Go > Network");

      PASS(ok && [client.app wtpVersion] == 1, "Q-C-0116 Go > Network is performed and the application answers")
      PASS(VPOLL(10.0, VViewerCount(client) > before), "Q-C-0116 a window shows the network")
      {
        NSArray *all = [client.app windows];
        NSUInteger i;

        for (i = 0; i < [all count]; i++)
          {
            NSDictionary *x = [all objectAtIndex: i];

            if ([[x objectForKey: WTPWindowKind] isEqual: WTPKindViewer])
              {
                [client.app closeWindow: [x objectForKey: WTPWindowNumber]];
              }
          }
        [client waitUntilIdle: 20.0];
      }
    }

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: browsing")

  [pool release];
  return 0;
}
