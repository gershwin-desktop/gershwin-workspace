/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_BusyItems.m - the items of a running copy are drawn dimmed and are
 * not dragged until it ends (S-OPS-007a).  The copy is held running by
 * the question about a folder of the same name in the destination, which
 * is answered with Skip at the end.  The earlier application dims nothing
 * and drags them, although it was meant to (its locked items). */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"

static BOOL Dimmed(WTPClient *c, NSString *name, NSNumber *window)
{
  return [[ItemsItem(c, name, window) objectForKey: WTPItemDimmed] boolValue];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: the items of a running copy are dimmed")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *src, *dst, *elsewhere;
    NSNumber *ws, *wd, *panel;
    NSDictionary *answer;
    NSArray *views = [NSArray arrayWithObjects: WTPViewTypeIcon, WTPViewTypeList,
                              WTPViewTypeColumn, nil];
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    root = ItemsTempRoot(@"busy");
    src = [root stringByAppendingPathComponent: @"src"];
    dst = [root stringByAppendingPathComponent: @"dst"];
    elsewhere = [root stringByAppendingPathComponent: @"elsewhere"];
    [fm createDirectoryAtPath: [src stringByAppendingPathComponent: @"A"]
        withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: [dst stringByAppendingPathComponent: @"A"]
        withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: elsewhere withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite([src stringByAppendingPathComponent: @"A/new.txt"], @"new");
    ItemsWrite([src stringByAppendingPathComponent: @"other.txt"], @"other");
    ItemsWrite([dst stringByAppendingPathComponent: @"old.txt"], @"old");
    ws = ItemsOpen(client, src);
    wd = ItemsOpen(client, dst);
    PASS(ws != nil && wd != nil, "both folders open")
    PASS(!Dimmed(client, @"A", ws) && !Dimmed(client, @"A", wd), "nothing is dimmed before the copy")

    answer = [client.app dragItems: [NSArray arrayWithObject: @"A"]
                          inWindow: ws
                            toPath: dst
                         modifiers: @"alt"];
    PASS([WTPClient succeeded: answer], "the folder is copied onto the folder of the same name (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    panel = ItemsModalPanel(client, 10.0);
    PASS(panel != nil, "the copy asks about the folder of the same name")
    /* Longer than an operation may take before its items dim. */
    usleep(1500000);

    for (i = 0; i < [views count]; i++)
      {
        NSString *view = [views objectAtIndex: i];

        [client.app setViewType: view ofWindow: ws];
        [client.app setViewType: view ofWindow: wd];
        WTP_PASS_FIXED(ITEMS_WAIT(Dimmed(client, @"A", ws), 5.0), "S-OPS-007a",
                       "the item being copied is dimmed in the %s view", [view UTF8String]);
        WTP_PASS_FIXED(Dimmed(client, @"A", wd), "S-OPS-007a",
                       "the item it is copied onto is dimmed in the %s view", [view UTF8String]);
        PASS(!Dimmed(client, @"other.txt", ws) && !Dimmed(client, @"old.txt", wd),
             "the other items of both folders are not dimmed in the %s view", [view UTF8String])
      }
    [client.app setViewType: WTPViewTypeIcon ofWindow: ws];

    answer = [client.app dragItems: [NSArray arrayWithObject: @"A"]
                          inWindow: ws
                            toPath: elsewhere
                         modifiers: @"alt"];
    WTP_PASS_FIXED(![WTPClient succeeded: answer], "S-OPS-007a",
                   "the item being copied is not dragged elsewhere");
    answer = [client.app dragItems: [NSArray arrayWithObject: @"other.txt"]
                          inWindow: ws
                            toPath: elsewhere
                         modifiers: @"alt"];
    PASS([WTPClient succeeded: answer], "another item of its folder is (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))

    if (panel != nil)
      {
        PASS([WTPClient succeeded: [client.app pressButton: @"Skip" inWindow: panel]],
             "the question is answered with Skip")
      }
    PASS(ITEMS_WAIT([[NSArray arrayWithArray: [client.app operations]] count] == 0, 20.0),
         "the operations end")
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT(!Dimmed(client, @"A", ws) && !Dimmed(client, @"A", wd), 5.0),
         "S-OPS-007a once the copy has ended its items are drawn plainly again")
    PASS(ITEMS_WAIT([fm fileExistsAtPath: [elsewhere stringByAppendingPathComponent: @"other.txt"]],
                    10.0),
         "the other item was copied")

    ItemsClose(client, ws);
    ItemsClose(client, wd);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: the items of a running copy are dimmed")

  [pool release];
  return 0;
}
