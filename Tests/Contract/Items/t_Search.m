/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Search.m - File > Find turns the folder window into a search of that
 * folder; typing a name searches after a pause (Q-C-0171), internal
 * metadata files never show up (Q-C-0172), and the walk runs in a separate
 * tool so the window stays responsive (Q-C-0173). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"
#import "WTPExpect.h"

static NSNumber *startSearch(WTPClient *client, NSString *root)
{
  NSNumber *win = ItemsOpen(client, root);

  [client.app performMenuItem: @"File > Find"];
  [client waitUntilIdle: 20.0];
  return win;
}

static BOOL searchToolRuns(void)
{
  NSArray *pids = [[NSFileManager defaultManager] contentsOfDirectoryAtPath: @"/proc" error: NULL];
  NSUInteger i;

  for (i = 0; i < [pids count]; i++)
    {
      NSString *comm = [NSString stringWithContentsOfFile: [NSString stringWithFormat: @"/proc/%@/comm", [pids objectAtIndex: i]]
                                                 encoding: NSUTF8StringEncoding
                                                    error: NULL];

      if ([comm hasPrefix: @"searchtool"])
        {
          return YES;
        }
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: search")
    NSString *root;
    NSNumber *win;
    NSArray *names, *want = [NSArray arrayWithObjects: @"alpha.txt", @"alphabet.txt", nil];

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    /* Q-C-0171 */
    root = ItemsTempRoot(@"search");
    ItemsWrite([root stringByAppendingPathComponent: @"alpha.txt"], @"1");
    ItemsWrite([root stringByAppendingPathComponent: @"alphabet.txt"], @"1");
    ItemsWrite([root stringByAppendingPathComponent: @"beta.txt"], @"1");
    win = startSearch(client, root);
    PASS([[[client windowNumbered: win] objectForKey: WTPWindowTitle] hasPrefix: @"Searching"],
         "File > Find turns the window into a search (%s)", WTPStr([[client windowNumbered: win] objectForKey: WTPWindowTitle]))
    [client.app typeKeys: @"alp" inWindow: win];
    usleep(150000);
    PASS([ItemsNames(client, win) count] == 0, "Q-C-0171 nothing is searched while the typing goes on (150 ms after the key)")
    usleep(200000);
    [client.app typeKeys: @"h" inWindow: win];
    usleep(250000);
    PASS([ItemsNames(client, win) count] == 0,
         "Q-C-0171 each key restarts the pause: 450 ms after the first key, 250 ms after the last, still nothing")
    PASS(ITEMS_WAIT([ItemsNames(client, win) count] > 0, 5.0), "Q-C-0171 the search runs once the typing pauses")
    [client waitUntilIdle: 20.0];
    names = [ItemsNames(client, win) sortedArrayUsingSelector: @selector(compare:)];
    PASS([names isEqual: want],
         "Q-C-0171 one search for the final text finds exactly its matches (%s)", WTPStr(names))

    /* S-SRCH-006, S-SRCH-402: a list of results is not a folder. */
    {
      NSString *outside = ItemsTempRoot(@"searchdrop");
      NSString *dropped = [outside stringByAppendingPathComponent: @"incoming.txt"];
      NSDictionary *answer;

      ItemsWrite(dropped, @"1");
      answer = [client.app dropPayload: [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: dropped]
                                                                    forKey: WTPDropPaths]
                              inWindow: win
                               atPoint: @""];
      usleep(500000);
      [client waitUntilIdle: 20.0];
      WTP_PASS_FIXED(![WTPClient succeeded: answer]
                     && [[NSFileManager defaultManager] fileExistsAtPath: dropped]
                     && ![[NSFileManager defaultManager] fileExistsAtPath:
                            [root stringByAppendingPathComponent: @"incoming.txt"]],
                     "S-SRCH-402", "a file dropped into the results is refused and stays where it was (%s)",
                     WTPStr(answer));
      [[NSFileManager defaultManager] removeItemAtPath: outside error: NULL];
    }
    ItemsClose(client, win);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];

    /* Q-C-0172 */
    root = ItemsTempRoot(@"searchmeta");
    ItemsWrite([root stringByAppendingPathComponent: @"report.txt"], @"1");
    ItemsWrite([root stringByAppendingPathComponent: @"._report.txt"], @"1");
    ItemsWrite([root stringByAppendingPathComponent: @".DS_Store"], @"1");
    win = startSearch(client, root);
    [client.app typeKeys: @"report" inWindow: win];
    ITEMS_WAIT([ItemsNames(client, win) count] > 0, 5.0);
    [client waitUntilIdle: 20.0];
    names = ItemsNames(client, win);
    PASS([names isEqual: [NSArray arrayWithObject: @"report.txt"]],
         "Q-C-0172 the AppleDouble sidecar is left out of the result (%s)", WTPStr(names))
    ItemsClose(client, win);
    win = startSearch(client, root);
    [client.app typeKeys: @"DS_Store" inWindow: win];
    usleep(1500000);
    [client waitUntilIdle: 20.0];
    PASS([ItemsNames(client, win) count] == 0, "Q-C-0172 the folder store file is left out of the result (%s)", WTPStr(ItemsNames(client, win)))
    ItemsClose(client, win);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];

    /* Q-C-0173: a long walk runs in the search tool and never stalls the window. */
    if (![[NSFileManager defaultManager] fileExistsAtPath: @"/proc/self/comm"])
      {
        SKIP("Q-C-0173 looks for the search tool process through /proc")
      }
    {
      NSDate *start;
      BOOL seen = NO;
      double worst = 0;
      int polls = 0;

      win = startSearch(client, @"/usr");
      [client.app typeKeys: @"zzzqqqnomatchzzz" inWindow: win];
      start = [NSDate date];
      while ([start timeIntervalSinceNow] > -6.0 && !(seen && polls > 20))
        {
          NSDate *t = [NSDate date];
          double dt;

          [client.app windows];
          dt = -[t timeIntervalSinceNow];
          worst = dt > worst ? dt : worst;
          polls++;
          seen = seen || searchToolRuns();
          usleep(25000);
        }
      PASS(seen, "Q-C-0173 the walk runs in a separate searchtool process")
      PASS(worst < 1.0, "Q-C-0173 the application answers while the walk runs (slowest answer %.3f s)", worst)
      ItemsClose(client, win);
    }
  END_SET("Items: search")

  [pool release];
  return 0;
}
