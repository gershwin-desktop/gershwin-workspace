/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The bounded cache (S-PLAT-653): it stays within its limits by dropping
 * the entry used longest ago, and what an insertion costs does not grow
 * with the number of entries it holds: the views look pictures up in it
 * for every item they draw. */

#import "GWBoundedCache.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* A key that counts how often the cache asks for its hash: a cache that
 * walks its entries to find the oldest asks every key every time. */
static NSUInteger HashCalls;

@interface CountingKey : NSObject <NSCopying>
@property (nonatomic) NSUInteger number;
@end

@implementation CountingKey
@synthesize number;
+ (CountingKey *)key:(NSUInteger)number
{
  CountingKey *key = [[self new] autorelease];
  key.number = number;
  return key;
}
- (NSUInteger)hash
{
  HashCalls++;
  return number;
}
- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass:[CountingKey class]] && [other number] == number;
}
- (id)copyWithZone:(NSZone *)zone
{
  return [self retain];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-653 the limits hold and the entry used longest ago goes first")
  GWBoundedCache *cache = [[[GWBoundedCache alloc] initWithCountLimit:3
                                                       totalCostLimit:0] autorelease];
  [cache setObject:@"a" forKey:@"1"];
  [cache setObject:@"b" forKey:@"2"];
  [cache setObject:@"c" forKey:@"3"];
  PASS([cache count] == 3, "three entries fit")
  PASS([[cache objectForKey:@"1"] isEqual:@"a"], "an entry is found")
  [cache setObject:@"d" forKey:@"4"];
  PASS([cache count] == 3 && [cache objectForKey:@"2"] == nil, "the one used longest ago went")
  PASS([cache objectForKey:@"1"] != nil && [cache objectForKey:@"3"] != nil &&
           [cache objectForKey:@"4"] != nil,
       "a lookup counts as a use: the entry asked for stayed")
  [cache setObject:@"A" forKey:@"1"];
  PASS([cache count] == 3 && [[cache objectForKey:@"1"] isEqual:@"A"],
       "setting a key again replaces its object")
  [cache setObject:@"e" forKey:@"5"];
  PASS([cache objectForKey:@"3"] == nil && [cache objectForKey:@"1"] != nil,
       "and counts as a use too")
  [cache removeObjectForKey:@"1"];
  PASS([cache count] == 2 && [cache objectForKey:@"1"] == nil, "an entry can be removed")
  [cache removeObjectForKey:@"none"];
  [cache setObject:nil forKey:@"4"];
  PASS([cache count] == 1 && [cache objectForKey:@"4"] == nil, "setting nil removes")
  [cache setObject:@"f" forKey:@"6"];
  [cache setObject:@"g" forKey:@"7"];
  [cache setObject:@"h" forKey:@"8"];
  PASS([cache count] == 3 && [cache objectForKey:@"5"] == nil && [cache objectForKey:@"6"] != nil,
       "the order of use survives removals")
  [cache removeAllObjects];
  PASS([cache count] == 0 && [cache totalCost] == 0 && [cache objectForKey:@"6"] == nil,
       "and it can be emptied")
  [cache setObject:@"i" forKey:@"9"];
  PASS([cache count] == 1 && [[cache objectForKey:@"9"] isEqual:@"i"], "and used again")
  END_SET("S-PLAT-653 the limits hold and the entry used longest ago goes first")

  START_SET("S-PLAT-653 the cost limit")
  GWBoundedCache *cache = [[[GWBoundedCache alloc] initWithCountLimit:100
                                                       totalCostLimit:10] autorelease];
  [cache setObject:@"a" forKey:@"1" cost:4];
  [cache setObject:@"b" forKey:@"2" cost:4];
  PASS([cache totalCost] == 8 && [cache count] == 2, "costs add up")
  [cache setObject:@"c" forKey:@"3" cost:4];
  PASS([cache totalCost] == 8 && [cache objectForKey:@"1"] == nil,
       "over the cost limit the oldest goes")
  [cache setObject:@"B" forKey:@"2" cost:1];
  PASS([cache totalCost] == 5, "a replaced entry gives its cost back")
  [cache setObject:@"big" forKey:@"4" cost:50];
  PASS([cache count] == 1 && [[cache objectForKey:@"4"] isEqual:@"big"],
       "a single entry over the limit is kept: it is in use")
  [cache removeObjectForKey:@"4"];
  PASS([cache totalCost] == 0, "and gives its cost back when removed")
  END_SET("S-PLAT-653 the cost limit")

  START_SET("S-PLAT-653 an insertion costs the same however full the cache is")
  GWBoundedCache *cache = [[[GWBoundedCache alloc] initWithCountLimit:1000
                                                       totalCostLimit:0] autorelease];
  for (NSUInteger i = 0; i < 1000; i++) {
    [cache setObject:@"x" forKey:[CountingKey key:i]];
  }
  HashCalls = 0;
  for (NSUInteger i = 1000; i < 2000; i++) {
    [cache setObject:@"x" forKey:[CountingKey key:i]];
  }
  PASS([cache count] == 1000, "a full cache stays full")
  PASS(HashCalls < 1000 * 8,
       "1000 insertions into a full cache of 1000 ask %lu hashes, not a million",
       (unsigned long)HashCalls)
  PASS([cache objectForKey:[CountingKey key:999]] == nil &&
           [cache objectForKey:[CountingKey key:1000]] != nil,
       "and the oldest thousand went")
  HashCalls = 0;
  for (NSUInteger i = 1000; i < 2000; i++) {
    [cache objectForKey:[CountingKey key:i]];
  }
  PASS(HashCalls < 1000 * 4, "a lookup is one hash (%lu for 1000)", (unsigned long)HashCalls)
  END_SET("S-PLAT-653 an insertion costs the same however full the cache is")

  [pool drain];
  return 0;
}
