/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNRepsAtPaths - the icon, list and column views find the items shown
 * for a list of paths alike, and quickly for thousands of them. */

#import "FSNContainerSupport.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface TRep : NSObject {
  FSNode *_node;
}
- (id)initWithPath:(NSString *)path;
- (FSNode *)node;
@end

@implementation TRep
- (id)initWithPath:(NSString *)path
{
  self = [super init];
  if (self) {
    _node = [[FSNode nodeWithPath:path] retain];
  }
  return self;
}
- (void)dealloc
{
  [_node release];
  [super dealloc];
}
- (FSNode *)node
{
  return _node;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSMutableArray *reps = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  NSIndexSet *found;
  NSDate *start;
  NSUInteger i;

  for (i = 0; i < 5; i++) {
    [reps addObject:[[[TRep alloc]
                        initWithPath:[NSString stringWithFormat:@"/tmp/f%lu", (unsigned long)i]]
                        autorelease]];
  }
  found = FSNIndexesOfRepsAtPaths(
      reps, [NSArray arrayWithObjects:@"/tmp/f3", @"/tmp/f1", @"/tmp/none", nil]);
  PASS([found count] == 2 && [found containsIndex:1] && [found containsIndex:3],
       "the items at the paths are found, in the order they are shown");
  PASS([FSNIndexesOfRepsAtPaths(reps, nil) count] == 0, "no paths find nothing");
  PASS([FSNIndexesOfRepsAtPaths([NSArray array], paths) count] == 0, "no items find nothing");

  [reps removeAllObjects];
  for (i = 0; i < 20000; i++) {
    NSString *path = [NSString stringWithFormat:@"/tmp/many%lu", (unsigned long)i];

    [reps addObject:[[[TRep alloc] initWithPath:path] autorelease]];
    [paths addObject:path];
  }
  start = [NSDate date];
  found = FSNIndexesOfRepsAtPaths(reps, paths);
  PASS([found count] == 20000, "all of 20000 items are found");
  PASS([[NSDate date] timeIntervalSinceDate:start] < 2.0,
       "without comparing every item with every path");

  [arp release];
  return 0;
}
