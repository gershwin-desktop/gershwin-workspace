/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Administrator.m - an operation on an item the user may not change asks
 * whether to go on as an administrator before anything moves, and Cancel
 * leaves everything where it was (S-OPS-012).  The test never answers
 * Authenticate: nothing here runs as root. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#include <sys/stat.h>

static NSNumber *AModal(WTPClient *c, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = [NSArray arrayWithArray: [c.app windows]];
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [all objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [d objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Items: an item the user may not change")
    NSString *root, *locked, *item, *trash;
    NSNumber *w, *modal;
    BOOL cancelled = NO;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (geteuid() == 0)
      {
        SKIP("permissions do not bind root")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"admin");
    locked = [root stringByAppendingPathComponent: @"locked"];
    item = [locked stringByAppendingPathComponent: @"kept.txt"];
    trash = [[NSHomeDirectory() stringByAppendingPathComponent: @".Trash"]
               stringByAppendingPathComponent: @"kept.txt"];
    [fm removeItemAtPath: trash error: NULL];
    [fm createDirectoryAtPath: locked withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(item, @"k");
    /* The folder cannot lose its item: Move to Trash needs more rights. */
    chmod([locked fileSystemRepresentation], 0555);
    w = ItemsOpen(client, locked);
    [client.app selectItems: [NSArray arrayWithObject: @"kept.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout: 4.0];
    NS_DURING
      [client.app performMenuItem: @"File > Move to Trash"];
    NS_HANDLER
    NS_ENDHANDLER
    [[(NSDistantObject *)client.app connectionForProxy] setReplyTimeout: 60.0];

    modal = AModal(client, 5.0);
    if (modal != nil)
      {
        cancelled = [WTPClient succeeded: [client.app pressButton: @"Cancel" inWindow: modal]];
        if (!cancelled)
          {
            [client.app pressButton: @"OK" inWindow: modal];
          }
      }
    WTP_PASS_FIXED(cancelled, "S-OPS-012",
                   "Move to Trash of an item the user may not change asks to authenticate, with Cancel");
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    PASS([fm fileExistsAtPath: item] && ![fm fileExistsAtPath: trash],
         "S-OPS-012 after Cancel the item stays where it was and nothing reaches the Trash")
    modal = AModal(client, 1.0);
    WTP_PASS_FIXED(modal == nil, "S-OPS-012", "Cancel ends the operation without an error message");
    if (modal != nil)
      {
        [client.app pressButton: @"OK" inWindow: modal];
      }

    ItemsClose(client, w);
    chmod([locked fileSystemRepresentation], 0755);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: an item the user may not change")

  [pool release];
  return 0;
}
