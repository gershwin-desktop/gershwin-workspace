/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decoration queue (S-CORE-027, S-VIEW-116; cards Q-A-0162, Q-A-0235,
 * Q-A-0255): urgent first, one request per view and item, a reload or a
 * closing view drops only its own requests. */

#import "GWDecorationQueue.h"
#import "GWItem.h"
#import "GWStallGuard.h"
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

/* A view that hears of each item, and notes whether it was told on the
 * main thread. */
@interface ItemClient : Client
@property (nonatomic, retain) NSMutableArray *arrived;
@property (nonatomic) BOOL toldOffMain;
@end

@implementation ItemClient
- (void)decorationDidLoadForItem:(GWItem *)item
{
  if (self.arrived == nil) {
    self.arrived = [NSMutableArray array];
  }
  [self.arrived addObject:item.name];
  if (![NSThread isMainThread] || !item.decorationLoaded) {
    self.toldOffMain = YES;
  }
}
@end

/* An item that notes the thread its decoration is read on. */
static int ReadsOnMain, ReadsOffMain;

@interface WatchedItem : GWItem
@end

@implementation WatchedItem
- (void)loadDecoration
{
  if ([NSThread isMainThread]) {
    ReadsOnMain++;
  }
  else {
    @synchronized([WatchedItem class]) {
      ReadsOffMain++;
    }
  }
  [super loadDecoration];
}
@end

/* An item of a volume that does not answer until the test lets it. */
static NSCondition *Gate;
static BOOL GateOpen;
static int HeldReaders;

@interface StalledItem : GWItem
@end

@implementation StalledItem
- (void)loadDecoration
{
  [Gate lock];
  HeldReaders++;
  while (!GateOpen) {
    [Gate wait];
  }
  HeldReaders--;
  [Gate unlock];
  [super loadDecoration];
}
@end

