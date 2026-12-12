/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListRowModelScale - a list of tens of thousands of rows, such as the
 * results of a search, takes in and loses rows without looking for each one
 * among all its siblings.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "FSNListRowModel.h"

static const NSUInteger Count = 40000;

/* Looking each key up among its siblings took, for 40000 rows, over 20 s to add
 * them one by one; a table of the items by key makes it a fraction of a
 * second. */
static const NSTimeInterval Budget = 0.5;

static NSTimeInterval since (NSDate *start)
{
  return [[NSDate date] timeIntervalSinceDate: start];
}

int main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNListRowModel *model = [[[FSNListRowModel alloc]
                              initWithKeyOfItem: ^NSString *(id item) { return item; }]
                             autorelease];
  NSMutableArray *keys = [NSMutableArray arrayWithCapacity: Count];
  NSMutableArray *gone = [NSMutableArray arrayWithCapacity: Count / 2];
  NSDate *start;
  NSTimeInterval took;
  NSUInteger i;
  BOOL ok;

  for (i = 0; i < Count; i++)
    {
      [keys addObject: [NSString stringWithFormat: @"/r/f%06lu", (unsigned long)i]];
    }
  [model resetWithRootKey: @"/r" keepExpanded: NO];

  /* As the list view adds search results: each row unless it is there. */
  start = [NSDate date];
  for (i = 0; i < Count; i++)
    {
      NSString *key = [keys objectAtIndex: i];

      if ([model itemWithKey: key] == nil)
        {
          [model addChild: key toKey: @"/r"];
        }
    }
  took = since (start);
  PASS ([[model childrenOfKey: @"/r"] count] == Count, "every row is added once");
  PASS (took < Budget, "adding %lu rows one by one takes %.3f s",
        (unsigned long)Count, took);

  for (i = 0; i < Count; i += 1000)
    {
      [model addChild: [keys objectAtIndex: i] toKey: @"/r"];
    }
  PASS ([[model childrenOfKey: @"/r"] count] == Count, "adding a row again replaces it");

  for (i = 0; i < Count; i += 2)
    {
      [gone addObject: [keys objectAtIndex: i]];
    }
  start = [NSDate date];
  [model removeItemsWithKeys: gone];
  took = since (start);
  ok = YES;
  for (i = 0; i < Count; i++)
    {
      BOOL present = [model itemWithKey: [keys objectAtIndex: i]] != nil;

      if (present != (i % 2 == 1))
        {
          ok = NO;
        }
    }
  PASS ([[model childrenOfKey: @"/r"] count] == Count / 2 && ok,
        "exactly the rows named are removed");
  PASS ([[[model childrenOfKey: @"/r"] objectAtIndex: 0] isEqual: [keys objectAtIndex: 1]],
        "the rows left keep their order");
  PASS (took < Budget, "removing %lu rows at once takes %.3f s",
        (unsigned long)[gone count], took);

  [arp release];
  return 0;
}
