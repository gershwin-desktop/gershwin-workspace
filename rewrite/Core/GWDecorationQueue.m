/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDecorationQueue.h"
#import "GWAskWithin.h"
#import "GWItem.h"

/* Items read in one go on the worker: few enough that a newer request (the
 * view scrolled on) waits only briefly behind them, enough that the main
 * thread is woken a few times for a screen of items, not once per item. */
static const NSUInteger BatchSize = 32;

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

@implementation GWDecorationQueue {
  /* Served from the end: the request made last goes first. */
  NSMutableArray *_ahead;
  /* Served from _behindHead on, in the order made. */
  NSMutableArray *_behind;
  NSUInteger _behindHead;
  /* client -> its requests by item identity, waiting or being read. */
  NSMapTable *_queued;
  BOOL _scheduled;
  BOOL _reading;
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
  _ahead = [NSMutableArray array];
  _behind = [NSMutableArray array];
  _queued = [NSMapTable weakToStrongObjectsMapTable];
  return self;
}

- (BOOL)isBusy
{
  return _reading || _scheduled;
}

- (void)schedule
{
  if (!_scheduled && !_reading) {
    _scheduled = YES;
    [self performSelector:@selector(readBatch) withObject:nil afterDelay:0];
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
    [urgent ? _ahead : _behind addObject:request];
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
      [_ahead addObject:request];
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
- (GWDecorationRequest *)takeNext
{
  for (;;) {
    GWDecorationRequest *request = nil;
    if ([_ahead count] > 0) {
      request = [_ahead lastObject];
      [_ahead removeLastObject];
    }
    else if (_behindHead < [_behind count]) {
      request = [_behind objectAtIndex:_behindHead++];
      /* The part already served is given back now and then, not on every
       * request, which would move all the others along each time. */
      if (_behindHead == [_behind count]) {
        [_behind removeAllObjects];
        _behindHead = 0;
      }
      else if (_behindHead >= 1024 && _behindHead * 2 >= [_behind count]) {
        [_behind removeObjectsInRange:NSMakeRange(0, _behindHead)];
        _behindHead = 0;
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

- (NSArray *)takeBatch:(NSUInteger)limit
{
  NSMutableArray *batch = [NSMutableArray array];
  GWDecorationRequest *request;
  while ([batch count] < limit && (request = [self takeNext]) != nil) {
    [batch addObject:request];
  }
  return batch;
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
    if ([told indexOfObjectIdenticalTo:client] == NSNotFound) {
      [told addObject:client];
    }
  }
  for (id<GWDecorationClient> client in told) {
    [client decorationDidLoad];
  }
}

- (NSUInteger)drainUpTo:(NSUInteger)limit
{
  NSArray *batch = [self takeBatch:limit];
  for (GWDecorationRequest *request in batch) {
    [request->_item loadDecoration];
  }
  [self deliver:batch];
  return [batch count];
}

/* One batch is read at a time, off the main thread; the next is taken
 * when it has arrived, so what was asked for meanwhile goes first. */
- (void)readBatch
{
  _scheduled = NO;
  if (_reading) {
    return;
  }
  NSArray *batch = [self takeBatch:BatchSize];
  if ([batch count] == 0) {
    return;
  }
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:[batch count]];
  for (GWDecorationRequest *request in batch) {
    [items addObject:request->_item];
  }
  _reading = YES;
  GWDetach(
      ^{
        for (GWItem *item in items) {
          [item loadDecoration];
        }
      },
      ^{
        self->_reading = NO;
        [self deliver:batch];
        [self readBatch];
      });
}

@end
