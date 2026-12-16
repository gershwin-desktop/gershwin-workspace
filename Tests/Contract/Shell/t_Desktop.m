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
    if ([items count] == 0)
      {
        [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-aaa.txt"] error: NULL];
        [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-zzz.txt"] error: NULL];
        SKIP("needs WTP: itemsInWindow: answers nothing for the desktop window (Q-B-0098, Q-B-0203)")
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

  [pool release];
  return 0;
}
