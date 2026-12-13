/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListSizeSort - sorting a large folder by size reads the size of each
 * file once, not once per comparison: ten thousand files take over 100k
 * comparisons.  The files are emptied after the first sort, so a comparator
 * that went back to the disk would see every size as zero and fall back to
 * name order; a wall-clock ratio was too noisy on shared CI machines. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "FSNFunctions.h"

static const NSUInteger Count = 10000;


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
  NSArray *sizeOrder;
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

  sizeOrder = [reps valueForKey: @"node"];
  for (i = 0; i < Count; i++)
    {
      [[NSData data] writeToFile: [root stringByAppendingPathComponent:
                                         [NSString stringWithFormat: @"f%05lu", (unsigned long)i]]
                      atomically: NO];
    }

  /* To name order and back: only sizes kept from the first read can put
   * the emptied files back in the order of their old sizes. */
  [ds setSortColumnId: @"name" ascending: YES];
  [ds setSortColumnId: @"size" ascending: YES];
  PASS ([[[ds reps] valueForKey: @"node"] isEqualToArray: sizeOrder],
        "sorting by size again uses the sizes read the first time");

  [view release];
  [fm removeItemAtPath: root error: NULL];
  [arp release];
  return 0;
}
