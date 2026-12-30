/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDecorationQueue.h"
#import "GWAskWithin.h"
#import "GWFileCopier.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWStallGuard.h"

/* Items read in one go on the worker: few enough that a newer request (the
 * view scrolled on) waits only briefly behind them, enough that the main
 * thread is woken a few times for a screen of items, not once per item. */
static const NSUInteger BatchSize = 32;
/* How often, in seconds, a client hears of requests that were not urgent. */
static const double BulkWordInterval = 0.1;

@interface GWDecorationRequest : NSObject {
@public
  __weak id<GWDecorationClient> _client;
  GWItem *_item;
  BOOL _urgent;
  /* Taken back, or queued anew further ahead: passed over when its turn
   * comes, so taking back costs nothing per waiting request. */
  BOOL _dropped;
}
@end

@implementation GWDecorationRequest
@end

/* The requests for the items of one volume, read by a thread of their own:
 * a volume that stopped answering holds up its own items and no others
 * (S-CORE-027).  Every volume that cannot stall shares one lane. */
@interface GWDecorationLane : NSObject {
@public
  /* Served from the end: the request made last goes first. */
  NSMutableArray *_ahead;
  /* Served from _behindHead on, in the order made. */
  NSMutableArray *_behind;
  NSUInteger _behindHead;
  BOOL _reading;
}
@end

@implementation GWDecorationLane

- (instancetype)init
{
  self = [super init];
  _ahead = [NSMutableArray array];
  _behind = [NSMutableArray array];
  return self;
}

@end

@implementation GWDecorationQueue {
  /* Mount point of a volume that can stall -> its lane; the lane of all
   * other volumes under the empty string, made first and served first. */
  NSMutableDictionary *_lanes;
  NSMutableArray *_laneOrder;
  /* The lane of the folder asked about last: the items of a view share one. */
  NSString *_lastFolder;
  GWDecorationLane *_lastLane;
  /* client -> its requests by item identity, waiting or being read. */
  NSMapTable *_queued;
  BOOL _scheduled;
  /* Clients whose bulk requests were read and that have not heard of it
   * yet, and when the last of them heard. */
  NSHashTable *_owed;
  double _lastTold;
}

+ (instancetype)sharedQueue
{
  static GWDecorationQueue *queue;
  if (queue == nil) {
    queue = [[self alloc] init];
  }
  return queue;
}

- (instancetype)init
{
  self = [super init];
  _lanes = [NSMutableDictionary dictionary];
  _laneOrder = [NSMutableArray array];
  [self laneNamed:@""];
  _queued = [NSMapTable weakToStrongObjectsMapTable];
  _owed = [NSHashTable weakObjectsHashTable];
  return self;
}

- (GWDecorationLane *)laneNamed:(NSString *)name
{
  GWDecorationLane *lane = [_lanes objectForKey:name];
  if (lane == nil) {
    lane = [[GWDecorationLane alloc] init];
    [_lanes setObject:lane forKey:name];
    [_laneOrder addObject:lane];
  }
  return lane;
}

/* The lane item is read in.  Asks the mount table, never the file system. */
- (GWDecorationLane *)laneOfItem:(GWItem *)item
{
  NSString *folder = [item folderPath];
  if (_lastLane != nil && (folder == _lastFolder || [folder isEqualToString:_lastFolder])) {
    return _lastLane;
  }
  NSString *volume = [GWStallGuard stallVolumeOfPath:folder ?: item.path];
  _lastFolder = folder;
  _lastLane = [self laneNamed:volume ?: @""];
  return _lastLane;
}

- (BOOL)isBusy
{
  if (_scheduled) {
    return YES;
  }
  for (GWDecorationLane *lane in _laneOrder) {
    if (lane->_reading) {
      return YES;
    }
  }
  return NO;
}

- (void)schedule
{
  if (!_scheduled) {
    _scheduled = YES;
    /* Also while the mouse is tracked: rows scrolled to with the
     * scroller's knob are read before the button is let go (S-CORE-134). */
    GWPerformInUserModes(self, @selector(readBatches), nil, 0);
  }
}

/* The request made for item, or nil when there is nothing to wait for. */
- (GWDecorationRequest *)queueItem:(GWItem *)item
                         forClient:(id<GWDecorationClient>)client
                            urgent:(BOOL)urgent
{
  if (item.decorationLoaded) {
    return nil;
  }
  NSMutableDictionary *mine = [_queued objectForKey:client];
  if (mine == nil) {
    mine = [NSMutableDictionary dictionary];
    [_queued setObject:mine forKey:client];
  }
  GWDecorationRequest *request = [mine objectForKey:item.identity];
  if (request != nil && (request->_urgent || !urgent)) {
    return nil;
  }
  if (request != nil) {
    request->_dropped = YES;
  }
  request = [[GWDecorationRequest alloc] init];
  request->_client = client;
  request->_item = item;
  request->_urgent = urgent;
  [mine setObject:request forKey:item.identity];
  return request;
}

- (void)requestItem:(GWItem *)item forClient:(id<GWDecorationClient>)client urgent:(BOOL)urgent
{
  GWDecorationRequest *request = [self queueItem:item forClient:client urgent:urgent];
  if (request != nil) {
    GWDecorationLane *lane = [self laneOfItem:item];
    [urgent ? lane->_ahead : lane->_behind addObject:request];
    [self schedule];
  }
}

- (void)requestItems:(NSArray *)items forClient:(id<GWDecorationClient>)client
{
  /* Put on backwards, so the first item of the newest call is read first. */
  BOOL any = NO;
  for (GWItem *item in [items reverseObjectEnumerator]) {
    GWDecorationRequest *request = [self queueItem:item forClient:client urgent:YES];
    if (request != nil) {
      [[self laneOfItem:item]->_ahead addObject:request];
      any = YES;
    }
  }
  if (any) {
    [self schedule];
  }
}

