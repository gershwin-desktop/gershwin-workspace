/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The words and the arithmetic of a progress row: titles (S-OPS-205), the
 * remaining time and the rate behind it (S-OPS-207). */

#include "GWOperationsProgress.m"
#import "Testing.h"

/* The row quotes names in curly quotes. */
#define Q(name) @"\u201c" name @"\u201d"

static NSDictionary *Counters(NSUInteger done, NSUInteger total)
{
  return @{
    GWOperationObjectsCompleteKey : @(done),
    GWOperationTotalObjectsKey : @(total)
  };
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *one = @[ @"x" ];
  NSArray *three = @[ @"x", @"y", @"z" ];
  GWOperationStage run = GWOperationStageRunning;

  START_SET("S-OPS-205 titles while counting")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, one, @"/d/y", GWOperationStagePreflighting, nil),
             @"Preparing to copy...", "copy")
  PASS_EQUAL(GWProgressTitle(GWOperationKindMove, one, @"/d/y", GWOperationStagePreflighting, nil),
             @"Preparing to move...", "move")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDuplicate, one, nil, GWOperationStageUndefined, nil),
             @"Preparing to duplicate...", "duplicate")
  PASS_EQUAL(GWProgressTitle(GWOperationKindLink, one, nil, GWOperationStagePreflighting, nil),
             @"Preparing to link...", "link")
  PASS_EQUAL(GWProgressTitle(GWOperationKindAlias, one, nil, GWOperationStagePreflighting, nil),
             @"Preparing to make aliases...", "make aliases")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDelete, one, nil, GWOperationStagePreflighting, nil),
             @"Preparing to delete...", "delete")
  PASS_EQUAL(GWProgressTitle(GWOperationKindTrash, one, nil, GWOperationStagePreflighting, nil),
             @"Preparing to move to the Trash...", "Trash")
  PASS_EQUAL(GWProgressTitle(GWOperationKindEmptyTrash, @[], nil, GWOperationStagePreflighting, nil),
             @"Preparing to empty the Trash...", "Empty Trash")
  END_SET("S-OPS-205 titles while counting")

  START_SET("S-OPS-205 titles of one item")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, one, @"/d/y", run, Counters(0, 1)),
             @"Copying " Q("x") @" to " Q("y"), "copy")
  PASS_EQUAL(GWProgressTitle(GWOperationKindMove, one, @"/d/y", run, Counters(0, 1)),
             @"Moving " Q("x") @" to " Q("y"), "move")
  PASS_EQUAL(GWProgressTitle(GWOperationKindTrash, one, nil, run, Counters(0, 1)),
             @"Moving " Q("x") @" to the Trash", "Trash")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDuplicate, one, nil, run, Counters(0, 1)),
             @"Duplicating " Q("x"), "duplicate")
  PASS_EQUAL(GWProgressTitle(GWOperationKindLink, one, @"/d/y", run, Counters(0, 1)),
             @"Linking " Q("x") @" into " Q("y"), "link")
  PASS_EQUAL(GWProgressTitle(GWOperationKindAlias, one, nil, run, Counters(0, 1)),
             @"Making an alias of " Q("x"), "alias")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDelete, one, nil, run, Counters(0, 1)),
             @"Deleting " Q("x"), "delete")
  PASS_EQUAL(GWProgressTitle(GWOperationKindEmptyTrash, one, nil, run, Counters(0, 1)),
             @"Emptying the Trash", "Empty Trash")
  /* The totals count the folder itself and its 340 entries; the title
   * counts what is inside it, as the old application does (a folder of
   * 20000 files is "of 20000 items"); the folder is done last. */
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, one, @"/d/y", run, Counters(3, 341)),
             @"Copying 4 of 340 items to " Q("y"),
             "a one-item request that is a folder of many counts the items inside it")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, one, @"/d/y", run, Counters(0, 341)),
             @"Copying 1 of 340 items to " Q("y"), "it starts at 1")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, one, @"/d/y", run, Counters(341, 341)),
             @"Copying 340 of 340 items to " Q("y"), "and never passes the items inside")
  END_SET("S-OPS-205 titles of one item")

  START_SET("S-OPS-701 titles of Compress and Extract")
  PASS_EQUAL(
      GWProgressTitle(GWOperationKindCompress, one, @"/d", GWOperationStagePreflighting, nil),
      @"Preparing to compress...", "compress while counting")
  PASS_EQUAL(
      GWProgressTitle(GWOperationKindExtract, @[ @"a.zip" ], @"/d", GWOperationStageUndefined, nil),
      @"Preparing to extract...", "extract while listing")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCompress, one, @"/d", run, Counters(0, 1)),
             @"Compressing " Q("x"), "one file")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCompress, three, @"/d", run, Counters(4, 9)),
             @"Compressing 5 of 9 items", "several items")
  PASS_EQUAL(GWProgressTitle(GWOperationKindExtract, @[ @"a.zip" ], @"/d", run, Counters(2, 10)),
             @"Extracting 3 of 10 items from " Q("a.zip"),
             "an archive counts its members, all of them")
  PASS_EQUAL(GWProgressTitle(GWOperationKindExtract, @[ @"a.gz" ], @"/d", run, Counters(0, 1)),
             @"Extracting " Q("a.gz"), "one compressed file")
  END_SET("S-OPS-701 titles of Compress and Extract")

  START_SET("S-OPS-205 titles of several items")
  PASS_EQUAL(GWProgressTitle(GWOperationKindCopy, three, @"/d/Documents", run, Counters(11, 340)),
             @"Copying 12 of 340 items to " Q("Documents"), "copy")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDuplicate, three, nil, run, Counters(2, 9)),
             @"Duplicating 3 of 9 items", "duplicate")
  PASS_EQUAL(GWProgressTitle(GWOperationKindEmptyTrash, @[], nil, run, Counters(4, 20)),
             @"Emptying the Trash: 5 of 20 items", "Empty Trash")
  PASS_EQUAL(GWProgressTitle(GWOperationKindTrash, three, nil, run, Counters(0, 3)),
             @"Moving 1 of 3 items to the Trash", "the first item shows 1 of 3, never 0 of 3")
  PASS_EQUAL(GWProgressTitle(GWOperationKindDelete, three, nil, run, Counters(3, 3)),
             @"Deleting 3 of 3 items", "the count never passes the total")
  END_SET("S-OPS-205 titles of several items")

  START_SET("S-OPS-207 the wording of the remaining time")
  PASS_EQUAL(GWRemainingTimeText(56), @"About a minute", "past 55 seconds is a minute")
  PASS_EQUAL(GWRemainingTimeText(90), @"About a minute", "up to 90 seconds")
  PASS_EQUAL(GWRemainingTimeText(91), @"About 2 minutes", "then minutes")
  PASS_EQUAL(GWRemainingTimeText(600), @"About 10 minutes", "ten minutes")
  PASS_EQUAL(GWRemainingTimeText(59.4 * 60), @"About 59 minutes", "up to 59.5 minutes")
  PASS_EQUAL(GWRemainingTimeText(60 * 60), @"About an hour", "an hour")
  PASS_EQUAL(GWRemainingTimeText(90 * 60), @"About an hour", "up to 90 minutes")
  PASS_EQUAL(GWRemainingTimeText(90 * 60 + 60), @"About 2 hours", "then hours")
  PASS_EQUAL(GWRemainingTimeText(5 * 3600), @"About 5 hours", "five hours")
  END_SET("S-OPS-207 the wording of the remaining time")

  START_SET("S-OPS-207 the estimate")
  GWProgressEstimate *e = [[[GWProgressEstimate alloc] init] autorelease];
  PASS([e remainingAtTime:0] < 0, "nothing is promised before any work")
  [e noteDone:0 ofTotal:100 atTime:10];
  [e noteDone:10 ofTotal:100 atTime:11];
  PASS([e remainingAtTime:11] < 0, "none in the first two seconds")
  [e noteDone:20 ofTotal:100 atTime:12];
  PASS(fabs([e remainingAtTime:12] - 8) < 0.001, "then work left over the rate")
  [e noteDone:50 ofTotal:100 atTime:12.2];
  PASS(fabs([e remainingAtTime:12.2] - 5) < 0.001,
       "a sample shorter than half a second does not change the rate")
  [e noteDone:50 ofTotal:100 atTime:13];
  /* The rate over 12 to 13 s is 30 per second; 0.7 * 10 + 0.3 * 30 = 16. */
  PASS(fabs([e remainingAtTime:13] - 50.0 / 16.0) < 0.001, "the newest sample weighs 0.3")
  GWProgressEstimate *idle = [[[GWProgressEstimate alloc] init] autorelease];
  [idle noteDone:5 ofTotal:100 atTime:0];
  [idle noteDone:5 ofTotal:100 atTime:5];
  PASS([idle remainingAtTime:5] < 0, "none while no rate is known")
  END_SET("S-OPS-207 the estimate")

  [pool release];
  return 0;
}
