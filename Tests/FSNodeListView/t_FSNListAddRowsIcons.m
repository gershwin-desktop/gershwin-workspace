/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListAddRowsIcons - rows that arrive in batches, as the results of a
 * search do, are kept in order and every one of them gets its icon: a
 * batch arriving while the icons of the one before are still loading must
 * not drop them. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNListView.h"
#import "FSNode.h"

static const NSUInteger Count = 300;
static const NSUInteger Batch = 100;

static NSUInteger
undecoratedCount(NSArray *reps)
{
  NSUInteger i, n = 0;

  for (i = 0; i < [reps count]; i++)
    {
      if ([[reps objectAtIndex: i] isDecorated] == NO)
        {
          n++;
        }
    }
  return n;
}

int main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory () stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"t_FSNListAddRowsIcons-%d", getpid ()]];
  NSString *empty = [root stringByAppendingPathComponent: @"empty"];
  NSString *files = [root stringByAppendingPathComponent: @"files"];
  NSMutableArray *nodes = [NSMutableArray arrayWithCapacity: Count];
  NSDate *limit;
  FSNListView *view;
  FSNListViewDataSource *ds;
  NSArray *reps;
  NSUInteger i;
  BOOL ordered = YES;

  [NSApplication sharedApplication];
  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: empty withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm createDirectoryAtPath: files withIntermediateDirectories: YES attributes: nil error: NULL];
  /* Found in an order unlike the names', as a search finds them. */
  for (i = 0; i < Count; i++)
    {
      NSString *path = [files stringByAppendingPathComponent:
                                [NSString stringWithFormat: @"r%03lu",
                                          (unsigned long)((i * 7) % Count)]];

      [@"" writeToFile: path atomically: NO];
      [nodes addObject: [FSNode nodeWithPath: path]];
    }

  view = [[FSNListView alloc] initWithFrame: NSMakeRect (0, 0, 800, 600)
                            dataSourceClass: [FSNListViewDataSource class]];
  ds = (FSNListViewDataSource *)[view dataSource];
  [view showContentsOfNode: [FSNode nodeWithPath: empty]];

  /* The batches come faster than the icons load. */
  for (i = 0; i < Count; i += Batch)
    {
      [ds addRowsForNodes: [nodes subarrayWithRange: NSMakeRange (i, Batch)]];
    }

  reps = [ds reps];
  for (i = 1; i < [reps count] && ordered; i++)
    {
      ordered = [[[[reps objectAtIndex: i - 1] node] name]
                  compare: [[[reps objectAtIndex: i] node] name]] == NSOrderedAscending;
    }
  PASS ([reps count] == Count && ordered, "%lu rows added in batches are in name order",
        (unsigned long)Count);

  limit = [NSDate dateWithTimeIntervalSinceNow: 20];
  while (undecoratedCount (reps) > 0 && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  PASS (undecoratedCount (reps) == 0, "every row gets its icon (%lu of %lu without)",
        (unsigned long)undecoratedCount (reps), (unsigned long)Count);

  [view release];
  [fm removeItemAtPath: root error: NULL];
  [arp release];
  return 0;
}
