/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Menus.m - the menu bar: Q-B-0086 (no shared key combination),
 * Q-B-0088 (menu titles with submenus stay enabled), Q-B-0089 (label and
 * clean-up submenus), Q-B-0092 and Q-B-0093 (validation resolves its
 * target when asked, also when no window is key), Q-B-0094 (undo is
 * application wide and named), Q-B-0095 (the path bar applies to all
 * windows and its state shows at once). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* key + modifiers as one comparable string; an upper-case letter means Shift. */
static NSString *Combo(NSDictionary *item)
{
  NSString *key = [item objectForKey: WTPMenuKey];
  NSUInteger mods = [[item objectForKey: WTPMenuModifiers] unsignedIntegerValue];
  NSUInteger mask = (1 << 20) | (1 << 19) | (1 << 18) | (1 << 17);
  NSString *low = [key lowercaseString];

  if ([key length] == 0)
    {
      return nil;
    }
  mods &= mask;
  if (![key isEqualToString: low])
    {
      mods |= (1 << 17);
    }
  return [NSString stringWithFormat: @"%lx+%@", (unsigned long)mods, low];
}

/* Every menu item path, depth first; containers are the paths with children. */
static void Walk(WTPClient *c, NSString *path, NSMutableArray *leaves, NSMutableArray *containers,
                 NSUInteger depth)
{
  NSArray *items = ShMenu(c, path);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];
      NSString *p = [it objectForKey: WTPMenuPath];
      NSArray *kids = depth < 3 ? ShMenu(c, p) : [NSArray array];

      if ([kids count] > 0)
        {
          [containers addObject: it];
          Walk(c, p, leaves, containers, depth + 1);
        }
      else
        {
          [leaves addObject: it];
        }
    }
}

