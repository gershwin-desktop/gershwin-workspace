/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDecorationQueue.h"
#import "GWItem.h"

/* Few enough that a turn of the run loop stays short on a slow disk. */
static const NSUInteger BatchSize = 16;

@interface GWDecorationRequest : NSObject
@property (nonatomic, weak) id<GWDecorationClient> client;
@property (nonatomic, strong) GWItem *item;
@end

@implementation GWDecorationRequest
@end

@implementation GWDecorationQueue {
  NSMutableArray *_urgent;
  NSMutableArray *_bulk;
  /* client -> its queued requests by item identity; one entry per item. */
  NSMapTable *_queued;
  BOOL _scheduled;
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
  _urgent = [NSMutableArray array];
  _bulk = [NSMutableArray array];
  _queued = [NSMapTable weakToStrongObjectsMapTable];
  return self;
}

- (void)requestItem:(GWItem *)item forClient:(id<GWDecorationClient>)client urgent:(BOOL)urgent
{
  if (item.decorationLoaded) {
    return;
  }
  NSMutableDictionary *mine = [_queued objectForKey:client];
  if (mine == nil) {
    mine = [NSMutableDictionary dictionary];
    [_queued setObject:mine forKey:client];
  }
  GWDecorationRequest *request = [mine objectForKey:item.identity];
  if (request != nil) {
    if (urgent && [_bulk containsObject:request]) {
      [_bulk removeObject:request];
      [_urgent addObject:request];
    }
    return;
  }
  request = [[GWDecorationRequest alloc] init];
  request.client = client;
  request.item = item;
  [mine setObject:request forKey:item.identity];
  [urgent ? _urgent : _bulk addObject:request];
  if (!_scheduled) {
    _scheduled = YES;
    [self performSelector:@selector(runBatch) withObject:nil afterDelay:0];
  }
}

- (void)cancelClient:(id<GWDecorationClient>)client
{
  NSDictionary *mine = [_queued objectForKey:client];
  if ([mine count] == 0) {
    return;
  }
  NSArray *requests = [mine allValues];
  [_urgent removeObjectsInArray:requests];
  [_bulk removeObjectsInArray:requests];
  [_queued removeObjectForKey:client];
}

- (NSUInteger)pendingCountForClient:(id<GWDecorationClient>)client
{
  return [[_queued objectForKey:client] count];
}

- (NSUInteger)drainUpTo:(NSUInteger)limit
{
  NSMutableArray *touched = [NSMutableArray array];
  NSUInteger done = 0;
  while (done < limit && [_urgent count] + [_bulk count] > 0) {
    NSMutableArray *from = [_urgent count] > 0 ? _urgent : _bulk;
    GWDecorationRequest *request = [from objectAtIndex:0];
    [from removeObjectAtIndex:0];
    id<GWDecorationClient> client = request.client;
    if (client == nil) {
      continue;
    }
    [[_queued objectForKey:client] removeObjectForKey:request.item.identity];
    [request.item loadDecoration];
    done++;
    if (![touched containsObject:client]) {
      [touched addObject:client];
    }
  }
  for (id<GWDecorationClient> client in touched) {
    [client decorationDidLoad];
  }
  return done;
}

- (void)runBatch
{
  _scheduled = NO;
  [self drainUpTo:BatchSize];
  if ([_urgent count] + [_bulk count] > 0) {
    _scheduled = YES;
    [self performSelector:@selector(runBatch) withObject:nil afterDelay:0];
  }
}

@end
