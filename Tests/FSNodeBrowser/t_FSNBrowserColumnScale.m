/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A browser column of thousands of files selects, gains and loses rows
 * without comparing every row with every other one. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNBrowserCell.h"
#import "FSNode.h"

static const NSUInteger Count = 8000;
static const NSUInteger Changed = 2000;
static const NSTimeInterval Budget = 0.5;

static NSString *
nameAt(NSUInteger i)
{
  return [NSString stringWithFormat: @"f%05lu", (unsigned long)i];
}

static NSUInteger
selectedCount(FSNBrowserColumn *col)
{
  return [[[col cmatrix] selectedCells] count];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"fsncolscale-%d", getpid()]];
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *nodes = [NSMutableArray array];
  NSMutableArray *added = [NSMutableArray array];
  FSNBrowser *browser;
  FSNBrowserColumn *col;
  NSDate *start;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  for (i = 0; i < Count; i++)
    {
      NSString *path = [root stringByAppendingPathComponent: nameAt(i)];

      [[NSData data] writeToFile: path atomically: NO];
      [names addObject: nameAt(i)];
      [nodes addObject: [FSNode nodeWithPath: path]];
    }

  browser = [[FSNBrowser alloc] initWithBaseNode: [FSNode nodeWithPath: root]
                                  visibleColumns: 3
                                        scroller: nil
                                      cellsIcons: NO
                                      acceptsDnd: NO
                                   editableCells: NO
                                 selectionColumn: NO];
  [browser setFrame: NSMakeRect(0, 0, 602, 300)];
  [browser loadColumnZero];
  col = [browser columnWithPath: root];
  PASS([[[col cmatrix] cells] count] == Count, "the column lists every file");

  start = [NSDate date];
  [col selectCellsWithNames: names sendAction: NO];
  PASS(selectedCount(col) == Count, "selecting by name reaches every row");
  PASS(-[start timeIntervalSinceNow] < Budget, "selecting thousands of rows by name is quick");

  [col unselectAllCells];
  start = [NSDate date];
  [col selectCellsOfNodes: [nodes subarrayWithRange: NSMakeRange(0, Count / 2)] sendAction: NO];
  PASS(selectedCount(col) == Count / 2, "selecting by node reaches exactly those rows");
  PASS(-[start timeIntervalSinceNow] < Budget, "selecting thousands of rows by node is quick");

  start = [NSDate date];
  [col selectCells: [[col cmatrix] cells] sendAction: NO];
  PASS(selectedCount(col) == Count, "selecting cells reaches every row");
  PASS(-[start timeIntervalSinceNow] < Budget, "selecting thousands of cells is quick");

  for (i = Count; i < Count + Changed; i++)
    {
      [[NSData data] writeToFile: [root stringByAppendingPathComponent: nameAt(i)]
                      atomically: NO];
      [added addObject: nameAt(i)];
    }
  start = [NSDate date];
  [col addCellsWithNames: added];
  PASS([[[col cmatrix] cells] count] == Count + Changed, "new files gain rows");
  PASS(-[start timeIntervalSinceNow] < Budget * 4, "thousands of new files are added quickly");

  for (i = Count; i < Count + Changed; i++)
    {
      [fm removeFileAtPath: [root stringByAppendingPathComponent: nameAt(i)] handler: nil];
    }
  start = [NSDate date];
  [col removeCellsWithNames: added];
  PASS([[[col cmatrix] cells] count] == Count, "removed files lose their rows");
  PASS(selectedCount(col) == Count, "the rows that stay keep their selection");
  PASS(-[start timeIntervalSinceNow] < Budget, "thousands of removed files go quickly");

  /* Rows from the middle of a selected column, as a watcher reports a
   * batch of deletions. */
  {
    NSMutableArray *middle = [NSMutableArray array];
    NSMutableSet *shown = [NSMutableSet set];
    NSArray *cells;

    for (i = 1000; i < 2000; i++)
      {
        [fm removeFileAtPath: [root stringByAppendingPathComponent: nameAt(i)] handler: nil];
        [middle addObject: nameAt(i)];
      }
    [col removeCellsWithNames: middle];
    cells = [[col cmatrix] cells];
    for (i = 0; i < [cells count]; i++)
      {
        [shown addObject: [[[cells objectAtIndex: i] node] name]];
      }
    PASS([cells count] == Count - 1000 && [shown count] == [cells count]
           && [shown containsObject: nameAt(999)] && [shown containsObject: nameAt(2000)]
           && [shown containsObject: nameAt(1500)] == NO,
         "rows from the middle go, every other row stays once");
    PASS(selectedCount(col) == Count - 1000, "the rows that stay keep their selection");
  }

  [browser release];
  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
