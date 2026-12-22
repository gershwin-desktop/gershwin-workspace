/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Desktop.m - the desktop window: Q-B-0098 (root and volumes first),
 * Q-B-0203 (desktop icons behave like icons in a viewer). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("desktop")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *desk = [ShHome() stringByAppendingPathComponent: @"Desktop"];
    NSArray *desks;
    NSNumber *dn;
    NSArray *items;
    NSUInteger i;
    NSMutableArray *names = [NSMutableArray array];

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    ShWrite([desk stringByAppendingPathComponent: @"wtp-zzz.txt"], @"z");
    ShWrite([desk stringByAppendingPathComponent: @"wtp-aaa.txt"], @"a");
    [NSThread sleepForTimeInterval: 1.5];
    [client waitUntilIdle: 10.0];
    desks = ShWindowsOfKind(client, WTPKindDesktop);
    PASS([desks count] == 1, "there is one desktop window")
    dn = [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber];
    items = ShItems(client, dn);
    for (i = 0; i < [items count]; i++)
      {
        [names addObject: [[items objectAtIndex: i] objectForKey: WTPItemName]];
      }
    PASS([items count] > 0, "the desktop window lists its items (the root disk and the files on it)")
    if ([items count] == 0)
      {
        [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-aaa.txt"] error: NULL];
        [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-zzz.txt"] error: NULL];
        SKIP("without items there is nothing more to check on the desktop (Q-B-0098, Q-B-0203)")
      }
    PASS([names containsObject: @"wtp-aaa.txt"] && [names containsObject: @"wtp-zzz.txt"],
         "files placed in the Desktop folder show on the desktop")

    /* Q-B-0098 */
    {
      NSUInteger firstFile = NSNotFound, lastVolume = NSNotFound;

      for (i = 0; i < [items count]; i++)
        {
          NSString *p = [[items objectAtIndex: i] objectForKey: WTPItemPath];
          BOOL isFile = [p hasPrefix: desk];

          if (isFile && firstFile == NSNotFound)
            {
              firstFile = i;
            }
          if (!isFile)
            {
              lastVolume = i;
            }
        }
      PASS(firstFile != NSNotFound && (lastVolume == NSNotFound || lastVolume < firstFile),
           "Q-B-0098 the root and mounted volumes come before the files of the Desktop folder")
    }

    /* Q-B-0203 */
    {
      NSDictionary *it = ShItemNamed(client, dn, @"wtp-aaa.txt");

      PASS(it != nil && [[it objectForKey: WTPItemIconFrame] length] > 0
               && [[it objectForKey: WTPItemLabelFrame] length] > 0,
           "Q-B-0203 a desktop icon has an icon and a name label like a viewer icon")
      [client.app selectItems: [NSArray arrayWithObject: @"wtp-aaa.txt"] inWindow: dn];
      [client waitUntilIdle: 10.0];
      PASS([[ShItemNamed(client, dn, @"wtp-aaa.txt") objectForKey: WTPItemSelected] boolValue]
               && ![[ShItemNamed(client, dn, @"wtp-zzz.txt") objectForKey: WTPItemSelected] boolValue],
           "Q-B-0203 desktop icons are selected the way viewer icons are")
      [client.app performMenuItem: @"Edit > Cut"];
      [client waitUntilIdle: 10.0];
      PASS([[ShItemNamed(client, dn, @"wtp-aaa.txt") objectForKey: WTPItemDimmed] boolValue],
           "Q-B-0203 Cut dims a desktop icon as it does in a viewer")
      [client.app typeKeys: @"{escape}" inWindow: dn];
      [client waitUntilIdle: 10.0];
      PASS(![[ShItemNamed(client, dn, @"wtp-aaa.txt") objectForKey: WTPItemDimmed] boolValue],
           "Q-B-0203 Escape undims it again")
    }

    [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-aaa.txt"] error: NULL];
    [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-zzz.txt"] error: NULL];
  END_SET("desktop")

  START_SET("desktop: context menu and eject")
    NSArray *desks, *menu, *titles;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSNumber *dn, *panel = nil;
    NSDictionary *root;
    NSString *where;
    NSRect r;
    NSDate *until;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    desks = ShWindowsOfKind(client, WTPKindDesktop);
    dn = [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber];
    root = ShItemNamed(client, dn, @"System Disk");
    PASS(root != nil && [[root objectForKey: WTPItemPath] isEqual: @"/"],
         "Q-B-0107 the root disk is an icon on the desktop")
    if (root == nil)
      {
        SKIP("no root disk icon to select")
      }
    r = NSRectFromString([root objectForKey: WTPItemFrame]);
    where = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
    [client.app selectItems: [NSArray arrayWithObject: @"System Disk"] inWindow: dn];
    [client waitUntilIdle: 10.0];
    PASS([[ShItemNamed(client, dn, @"System Disk") objectForKey: WTPItemSelected] boolValue],
         "Q-B-0107 the root disk can be selected on the desktop")

    /* Q-B-0107: ejecting the root file system is refused with an alert. */
    menu = ShPlain([client.app contextMenuItemsAtPoint: where inWindow: dn]);
    titles = [menu valueForKey: WTPMenuTitle];
    PASS([titles containsObject: @"Eject"], "Q-B-0107 the context menu of the root disk offers Eject (%s)",
         WTPStr(titles))
    PASS([WTPClient succeeded: [client.app performContextMenuItem: @"Eject" atPoint: where inWindow: dn]],
         "Eject is chosen")
    until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
    while (panel == nil && [until timeIntervalSinceNow] > 0)
      {
        NSArray *modal = ShWindows(client);
        NSUInteger k;

        for (k = 0; k < [modal count]; k++)
          {
            if ([[[modal objectAtIndex: k] objectForKey: WTPWindowModal] boolValue])
              {
                panel = [[modal objectAtIndex: k] objectForKey: WTPWindowNumber];
              }
          }
        usleep(100000);
      }
    PASS(panel != nil, "Q-B-0107 ejecting the root file system raises an alert")
    if (panel != nil)
      {
        /* The theme logs the text of every alert to the application's log,
         * which the runner keeps: the disk is named as shown, never by its
         * path. */
        NSString *said = ShSh(@"grep -a 'EauAlertPanel runModal' "
                              @"\"$CONTRACT_KEEP\"/Contract-Shell-app.log | tail -n 1", NULL);
        if ([said length] > 0)
          {
            PASS([said rangeOfString: @"\"/\""].location == NSNotFound
                     && (WTPTargetIsOldApp()
                         || [said rangeOfString: @"System Disk"].location != NSNotFound),
                 "S-DESK-035 the refusal names the disk as shown (%s)", WTPStr(said))
          }
        PASS([WTPClient succeeded: [client.app pressButton: @"OK" inWindow: panel]], "the alert is answered")
      }
    /* The refusal can be followed by a second alert; whatever stays modal
     * would block every later test, so each one is answered once; a panel
     * reports itself modal until its session has ended, so pressing it again
     * would only be ignored. */
    {
      NSMutableSet *answered = [NSMutableSet set];
      BOOL stillModal = YES;

      until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
      while (stillModal && [until timeIntervalSinceNow] > 0)
        {
          NSArray *modal = ShWindows(client);
          NSUInteger k;

          stillModal = NO;
          for (k = 0; k < [modal count]; k++)
            {
              NSNumber *wn = [[modal objectAtIndex: k] objectForKey: WTPWindowNumber];

              if ([[[modal objectAtIndex: k] objectForKey: WTPWindowModal] boolValue])
                {
                  stillModal = YES;
                  if (![answered containsObject: wn])
                    {
                      [answered addObject: wn];
                      [client.app pressButton: @"OK" inWindow: wn];
                    }
                }
            }
          usleep(200000);
        }
      PASS(!stillModal, "Q-B-0107 no alert stays open after the refusal is answered")
    }
    [client waitUntilIdle: 10.0];
    PASS(ShItemNamed(client, dn, @"System Disk") != nil, "the root disk is still on the desktop")

    /* Q-B-0089: the window context menu names clean-up and label. */
    [client.app selectItems: [NSArray array] inWindow: dn];
    where = NSStringFromPoint(NSMakePoint(NSMinX(r) - 200, NSMidY(r) - 150));
    titles = [ShPlain([client.app contextMenuItemsAtPoint: where inWindow: dn]) valueForKey: WTPMenuTitle];
    PASS([titles containsObject: @"Clean Up"] && [titles containsObject: @"Clean Up By"],
         "Q-B-0089 the context menu of empty desktop space has the clean-up submenus (%s)", WTPStr(titles))
    /* ...and so does the context menu of a folder window. */
    {
      NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                  [NSString stringWithFormat: @"wtp-ctx-%d", (int)getpid()]];
      NSDictionary *a;
      NSNumber *vw;
      NSRect vf;

      [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
      ShWrite([dir stringByAppendingPathComponent: @"a.txt"], @"a");
      a = [client.app openFolder: [dir stringByResolvingSymlinksInPath] newBrowser: YES];
      [client waitUntilIdle: 10.0];
      vw = [a objectForKey: WTPKeyWindow];
      [client.app setViewType: WTPViewTypeIcon ofWindow: vw];
      [client waitUntilIdle: 10.0];
      vf = NSRectFromString([ShPlain([client windowNumbered: vw]) objectForKey: WTPWindowFrame]);
      r = NSRectFromString([ShItemNamed(client, vw, @"a.txt") objectForKey: WTPItemFrame]);
      titles = [ShPlain([client.app contextMenuItemsAtPoint:
                                      NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))
                                                   inWindow: vw]) valueForKey: WTPMenuTitle];
      PASS([titles containsObject: @"Label"],
           "Q-B-0089 the context menu of an icon in a folder window has the Label submenu (%s)",
           WTPStr(titles))
      titles = [ShPlain([client.app contextMenuItemsAtPoint:
                                      NSStringFromPoint(NSMakePoint(NSMaxX(vf) - 30, NSMinY(vf) + 50))
                                                   inWindow: vw]) valueForKey: WTPMenuTitle];
      PASS([titles containsObject: @"Clean Up"] && [titles containsObject: @"Clean Up By"],
           "Q-B-0089 the context menu of empty space in a folder window has the clean-up submenus (%s)",
           WTPStr(titles))
      [client.app closeWindow: vw];
      [client waitUntilIdle: 10.0];
      [fm removeItemAtPath: dir error: NULL];
    }
  END_SET("desktop: context menu and eject")

  [pool release];
  return 0;
}
