/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWBoundedCache.h"

/* The entries form a ring in order of use around a head that holds no
 * object: touching an entry and dropping the oldest are a few pointer
 * moves, whatever the cache holds.  The dictionary owns the entries; the
 * ring only points at them. */
@interface GWBoundedCacheEntry : NSObject {
@public
  id _key;
  id _object;
  NSUInteger _cost;
  __unsafe_unretained GWBoundedCacheEntry *_newer;
  __unsafe_unretained GWBoundedCacheEntry *_older;
}
@end

@implementation GWBoundedCacheEntry
@end

static void Unlink(GWBoundedCacheEntry *entry)
{
  entry->_older->_newer = entry->_newer;
  entry->_newer->_older = entry->_older;
}

/* Puts entry at the newest place, just before the head. */
static void LinkNewest(GWBoundedCacheEntry *entry, GWBoundedCacheEntry *head)
{
  entry->_older = head->_older;
  entry->_newer = head;
  head->_older->_newer = entry;
  head->_older = entry;
}

@implementation GWBoundedCache {
  NSMutableDictionary *_entries;
  NSUInteger _totalCost;
  GWBoundedCacheEntry *_head; /* _head->_newer is the entry used longest ago */
  NSLock *_lock;
}

- (instancetype)initWithCountLimit:(NSUInteger)countLimit totalCostLimit:(NSUInteger)costLimit
{
  self = [super init];
  if (self != nil) {
    _countLimit = MAX(countLimit, 1);
    _totalCostLimit = costLimit;
    _entries = [NSMutableDictionary dictionary];
    _head = [GWBoundedCacheEntry new];
    _head->_newer = _head->_older = _head;
    _lock = [NSLock new];
  }
  return self;
}

- (NSUInteger)count
{
  [_lock lock];
  NSUInteger count = [_entries count];
  [_lock unlock];
  return count;
}

- (NSUInteger)totalCost
{
  [_lock lock];
  NSUInteger cost = _totalCost;
  [_lock unlock];
  return cost;
}

- (id)objectForKey:(id)key
{
  [_lock lock];
  GWBoundedCacheEntry *entry = [_entries objectForKey:key];
  id object = nil;
  if (entry != nil) {
    Unlink(entry);
    LinkNewest(entry, _head);
    object = entry->_object;
  }
  [_lock unlock];
  return object;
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
  /* What is dropped is released after the lock is given back: an object's
   * end may come back into the cache. */
  NSMutableArray *dropped = [NSMutableArray array];
  [_lock lock];
  GWBoundedCacheEntry *entry = [_entries objectForKey:key];
  if (entry != nil) {
    [dropped addObject:entry->_object];
    _totalCost -= entry->_cost;
    Unlink(entry);
  }
  else {
    entry = [GWBoundedCacheEntry new];
    [_entries setObject:entry forKey:key];
    entry->_key = key;
  }
  entry->_object = object;
  entry->_cost = cost;
  LinkNewest(entry, _head);
  _totalCost += cost;
  /* A single entry over the cost limit is still kept: it is in use. */
  while ([_entries count] > 1 && ([_entries count] > _countLimit ||
                                  (_totalCostLimit > 0 && _totalCost > _totalCostLimit))) {
    [dropped addObject:_head->_newer];
    [self removeEntry:_head->_newer];
  }
  [_lock unlock];
}

/* Called with the lock held. */
- (void)removeEntry:(GWBoundedCacheEntry *)entry
{
  Unlink(entry);
  _totalCost -= entry->_cost;
  [_entries removeObjectForKey:entry->_key];
}

- (void)removeObjectForKey:(id)key
{
  [_lock lock];
  GWBoundedCacheEntry *entry = [_entries objectForKey:key];
  if (entry != nil) {
    [self removeEntry:entry];
  }
  [_lock unlock];
  /* The object ends here, outside the lock: its end may come back into
   * the cache. */
  entry = nil;
}

- (void)removeAllObjects
{
  [_lock lock];
  NSDictionary *dropped = _entries;
  _entries = [NSMutableDictionary dictionary];
  _head->_newer = _head->_older = _head;
  _totalCost = 0;
  [_lock unlock];
  /* The objects end here, outside the lock. */
  [dropped count];
}

@end
