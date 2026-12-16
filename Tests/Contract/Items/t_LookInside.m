/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInside.m - the Look Inside panel follows the selection of the
 * window it was opened from (a folder window or the desktop), and arrow keys
 * typed in the panel move that selection (Q-C-0207). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"

static NSArray *selectedNames(WTPClient *client, NSNumber *win)
{
  NSArray *items = [NSArray arrayWithArray: [client.app itemsInWindow: win]];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary: [items objectAtIndex: i]];

      if ([[d objectForKey: WTPItemSelected] boolValue])
        {
          [out addObject: [d objectForKey: WTPItemName]];
        }
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: Look Inside")
    NSString *root;
    NSNumber *win, *panel = nil;
    NSArray *before = [NSArray arrayWithArray: [NSArray array]], *after, *known;
    NSDictionary *answer;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"lookinside");
    ItemsMakeFiles(root, 4);
    win = ItemsOpen(client, root);
    [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    known = [NSArray arrayWithArray: [client.app windows]];
    answer = [client.app performMenuItem: @"File > Look Inside"];
    PASS([WTPClient succeeded: answer], "File > Look Inside is performed (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];
    {
      NSArray *ws = [NSArray arrayWithArray: [client.app windows]];

      for (i = 0; i < [ws count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindOther] &&
              [[d objectForKey: WTPWindowTitle] isEqual: @"f001.txt"])
            {
              panel = [d objectForKey: WTPWindowNumber];
            }
        }
    }
    (void)known;
    PASS(panel != nil, "the Look Inside panel opens, titled with the selected item")
    if (panel == nil)
      {
        ItemsClose(client, win);
        SKIP("no Look Inside panel to type into")
      }
    before = selectedNames(client, win);
    PASS([before isEqual: [NSArray arrayWithObject: @"f001.txt"]], "the source window selects f001.txt (%s)", WTPStr(before))
    usleep(500000);
    [client.app typeKeys: @"{right}" inWindow: panel];
    [client waitUntilIdle: 20.0];
    after = selectedNames(client, win);
    PASS([after count] == 1 && ![after isEqual: before],
         "Q-C-0207 an arrow key typed in the panel moves the selection of the source window (%s)", WTPStr(after))
    [client.app closeWindow: panel];
    [client waitUntilIdle: 20.0];
    ItemsClose(client, win);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Items: Look Inside")

  START_SET("S-LOOK-002 Option-Space opens Look Inside in full screen")
    NSString *root;
    NSNumber *win, *panel = nil, *desk = nil;
    NSArray *ws;
    NSRect panelFrame = NSZeroRect, deskFrame = NSZeroRect;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = ItemsTempRoot(@"lookinsidefull");
    ItemsMakeFiles(root, 2);
    win = ItemsOpen(client, root);
    [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    [client.app typeKeys: @"{alt+space}" inWindow: win];
    [client waitUntilIdle: 20.0];
    usleep(500000);
    ws = [NSArray arrayWithArray: [client.app windows]];
    for (i = 0; i < [ws count]; i++)
      {
        NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: i]];

        if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindOther] &&
            [[d objectForKey: WTPWindowTitle] isEqual: @"f001.txt"])
          {
            panel = [d objectForKey: WTPWindowNumber];
            panelFrame = NSRectFromString([d objectForKey: WTPWindowFrame]);
          }
        if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
          {
            desk = [d objectForKey: WTPWindowNumber];
            deskFrame = NSRectFromString([d objectForKey: WTPWindowFrame]);
          }
      }
    WTP_PASS_FIXED(panel != nil && desk != nil && NSWidth(panelFrame) >= NSWidth(deskFrame) - 2
                   && NSHeight(panelFrame) >= NSHeight(deskFrame) - 2,
                   "S-LOOK-002", "the panel opens on the selection covering the screen (%s)",
                   WTPStr(NSStringFromRect(panelFrame)));
    if (panel != nil)
      {
        [client.app closeWindow: panel];
        [client waitUntilIdle: 20.0];
      }
    ItemsClose(client, win);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-LOOK-002 Option-Space opens Look Inside in full screen")

  START_SET("Items: Look Inside on the desktop")
    NSString *desk = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"];
    NSString *name = @"wtp-lookinside.txt", *other = @"wtp-lookinside2.txt";
    NSNumber *dn = nil, *lp = nil;
    NSArray *ws, *b, *a;
    NSUInteger j;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [[NSFileManager defaultManager] createDirectoryAtPath: desk
                              withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite([desk stringByAppendingPathComponent: name], @"one");
    ItemsWrite([desk stringByAppendingPathComponent: other], @"two");
    [NSThread sleepForTimeInterval: 1.5];
    [client waitUntilIdle: 10.0];
    ws = [NSArray arrayWithArray: [client.app windows]];
    for (j = 0; j < [ws count]; j++)
      {
        NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: j]];

        if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
          {
            dn = [d objectForKey: WTPWindowNumber];
          }
      }
    PASS(dn != nil, "there is a desktop window")
    if (dn != nil)
      {
        [client.app selectItems: [NSArray arrayWithObject: name] inWindow: dn];
        [client waitUntilIdle: 10.0];
        b = selectedNames(client, dn);
        PASS([b isEqual: [NSArray arrayWithObject: name]], "the desktop selects the item (%s)", WTPStr(b))
        [client.app performMenuItem: @"File > Look Inside"];
        [client waitUntilIdle: 20.0];
        ws = [NSArray arrayWithArray: [client.app windows]];
        for (j = 0; j < [ws count]; j++)
          {
            NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: j]];

            if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindOther] &&
                [[d objectForKey: WTPWindowTitle] isEqual: name])
              {
                lp = [d objectForKey: WTPWindowNumber];
              }
          }
        PASS(lp != nil, "the Look Inside panel opens for a desktop item")
        if (lp != nil)
          {
            usleep(500000);
            [client.app typeKeys: @"{right}" inWindow: lp];
            [client waitUntilIdle: 20.0];
            a = selectedNames(client, dn);
            WTP_PASS_FIXED([a count] == 1 && ![a isEqual: b], "Q-C-0207",
                           "an arrow key typed in the panel moves the desktop selection (%s)", WTPStr(a));
            [client.app closeWindow: lp];
            [client waitUntilIdle: 20.0];
          }
      }
    [[NSFileManager defaultManager] removeItemAtPath: [desk stringByAppendingPathComponent: name] error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: [desk stringByAppendingPathComponent: other] error: NULL];
  END_SET("Items: Look Inside on the desktop")

  [pool release];
  return 0;
}
