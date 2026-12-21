/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopMenus.m - the menu commands with only the Desktop open, as the
 * old application answers them (S-DESK-033, S-DESK-034, S-DOCK-001): the
 * Desktop is where the keyboard and the menu commands go, Look Inside,
 * Find, Print, the labels and the clean-up commands are on offer with
 * nothing selected, a disk can be copied, and its Compress item names it
 * by its path. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static BOOL Enabled(WTPClient *c, NSString *path)
{
  return [[[ShMenuItem(c, path) objectForKey:WTPMenuEnabled] description] boolValue];
}

static NSString *ContextTitles(WTPClient *c, NSNumber *desktop, NSString *name)
{
  NSRect r = NSRectFromString([ShItemNamed(c, desktop, name) objectForKey:WTPItemFrame]);
  NSString *where = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));

  return [[ShPlain([c.app contextMenuItemsAtPoint:where
                                         inWindow:desktop]) valueForKey:WTPMenuTitle] description];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("desktop menus")
  NSNumber *dn;
  NSArray *panels;
  NSString *desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  NSString *active;
  NSUInteger k;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  ShWrite([desk stringByAppendingPathComponent:@"wtp-menu.txt"], @"a");
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:10.0];
  dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];

  /* A start-up alert (a nearly full disk) may be up; the commands below
   * are about the Desktop alone. */
  panels = ShWindowsOfKind(client, WTPKindPanel);
  for (k = 0; k < [panels count]; k++) {
    [client.app pressButton:@"OK" inWindow:[[panels objectAtIndex:k] objectForKey:WTPWindowNumber]];
  }
  [NSThread sleepForTimeInterval:1.0];
  [client waitUntilIdle:10.0];

  /* S-DOCK-001: the focus the window manager hands on lands on the
   * Desktop, not on the Dock, so the menu bar stays. */
  active = ShSh(
      [NSString
          stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool getactivewindow getwindowname",
                           ShDisplay()],
      NULL);
  PASS([[active stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
           isEqual:@"Desktop"],
       "S-DOCK-001 the Desktop has the focus once the start-up alert is gone (%s)", WTPStr(active))

  /* S-DESK-033: a click on the Desktop makes it the key window. */
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove 300 300 click 1",
                                  ShDisplay()],
       NULL);
  [NSThread sleepForTimeInterval:1.0];
  [client waitUntilIdle:10.0];
  WTP_PASS_FIXED([[[client windowNumbered:dn] objectForKey:WTPWindowKey] boolValue], "S-DESK-033",
                 "a click on the Desktop makes it the key window");
  PASS(Enabled(client, @"Edit > Select All"), "S-DESK-033 Select All finds the Desktop")

  /* Nothing selected. */
  [client.app selectItems:[NSArray array] inWindow:dn];
  [client waitUntilIdle:10.0];
  PASS(Enabled(client, @"File > Look Inside"),
       "S-DESK-034 Look Inside is on offer with nothing selected")
  PASS(Enabled(client, @"File > Find"), "S-DESK-034 Find is on offer with nothing selected")
  PASS(Enabled(client, @"File > Print"), "S-DESK-034 Print is on offer with nothing selected")
  PASS(Enabled(client, @"File > Get Summary Info"), "S-DESK-034 Get Summary Info is on offer")
  PASS(Enabled(client, @"File > New Folder") && Enabled(client, @"View > Clean Up"),
       "S-DESK-034 New Folder and Clean Up are on offer")
  PASS(Enabled(client, @"File > Label > Red"), "S-DESK-034 the labels are on offer")

  /* One icon selected. */
  [client.app selectItems:[NSArray arrayWithObject:@"wtp-menu.txt"] inWindow:dn];
  [client waitUntilIdle:10.0];
  PASS(Enabled(client, @"File > Look Inside") && Enabled(client, @"File > Find") &&
           Enabled(client, @"Edit > Copy") && Enabled(client, @"File > Duplicate"),
       "S-DESK-034 with a file selected Look Inside, Find, Copy and Duplicate are on offer")
  PASS(Enabled(client, @"File > Delete Immediately..."),
       "S-DESK-034 with a file selected Delete Immediately is on offer, as in a folder window")

  /* A disk selected. */
  [client.app selectItems:[NSArray arrayWithObject:@"System Disk"] inWindow:dn];
  [client waitUntilIdle:10.0];
  PASS(Enabled(client, @"Edit > Copy"), "S-DESK-034 a disk can be copied")
  PASS(Enabled(client, @"File > Look Inside") && Enabled(client, @"File > Find"),
       "S-DESK-034 Look Inside and Find are on offer with a disk selected")
  PASS(ShMenuItem(client, @"File > Compress \u201C/\u201D") != nil,
       "S-DESK-034 Compress names the root disk by its path (%s)",
       WTPStr([[ShMenu(client, @"File") valueForKey:WTPMenuTitle] description]))
  {
    NSString *titles = ContextTitles(client, dn, @"System Disk");

    PASS([titles rangeOfString:@"Copy"].location != NSNotFound,
         "S-DESK-034 the context menu of a disk offers Copy (%s)", WTPStr(titles))
  }
  [client.app selectItems:[NSArray array] inWindow:dn];
  [[NSFileManager defaultManager]
      removeItemAtPath:[desk stringByAppendingPathComponent:@"wtp-menu.txt"]
                 error:NULL];
  END_SET("desktop menus")
  [pool release];
  return 0;
}
