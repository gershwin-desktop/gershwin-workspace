/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListSizeSort - sorting a large folder by size reads the size of each
 * file once, not once per comparison: ten thousand files take over 100k
 * comparisons. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "FSNFunctions.h"

static const NSUInteger Count = 10000;

/* Equal sizes fall back to the name, so once each size has been read, a
 * sort by size costs what a sort by name does.  Read in the comparator, the
 * sizes made every sort by size three times the name sort. */
static const double Ratio = 2.0;

/* The file of index i holds (i * 7919) % 4 pages, so the sizes are not in
 * name order and the whole folder stays small. */
static NSUInteger
lengthOfIndex(NSUInteger i)
{
  return (i * 7919) % 4 * 4096;
}

int main (void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory () stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"t_FSNListSizeSort-%d", getpid ()]];
  FSNListView *view;
  FSNListViewDataSource *ds;
  NSArray *reps;
  NSDate *start;
  NSTimeInterval byName;
  NSTimeInterval took;
  NSUInteger i;
  BOOL ordered = YES;

  [NSApplication sharedApplication];
  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < Count; i++)
    {
      NSString *path = [root stringByAppendingPathComponent:
                               [NSString stringWithFormat: @"f%05lu", (unsigned long)i]];
      /* Written, not truncated: a sparse file takes no blocks. */
      NSMutableData *data = [NSMutableData dataWithLength: lengthOfIndex (i)];

      memset ([data mutableBytes], 'x', [data length]);
      [data writeToFile: path atomically: NO];
    }

  view = [[FSNListView alloc] initWithFrame: NSMakeRect (0, 0, 800, 600)
                            dataSourceClass: [FSNListViewDataSource class]];
  ds = (FSNListViewDataSource *)[view dataSource];
  [view showContentsOfNode: [FSNode nodeWithPath: root]];

  /* The first sort by size reads each size, once. */
  [ds setSortColumnId: @"size" ascending: YES];

  reps = [[[ds reps] copy] autorelease];
  for (i = 1; i < [reps count] && ordered; i++)
    {
      ordered = FSNAllocatedSizeOfPath ([[[reps objectAtIndex: i - 1] node] path])
                <= FSNAllocatedSizeOfPath ([[[reps objectAtIndex: i] node] path]);
    }
  PASS ([reps count] == Count && ordered, "%lu files are sorted by size",
        (unsigned long)Count);

  /* From size order to name order and back again: the same shuffle both
   * ways, the comparator the only difference. */
  start = [NSDate date];
  [ds setSortColumnId: @"name" ascending: YES];
  byName = [[NSDate date] timeIntervalSinceDate: start];

  start = [NSDate date];
  [ds setSortColumnId: @"size" ascending: YES];
  took = [[NSDate date] timeIntervalSinceDate: start];
  PASS (took < byName * Ratio,
        "sorting %lu files by size takes %.3f s, by name %.3f s (under %.1f times)",
        (unsigned long)Count, took, byName, Ratio);

  [view release];
  [fm removeItemAtPath: root error: NULL];
  [arp release];
  return 0;
}