static void SpinUntilIdle(GWDecorationQueue *queue)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
  while (queue.busy && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
}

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

    START_SET("S-CORE-027 a view asks for what it shows and hears of each item")
    NSMutableArray *watched = [NSMutableArray array];
    for (int i = 0; i < 200; i++) {
      NSString *path =
          [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"w%03d", i]];
      [@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      [watched addObject:[WatchedItem itemAtPath:path]];
    }
    ItemClient *view = [[[ItemClient alloc] init] autorelease];
    ItemClient *other = [[[ItemClient alloc] init] autorelease];
    NSArray *shown = [watched subarrayWithRange:NSMakeRange(0, 20)];
    [queue requestItems:shown forClient:view];
    [queue requestItems:shown forClient:view];
    PASS([queue pendingCountForClient:view] == 20, "asking again for the same items adds nothing");
    PASS(queue.busy && ![[watched objectAtIndex:0] decorationLoaded],
         "asking reads nothing on the spot");
    SpinUntilIdle(queue);
    PASS(ReadsOffMain == 20 && ReadsOnMain == 0,
         "the items are read on another thread (%d there, %d on the main thread)", ReadsOffMain,
         ReadsOnMain);
    PASS([view.arrived count] == 20 && !view.toldOffMain,
         "the view hears of each item, decorated, on the main thread");
    PASS([[view.arrived objectAtIndex:0] isEqual:@"w000"] &&
             [[view.arrived lastObject] isEqual:@"w019"],
         "in the order it asked");
    PASS(view.redraws >= 1 && view.redraws <= 2 && [queue pendingCountForClient:view] == 0,
         "and once per arrival that items came (%d for 20 items)", view.redraws);
    PASS(![[watched objectAtIndex:20] decorationLoaded],
         "what the view did not ask for is not read");
    [view.arrived removeAllObjects];
    [queue requestItems:shown forClient:view];
    PASS(!queue.busy && [queue pendingCountForClient:view] == 0,
         "decorated items are not queued again");

    /* The view scrolls: what it asked for last is served first, and what
     * left its margin is taken back. */
    NSArray *first = [watched subarrayWithRange:NSMakeRange(20, 60)];
    NSArray *second = [watched subarrayWithRange:NSMakeRange(100, 10)];
    [queue requestItems:first forClient:view];
    [queue requestItems:second forClient:view];
    [queue cancelItems:[first subarrayWithRange:NSMakeRange(10, 50)] forClient:view];
    PASS([queue pendingCountForClient:view] == 20, "taking back leaves the rest waiting");
    SpinUntilIdle(queue);
    PASS([view.arrived count] == 20 && [[view.arrived objectAtIndex:0] isEqual:@"w100"] &&
             [[view.arrived objectAtIndex:10] isEqual:@"w020"],
         "the newest request is served first, then the older one");
    PASS(![[watched objectAtIndex:30] decorationLoaded] &&
             ![[watched objectAtIndex:79] decorationLoaded],
         "what was taken back is never read");

    /* A view that closes while its items are being read hears nothing. */
    [view.arrived removeAllObjects];
    view.redraws = 0;
    NSArray *third = [watched subarrayWithRange:NSMakeRange(120, 40)];
    [queue requestItems:third forClient:view];
    [queue requestItems:third forClient:other];
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    [queue cancelClient:view];
    SpinUntilIdle(queue);
    PASS([view.arrived count] == 0 && view.redraws == 0 && [queue pendingCountForClient:view] == 0,
         "a view that cancelled hears of nothing more, not even of items in flight");
    PASS([other.arrived count] == 40, "the other view is served in full");
    END_SET("S-CORE-027 a view asks for what it shows and hears of each item")

    START_SET("S-CORE-027 a view hears of a folder queued in bulk a few times, not per batch")
    Client *plain = [[Client new] autorelease];
    NSMutableArray *bulk = [NSMutableArray array];
    for (int i = 0; i < 2000; i++) {
      WatchedItem *item =
          [[WatchedItem alloc] initWithFolder:folder
                                         name:[NSString stringWithFormat:@"bulk%04d", i]
                                         kind:GWItemKindFile
                                     identity:[GWItemIdentity identityWithDevice:9 inode:5000 + i]];
      [bulk addObject:item];
      [item release];
      [queue requestItem:item forClient:plain urgent:NO];
    }
    SpinUntilIdle(queue);
    PASS([[bulk lastObject] decorationLoaded] && [queue pendingCountForClient:plain] == 0,
         "two thousand items queued without urgency are all read");
    PASS(plain.redraws >= 1 && plain.redraws <= 20,
         "and the view is told a few times, the last time at the end (%d)", plain.redraws);
    plain.redraws = 0;
    WatchedItem *seen = [[[WatchedItem alloc]
        initWithFolder:folder
                  name:@"seen"
                  kind:GWItemKindFile
              identity:[GWItemIdentity identityWithDevice:9 inode:9000]] autorelease];
    [queue requestItem:seen forClient:plain urgent:YES];
    SpinUntilIdle(queue);
    PASS(plain.redraws == 1, "an urgent item is told at once");
    END_SET("S-CORE-027 a view hears of a folder queued in bulk a few times, not per batch")

    START_SET("S-CORE-027 a volume that does not answer holds up its own items only")
    Gate = [[NSCondition alloc] init];
    NSString *share = @"/nonexistent-gw-share";
    [GWStallGuard setVolumeResolver:^NSString *(NSString *path) {
      return [path hasPrefix:share] ? share : nil;
    }];
    ItemClient *view = [[ItemClient new] autorelease];
    NSMutableArray *remote = [NSMutableArray array], *local = [NSMutableArray array];
    for (int i = 0; i < 80; i++) {
      StalledItem *far =
          [[StalledItem alloc] initWithFolder:[share stringByAppendingPathComponent:@"docs"]
                                         name:[NSString stringWithFormat:@"far%02d", i]
                                         kind:GWItemKindFile
                                     identity:[GWItemIdentity identityWithDevice:11 inode:100 + i]];
      [remote addObject:far];
      [far release];
      WatchedItem *near =
          [[WatchedItem alloc] initWithFolder:folder
                                         name:[NSString stringWithFormat:@"near%02d", i]
                                         kind:GWItemKindFile
                                     identity:[GWItemIdentity identityWithDevice:9 inode:7000 + i]];
      [local addObject:near];
      [near release];
    }
    [queue requestItems:remote forClient:view];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
    while ([limit timeIntervalSinceNow] > 0) {
      [Gate lock];
      int held = HeldReaders;
      [Gate unlock];
      if (held > 0) {
        break;
      }
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    [queue requestItems:local forClient:view];
    limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
    while ([view.arrived count] < 80 && [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    [Gate lock];
    int held = HeldReaders;
    [Gate unlock];
    PASS(held == 1, "one thread waits for the volume, however many of its items are asked for");
    PASS([view.arrived count] == 80 && [[local lastObject] decorationLoaded] &&
             ![[remote objectAtIndex:0] decorationLoaded],
         "the items of other volumes are read while it waits");
    PASS([queue pendingCountForClient:view] == 80 && queue.busy, "and its own stay asked for");
    [Gate lock];
    GateOpen = YES;
    [Gate broadcast];
    [Gate unlock];
    SpinUntilIdle(queue);
    PASS([view.arrived count] == 160 && [[remote lastObject] decorationLoaded] &&
             [queue pendingCountForClient:view] == 0,
         "they are read when the volume answers again");
    [GWStallGuard setVolumeResolver:nil];
    END_SET("S-CORE-027 a volume that does not answer holds up its own items only")

    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  }
  return 0;
}
