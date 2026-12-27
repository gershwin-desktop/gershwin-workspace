/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A cache that holds at most a number of entries and, when given one, a
 * total cost, and drops the entries used longest ago to stay within them.
 * GNUstep's NSCache drops only objects that can discard their content, so
 * a plain object put into it stays whatever its limits are: a long session
 * that cached a picture for every item it showed kept them all
 * (S-PLAT-653).  Safe to use from any thread. */

#import <Foundation/Foundation.h>

@interface GWBoundedCache : NSObject
/* A cost limit of 0 bounds only the number of entries. */
- (instancetype)initWithCountLimit:(NSUInteger)countLimit totalCostLimit:(NSUInteger)costLimit;
@property (readonly) NSUInteger countLimit;
@property (readonly) NSUInteger totalCostLimit;
@property (readonly) NSUInteger count;
@property (readonly) NSUInteger totalCost;
/* The object for key, which counts as a use of it; nil when there is none. */
- (id)objectForKey:(id)key;
- (void)setObject:(id)object forKey:(id)key;
- (void)setObject:(id)object forKey:(id)key cost:(NSUInteger)cost;
- (void)removeObjectForKey:(id)key;
- (void)removeAllObjects;
@end
