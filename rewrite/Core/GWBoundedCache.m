/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWBoundedCache.h"

@interface GWBoundedCacheEntry : NSObject {
@public
  id _object;
  NSUInteger _cost;
  unsigned long long _used;
}
@end

@implementation GWBoundedCacheEntry
@end

@implementation GWBoundedCache {
  NSMutableDictionary *_entries;
  NSUInteger _totalCost;
  /* Counts the uses, so the smallest stamp is the entry used longest ago. */
  unsigned long long _clock;
}

- (instancetype)initWithCountLimit:(NSUInteger)countLimit totalCostLimit:(NSUInteger)costLimit
{
  self = [super init];
  if (self != nil) {
    _countLimit = MAX(countLimit, 1);
    _totalCostLimit = costLimit;
    _entries = [NSMutableDictionary dictionary];
  }
  return self;
}

- (NSUInteger)count
{
  @synchronized(self) {
    return [_entries count];
  }
}

- (NSUInteger)totalCost
{
  @synchronized(self) {
    return _totalCost;
  }
}

- (id)objectForKey:(id)key
{
  @synchronized(self) {
    GWBoundedCacheEntry *entry = [_entries objectForKey:key];
    if (entry == nil) {
      return nil;
    }
    entry->_used = ++_clock;
    return entry->_object;
  }
}

- (void)setObject:(id)object forKey:(id)key
{
  [self setObject:object forKey:key cost:0];
}

- (void)setObject:(id)object forKey:(id)key cost:(NSUInteger)cost
{
  if (object == nil) {
    [self removeObjectForKey:key];
    return;
  }
  @synchronized(self) {
    [self removeEntryForKey:key];
    GWBoundedCacheEntry *entry = [GWBoundedCacheEntry new];
    entry->_object = object;
    entry->_cost = cost;
    entry->_used = ++_clock;
    [_entries setObject:entry forKey:key];
    _totalCost += cost;
    /* A single entry over the cost limit is still kept: it is in use. */
    while ([_entries count] > 1 && ([_entries count] > _countLimit ||
                                    (_totalCostLimit > 0 && _totalCost > _totalCostLimit))) {
      id oldest = nil;
      unsigned long long stamp = ULLONG_MAX;
      for (id candidate in _entries) {
        GWBoundedCacheEntry *e = [_entries objectForKey:candidate];
        if (e->_used < stamp) {
          stamp = e->_used;
          oldest = candidate;
        }
      }
      [self removeEntryForKey:oldest];
    }
  }
}

- (void)removeEntryForKey:(id)key
{
  GWBoundedCacheEntry *entry = [_entries objectForKey:key];
  if (entry != nil) {
    _totalCost -= entry->_cost;
    [_entries removeObjectForKey:key];
  }
}

- (void)removeObjectForKey:(id)key
{
  @synchronized(self) {
    [self removeEntryForKey:key];
  }
}

- (void)removeAllObjects
{
  @synchronized(self) {
    [_entries removeAllObjects];
    _totalCost = 0;
  }
}

@end