- (void)cancelItems:(NSArray *)items forClient:(id<GWDecorationClient>)client
{
  NSMutableDictionary *mine = [_queued objectForKey:client];
  if ([mine count] == 0) {
    return;
  }
  for (GWItem *item in items) {
    GWDecorationRequest *request = [mine objectForKey:item.identity];
    if (request != nil) {
      request->_dropped = YES;
      [mine removeObjectForKey:item.identity];
    }
  }
}

- (void)cancelClient:(id<GWDecorationClient>)client
{
  NSDictionary *mine = [_queued objectForKey:client];
  for (GWDecorationRequest *request in [mine objectEnumerator]) {
    request->_dropped = YES;
  }
  [_queued removeObjectForKey:client];
}

- (NSUInteger)pendingCountForClient:(id<GWDecorationClient>)client
{
  return [[_queued objectForKey:client] count];
}

/* The next request to serve, taken off the queue; nil when none waits.
 * Requests taken back and those of clients that are gone are passed over. */
- (GWDecorationRequest *)takeNextOf:(GWDecorationLane *)lane
{
  for (;;) {
    GWDecorationRequest *request = nil;
    if ([lane->_ahead count] > 0) {
      request = [lane->_ahead lastObject];
      [lane->_ahead removeLastObject];
    }
    else if (lane->_behindHead < [lane->_behind count]) {
      request = [lane->_behind objectAtIndex:lane->_behindHead++];
      /* The part already served is given back now and then, not on every
       * request, which would move all the others along each time. */
      if (lane->_behindHead == [lane->_behind count]) {
        [lane->_behind removeAllObjects];
        lane->_behindHead = 0;
      }
      else if (lane->_behindHead >= 1024 && lane->_behindHead * 2 >= [lane->_behind count]) {
        [lane->_behind removeObjectsInRange:NSMakeRange(0, lane->_behindHead)];
        lane->_behindHead = 0;
      }
    }
    else {
      return nil;
    }
    if (!request->_dropped && request->_client != nil) {
      return request;
    }
  }
}

- (NSArray *)takeBatch:(NSUInteger)limit ofLane:(GWDecorationLane *)lane
{
  NSMutableArray *batch = [NSMutableArray array];
  GWDecorationRequest *request;
  while ([batch count] < limit && (request = [self takeNextOf:lane]) != nil) {
    [batch addObject:request];
  }
  return batch;
}

/* Tells the clients that are owed word of their bulk requests. */
- (void)tellOwed
{
  NSArray *clients = [_owed allObjects];
  [_owed removeAllObjects];
  _lastTold = GWMonotonicNow();
  for (id<GWDecorationClient> client in clients) {
    [client decorationDidLoad];
  }
}

/* Tells the clients of the requests of batch, whose items are decorated
 * now: each of its items, then once that some arrived. */
- (void)deliver:(NSArray *)batch
{
  NSMutableArray *told = [NSMutableArray array];
  for (GWDecorationRequest *request in batch) {
    id<GWDecorationClient> client = request->_client;
    if (request->_dropped || client == nil) {
      continue;
    }
    NSMutableDictionary *mine = [_queued objectForKey:client];
    if ([mine objectForKey:request->_item.identity] == request) {
      [mine removeObjectForKey:request->_item.identity];
    }
    if ([client respondsToSelector:@selector(decorationDidLoadForItem:)]) {
      [client decorationDidLoadForItem:request->_item];
    }
    if (!request->_urgent) {
      /* What nobody waits to see: a view that redraws all it shows at
       * every word would draw a folder of ten thousand three hundred
       * times, so it hears a few times a second and at the end. */
      [_owed addObject:client];
    }
    else if ([told indexOfObjectIdenticalTo:client] == NSNotFound) {
      [told addObject:client];
    }
  }
  for (id<GWDecorationClient> client in told) {
    [_owed removeObject:client];
    [client decorationDidLoad];
  }
  if ([_owed count] > 0 && GWMonotonicNow() - _lastTold >= BulkWordInterval) {
    [self tellOwed];
  }
}

- (NSUInteger)drainUpTo:(NSUInteger)limit
{
  NSUInteger drained = 0;
  for (GWDecorationLane *lane in [_laneOrder copy]) {
    NSArray *batch = [self takeBatch:limit - drained ofLane:lane];
    for (GWDecorationRequest *request in batch) {
      [request->_item loadDecoration];
    }
    [self deliver:batch];
    drained += [batch count];
  }
  if ([_owed count] > 0) {
    [self tellOwed];
  }
  return drained;
}

- (void)readBatches
{
  _scheduled = NO;
  for (GWDecorationLane *lane in [_laneOrder copy]) {
    [self readBatchOf:lane];
  }
  if (![self isBusy] && [_owed count] > 0) {
    [self tellOwed];
  }
}

/* One batch of a lane is read at a time, off the main thread; the next is
 * taken when it has arrived, so what was asked for meanwhile goes first. */
- (void)readBatchOf:(GWDecorationLane *)lane
{
  if (lane->_reading) {
    return;
  }
  NSArray *batch = [self takeBatch:BatchSize ofLane:lane];
  if ([batch count] == 0) {
    return;
  }
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:[batch count]];
  for (GWDecorationRequest *request in batch) {
    [items addObject:request->_item];
  }
  lane->_reading = YES;
  GWDetach(
      ^{
        for (GWItem *item in items) {
          [item loadDecoration];
        }
      },
      ^{
        lane->_reading = NO;
        [self deliver:batch];
        [self readBatchOf:lane];
        if (![self isBusy] && [self->_owed count] > 0) {
          [self tellOwed];
        }
      });
}

@end