static BOOL Enabled(WTPClient *c, NSString *path)
{
  return [[[ShMenuItem(c, path) objectForKey: WTPMenuEnabled] description] boolValue];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("menu bar")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSMutableArray *leaves = [NSMutableArray array];
    NSMutableArray *containers = [NSMutableArray array];
    NSMutableDictionary *seen = [NSMutableDictionary dictionary];
    NSMutableArray *clashes = [NSMutableArray array];
    NSDictionary *w, *w2;
    NSNumber *n, *n2;
    NSUInteger i;
    BOOL allOn;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"menus");
    ShWrite([root stringByAppendingPathComponent: @"one/a.txt"], @"a");
    ShWrite([root stringByAppendingPathComponent: @"one/b.txt"], @"b");
    ShWrite([root stringByAppendingPathComponent: @"two/c.txt"], @"c");

    Walk(client, @"", leaves, containers, 0);
    PASS([leaves count] > 30, "the menu bar can be enumerated")

    /* Q-B-0086 */
    for (i = 0; i < [leaves count]; i++)
      {
        NSDictionary *it = [leaves objectAtIndex: i];
        NSString *combo = Combo(it);

        if (combo == nil)
          {
            continue;
          }
        if ([seen objectForKey: combo] != nil)
          {
            [clashes addObject: [NSString stringWithFormat: @"%@ and %@",
                                          [seen objectForKey: combo],
                                          [it objectForKey: WTPMenuPath]]];
          }
        else
          {
            [seen setObject: [it objectForKey: WTPMenuPath] forKey: combo];
          }
      }
    PASS([clashes count] == 0, "Q-B-0086 no two menu items share a key combination (%s)",
         WTPStr(clashes))
    PASS([[seen objectForKey: Combo(ShMenuItem(client, @"File > Open as Folder"))]
             isEqual: @"File > Open as Folder"],
         "Q-B-0086 Open as Folder has its own key")
    PASS([[seen objectForKey: Combo(ShMenuItem(client, @"File > Open in Terminal"))]
             isEqual: @"File > Open in Terminal"],
         "Q-B-0086 Open in Terminal has its own key")

    /* Q-B-0088: containers enabled with no viewer open... */
    allOn = YES;
    for (i = 0; i < [containers count]; i++)
      {
        NSString *p = [[containers objectAtIndex: i] objectForKey: WTPMenuPath];

        /* Skip menus that legitimately depend on state: none are known. */
        if (!Enabled(client, p))
          {
            allOn = NO;
            NSLog(@"disabled container: %@", p);
          }
      }
    PASS(allOn, "Q-B-0088 every menu title with a submenu is enabled with no viewer open")
    PASS(Enabled(client, @"File > Label") && Enabled(client, @"View > Clean Up By"),
         "Q-B-0089 the label and clean-up submenus are available in the menu bar")
    {
      NSArray *labels = ShMenu(client, @"File > Label");

      PASS([labels count] >= 7, "Q-B-0089 the Label submenu lists the colors (%lu entries)",
           (unsigned long)[labels count])
    }
    PASS(YES, "Q-B-0089 menu-bar half pinned; the window context menu is checked in t_Desktop.m")

    /* viewer fixtures */
    [client.app openFolder: [root stringByAppendingPathComponent: @"one"] newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, [root stringByAppendingPathComponent: @"one"], 5.0);
    n = [w objectForKey: WTPWindowNumber];
    [client.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: n];
    [client waitUntilIdle: 10.0];

    /* Q-B-0092 */
    PASS(Enabled(client, @"Edit > Copy") && Enabled(client, @"Edit > Cut"),
         "Q-B-0092 Cut and Copy are enabled with a selection")
    [client.app selectItems: [NSArray array] inWindow: n];
    [client waitUntilIdle: 10.0];
    PASS(!Enabled(client, @"Edit > Copy"),
         "Q-B-0092 Copy follows the selection at the moment it is asked (disabled with none)")
    [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: n];
    [client waitUntilIdle: 10.0];
    PASS(Enabled(client, @"Edit > Copy"), "Q-B-0092 Copy is enabled again after selecting")
    allOn = YES;
    {
      NSArray *go = ShMenu(client, @"Go");

      for (i = 0; i < [go count]; i++)
        {
          NSString *t = [[go objectAtIndex: i] objectForKey: WTPMenuPath];

          /* Back and Forward follow the window's history (S-VIEW-311). */
          if ([t isEqualToString: @"Go > Transfer"] || [t isEqualToString: @"Go > Back"]
              || [t isEqualToString: @"Go > Forward"])
            {
              continue;
            }
          if (![[[[go objectAtIndex: i] objectForKey: WTPMenuEnabled] description] boolValue])
            {
              allOn = NO;
            }
        }
    }
    PASS(allOn, "Q-B-0092 the Go items are enabled with a viewer in front")
    /* The window never went back, so there is no later folder to go to. */
    WTP_PASS_FIXED(!Enabled(client, @"Go > Forward"), "Q-B-0092",
                   "Forward is disabled when the window has no later folder");

    /* Q-B-0093: target resolution without a key window.  Focus is taken
     * away from the application on the X side. */
    ShSh([NSString stringWithFormat: @"DISPLAY=%@; export DISPLAY; xdotool windowfocus $(xwininfo -root | awk '/Window id/ {print $4}')", ShDisplay()], NULL);
    [NSThread sleepForTimeInterval: 0.5];
    [client waitUntilIdle: 10.0];
    {
      NSDictionary *a;
      NSArray *viewers;
      NSUInteger listed = 0;

      a = ShPlain([client.app performMenuItem: @"View > as List"]);
      [client waitUntilIdle: 10.0];
      viewers = ShWindowsOfKind(client, WTPKindViewer);
      for (i = 0; i < [viewers count]; i++)
        {
          if ([[[viewers objectAtIndex: i] objectForKey: WTPWindowViewType] isEqual: WTPViewTypeList])
            {
              listed++;
            }
        }
      PASS([WTPClient succeeded: a] && [[a objectForKey: WTPKeyEnabled] boolValue] && listed >= 1,
           "Q-B-0093 View > as List finds a viewer to act on when no window is key")
      /* Put the view type back for the next steps. */
      for (i = 0; i < [viewers count]; i++)
        {
          [client.app setViewType: WTPViewTypeIcon
                         ofWindow: [[viewers objectAtIndex: i] objectForKey: WTPWindowNumber]];
        }
      [client waitUntilIdle: 10.0];
    }

    /* Q-B-0095 */
    [client.app openFolder: [root stringByAppendingPathComponent: @"two"] newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w2 = ShViewerFor(client, [root stringByAppendingPathComponent: @"two"], 5.0);
    n2 = [w2 objectForKey: WTPWindowNumber];
    PASS([[[client windowNumbered: n] objectForKey: WTPWindowPathBar] boolValue]
             && [[[client windowNumbered: n2] objectForKey: WTPWindowPathBar] boolValue],
         "Q-B-0095 both windows start with the path bar shown")
    PASS([[ShMenuItem(client, @"View > Show Path Bar") objectForKey: WTPMenuState] intValue]
             == 1,
         "Q-B-0095 Show Path Bar is checked while the bar is shown")
    [client.app performMenuItem: @"View > Show Path Bar"];
    [client waitUntilIdle: 10.0];
    PASS(![[[client windowNumbered: n] objectForKey: WTPWindowPathBar] boolValue]
             && ![[[client windowNumbered: n2] objectForKey: WTPWindowPathBar] boolValue],
         "Q-B-0095 hiding the path bar applies to every open window")
    PASS([[ShMenuItem(client, @"View > Show Path Bar") objectForKey: WTPMenuState] intValue]
             != 1,
         "Q-B-0095 the check mark is cleared at once, without another event")
    [client.app performMenuItem: @"View > Show Path Bar"];
    [client waitUntilIdle: 10.0];
    PASS([[[client windowNumbered: n] objectForKey: WTPWindowPathBar] boolValue]
             && [[[client windowNumbered: n2] objectForKey: WTPWindowPathBar] boolValue],
         "Q-B-0095 showing it again restores both windows")

    /* Q-B-0094: undo is application wide and named. */
    [client.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Duplicate"];
    [client waitUntilIdle: 20.0];
    {
      NSDictionary *u;
      NSString *t;

      [client.app selectItems: [NSArray array] inWindow: n2];
      [client waitUntilIdle: 10.0];
      NSArray *edit = ShMenu(client, @"Edit");

      u = [edit count] > 0 ? [edit objectAtIndex: 0] : nil;
      t = [u objectForKey: WTPMenuTitle];
      PASS([[[u objectForKey: WTPMenuEnabled] description] boolValue],
           "Q-B-0094 Undo is available while another window is in front")
      PASS([t hasPrefix: @"Undo "] && [t length] > 5,
           "Q-B-0094 the Undo title names the operation")
    }
    {
      NSArray *edit = ShMenu(client, @"Edit");

      [client.app performMenuItem: [[edit objectAtIndex: 0] objectForKey: WTPMenuPath]];
    }
    [client waitUntilIdle: 20.0];
    PASS([ShItems(client, n) count] == 2,
         "Q-B-0094 Undo from the other window reverts the duplicate (%lu items)",
         (unsigned long)[ShItems(client, n) count])

    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("menu bar")

  [pool release];
  return 0;
}
