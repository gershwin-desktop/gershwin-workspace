/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ViewToggles.m - View menu state that has to follow what the user just
 * did: Show View Options reads Hide View Options while the panel is up, in
 * the View menu and in the empty-space context menu (S-PREF-300). */

#import "ViewersCommon.h"

static BOOL TMenuHas(NSArray *menu, NSString *title)
{
  NSUInteger i;

  for (i = 0; i < [menu count]; i++)
    {
      if ([[[menu objectAtIndex: i] objectForKey: WTPMenuTitle] isEqual: title])
        {
          return YES;
        }
    }
  return NO;
}

static NSNumber *TPanel(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowTitle] rangeOfString: @"View Options"].location != NSNotFound)
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

/* A point in the window's empty space below and right of the items. */
static NSString *TEmptySpace(WTPClient *c, NSNumber *w)
{
  NSRect f = VFrame(c, w);

  return NSStringFromPoint(NSMakePoint(NSMaxX(f) - 30, NSMinY(f) + 50));
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: Show View Options becomes Hide View Options")
    NSString *root, *d;
    NSNumber *w;
    NSArray *menu;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"viewtoggles");
    d = VMkdir(root, @"Panel");
    VTouch(d, @"one.txt");
    w = VOpen(client, d, YES);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    VFocus(client, w);
    PASS([client menuItem: @"View > Show View Options"] != nil
         && [client menuItem: @"View > Hide View Options"] == nil,
         "S-PREF-300 with the panel away the item reads Show View Options")
    VMenu(client, @"View > Show View Options");
    VPOLL(5.0, TPanel(client) != nil);
    PASS(TPanel(client) != nil, "the panel is up")
    VFocus(client, w);
    PASS([client menuItem: @"View > Hide View Options"] != nil
         && [client menuItem: @"View > Show View Options"] == nil,
         "S-PREF-300 with the panel up the View menu reads Hide View Options")
    menu = [client.app contextMenuItemsAtPoint: TEmptySpace(client, w) inWindow: w];
    PASS(TMenuHas(menu, @"Hide View Options") && !TMenuHas(menu, @"Show View Options"),
         "S-PREF-300 and so does the empty-space context menu")
    VFocus(client, w);
    PASS(VMenu(client, @"View > Hide View Options"), "Hide View Options can be chosen")
    VPOLL(5.0, TPanel(client) == nil);
    PASS(TPanel(client) == nil, "S-PREF-300 Hide View Options puts the panel away")
    PASS([client menuItem: @"View > Show View Options"] != nil,
         "S-PREF-300 and the item reads Show View Options again")
    VClose(client, w);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: Show View Options becomes Hide View Options")

  [pool release];
  return 0;
}
