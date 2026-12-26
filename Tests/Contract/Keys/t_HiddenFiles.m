/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_HiddenFiles.m - View > Show Hidden Files and its key, Command-Shift-period
 * (S-CORE-011).  One setting for the whole application: every folder window,
 * in every view, and the desktop show or hide dot files together, the item's
 * title names what choosing it does, and the choice is kept in
 * GSFileBrowserHideDotFiles.  The old application has no such item and its
 * key only says "not implemented" in a modal alert, so on it the test ends
 * after the menu check. */

#import "ViewersCommon.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static WTPClient *client;

static BOOL Has(NSNumber *w, NSString *name)
{
  return [[client itemNamesInWindow: w] containsObject: name];
}

/* The title of the item, or nil when the View menu has none. */
static NSString *ItemTitle(void)
{
  NSArray *items = ShMenu(client, @"View");
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];
      NSString *path = [it objectForKey: WTPMenuPath];

      if ([path isEqual: @"View > Show Hidden Files"] || [path isEqual: @"View > Hide Hidden Files"])
        {
          return [it objectForKey: WTPMenuTitle];
        }
    }
  return nil;
}

/* The stored value as a boolean word, YES or NO: the defaults tool prints
 * the domain, the key and the value, which may be written as 1 or 0. */
static NSString *Stored(void)
{
  NSString *out = ShSh(@"defaults read org.gnustep.Workspace GSFileBrowserHideDotFiles 2>/dev/null",
                       NULL);
  NSString *value = [[[out stringByTrimmingCharactersInSet:
                             [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                        componentsSeparatedByString: @" "] lastObject];

  return [value boolValue] ? @"YES" : @"NO";
}

static void Key(NSNumber *w)
{
  VFocus(client, w);
  ShX(@"key alt+shift+period");
  [NSThread sleepForTimeInterval: 0.8];
  [client waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: Show Hidden Files")
    NSString *root, *sub, *desktop, *deskDot, *title;
    NSNumber *a, *b, *desk = nil;
    NSArray *all;
    NSUInteger i;
    BOOL shown;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"hiddenfiles");
    VTouch(root, @".dotfile");
    VTouch(root, @"plain.txt");
    VMkdir(root, @".dotdir");
    sub = VMkdir(root, @"sub");
    VTouch(sub, @".inner");
    VTouch(sub, @"x.txt");
    desktop = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"];
    [[NSFileManager defaultManager] createDirectoryAtPath: desktop
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    deskDot = VTouch(desktop, @".wtp-hiddenfiles");
    all = ShWindowsOfKind(client, WTPKindDesktop);
    for (i = 0; i < [all count]; i++)
      {
        desk = [[all objectAtIndex: i] objectForKey: WTPWindowNumber];
      }

    a = VOpen(client, root, YES);
    b = VOpen(client, sub, YES);
    [client.app setViewType: WTPViewTypeList ofWindow: b];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, Has(a, @"plain.txt") && Has(b, @"x.txt")), "the fixture folders are shown")
    shown = Has(a, @".dotfile");
    PASS(Has(a, @".dotdir") == shown && Has(b, @".inner") == shown,
         "dot files and dot folders are shown or hidden alike in every window")

    title = ItemTitle();
    WTP_PASS_FIXED(title != nil, "LOG-05", "the View menu has an item for hidden files");
    if (title != nil)
      {
        PASS([title isEqual: shown ? @"Hide Hidden Files" : @"Show Hidden Files"],
             "its title names what choosing it does (%s)", [title UTF8String])

        /* The real key: Command is the left Alt key; Shift makes the period
         * key type ">", which must still be the item's. */
        Key(a);
        PASS(VPOLL(5.0, Has(a, @".dotfile") == !shown && Has(a, @".dotdir") == !shown),
             "Command-Shift-period %s dot files in the window in front", shown ? "hides" : "shows")
        PASS(VPOLL(5.0, Has(b, @".inner") == !shown),
             "and in every other window, in the list view too")
        if (desk != nil)
          {
            PASS(VPOLL(5.0, Has(desk, [deskDot lastPathComponent]) == !shown),
                 "and on the desktop")
          }
        PASS([ItemTitle() isEqual: !shown ? @"Hide Hidden Files" : @"Show Hidden Files"],
             "the item's title follows")
        PASS([Stored() isEqual: shown ? @"YES" : @"NO"],
             "the choice is kept in GSFileBrowserHideDotFiles (%s)", [Stored() UTF8String])

        [client.app setViewType: WTPViewTypeColumn ofWindow: a];
        [client waitUntilIdle: 20.0];
        PASS(VPOLL(5.0, Has(a, @".dotfile") == !shown), "the column view follows as well")

        /* The menu item does the same, back again. */
        PASS(VMenu(client, [NSString stringWithFormat: @"View > %@", ItemTitle()]),
             "the menu item is performed")
        PASS(VPOLL(5.0, Has(a, @".dotfile") == shown && Has(b, @".inner") == shown),
             "choosing the item puts every window back")
        PASS([Stored() isEqual: !shown ? @"YES" : @"NO"],
             "and the setting with them")

        /* Command-period without Shift is not the item's. */
        VFocus(client, a);
        ShX(@"key alt+period");
        [NSThread sleepForTimeInterval: 0.8];
        [client waitUntilIdle: 20.0];
        PASS(Has(a, @".dotfile") == shown, "Command-period alone changes nothing")
      }

    VCloseAllUnder(client, root);
    VRemove(root);
    [[NSFileManager defaultManager] removeItemAtPath: deskDot error: NULL];
  END_SET("Keys: Show Hidden Files")

  [pool release];
  return 0;
}
