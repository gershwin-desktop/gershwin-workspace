/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decoration queue (S-CORE-027, S-VIEW-116; cards Q-A-0162, Q-A-0235,
 * Q-A-0255): urgent first, one request per view and item, a reload or a
 * closing view drops only its own requests. */

#import "GWDecorationQueue.h"
#import "GWItem.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface Client : NSObject <GWDecorationClient>
@property (nonatomic) int redraws;
@end

@implementation Client
- (void)decorationDidLoad
{
  self.redraws++;
}
@end

int main(void)
{
  @autoreleasepool {
    NSString *folder = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-decor-%d", getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSMutableArray *items = [NSMutableArray array];
    for (int i = 0; i < 40; i++) {
      NSString *path =
          [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", i]];
      [@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      [items addObject:[GWItem itemAtPath:path]];
    }
    GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];

    START_SET("S-CORE-027 priority and batches")
    Client *view = [[[Client alloc] init] autorelease];
    for (int i = 0; i < 40; i++) {
      [queue requestItem:[items objectAtIndex:i] forClient:view urgent:i >= 36];
    }
    PASS([queue pendingCountForClient:view] == 40, "every item is queued once");
    [queue requestItem:[items objectAtIndex:0] forClient:view urgent:NO];
    PASS([queue pendingCountForClient:view] == 40, "asking again for a queued item adds nothing");
    PASS([queue drainUpTo:4] == 4, "a batch reads as many as it is given");
    PASS([[items objectAtIndex:39] decorationLoaded] && [[items objectAtIndex:36] decorationLoaded],
         "the urgent items were read first");
    PASS(![[items objectAtIndex:0] decorationLoaded], "the bulk waits");
    PASS(view.redraws == 1, "the view is told once per batch");
    [queue requestItem:[items objectAtIndex:20] forClient:view urgent:YES];
    [queue drainUpTo:1];
    PASS([[items objectAtIndex:20] decorationLoaded], "a bulk item asked for urgent jumps ahead");
    PASS([queue drainUpTo:100] == 35 && [queue pendingCountForClient:view] == 0,
         "the rest drains and the queue is empty");
    PASS([queue drainUpTo:10] == 0, "nothing is left to do");
    END_SET("S-CORE-027 priority and batches")

    START_SET("S-CORE-027 per view cancel and stale requests")
    NSMutableArray *more = [NSMutableArray array];
    for (int i = 0; i < 6; i++) {
      NSString *path =
          [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"g%d", i]];
      [@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      [more addObject:[GWItem itemAtPath:path]];
    }
    Client *a = [[[Client alloc] init] autorelease];
    Client *b = [[[Client alloc] init] autorelease];
    for (GWItem *item in more) {
      [queue requestItem:item forClient:a urgent:NO];
      [queue requestItem:item forClient:b urgent:NO];
    }
    PASS([queue pendingCountForClient:a] == 6 && [queue pendingCountForClient:b] == 6,
         "the same item is queued once for each view");
    [queue cancelClient:a];
    PASS([queue pendingCountForClient:a] == 0 && [queue pendingCountForClient:b] == 6,
         "closing a view cancels only its own requests");
    PASS([queue drainUpTo:100] == 6 && a.redraws == 0 && b.redraws == 1,
         "the other view is still served and the closed one is not told");
    END_SET("S-CORE-027 per view cancel and stale requests")

    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  }
  return 0;
}
