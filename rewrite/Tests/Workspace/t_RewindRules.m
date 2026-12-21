/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Rewind panel's geometry (S-VIEW-353) and the numbering of its
 * background requests (S-VIEW-357). */

#import "GWRewindRules.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-VIEW-353 the panel's geometry")
  PASS(NSEqualSizes(GWRewindContentSize(), NSMakeSize(640, 420)), "640 by 420 points when made")
  PASS(NSEqualSizes(GWRewindMinimumContentSize(), NSMakeSize(420, 300)),
       "the minimum is the minimum window width by 300")
  GWRewindFrames f = GWRewindLayoutFrames(GWRewindContentSize());
  PASS(NSEqualRects(f.title, NSMakeRect(20, 382, 600, 18)), "a title line 18 points high")
  PASS(NSEqualRects(f.snapshots, NSMakeRect(20, 56, 220, 318)), "the snapshot list is 220 wide")
  PASS(NSEqualRects(f.items, NSMakeRect(252, 56, 368, 318)), "the item list fills the rest")
  PASS(NSEqualRects(f.schedule, NSMakeRect(20, 20, 92, 24)), "Schedule... at the left")
  PASS(NSEqualRects(f.restore, NSMakeRect(548, 20, 72, 24)), "Restore at the right")
  PASS(NSEqualRects(f.show, NSMakeRect(444, 20, 92, 24)),
       "Show Snapshot is 20 wider than the minimum and left of Restore")
  PASS(NSEqualRects(f.spinner, NSMakeRect(124, 24, 16, 16)), "a 16 point spinner right of Schedule")
  PASS(NSEqualRects(f.status, NSMakeRect(148, 24, 284, 16)),
       "the status line fills up to Show Snapshot")
  END_SET("S-VIEW-353 the panel's geometry")

  START_SET("S-VIEW-357 request numbering")
  GWRewindRequests *requests = [[GWRewindRequests alloc] init];
  NSUInteger first = [requests begin];
  PASS([requests isCurrent:first], "the latest request is current")
  NSUInteger second = [requests begin];
  PASS(second != first && [requests isCurrent:second], "a new request has its own number")
  PASS(![requests isCurrent:first], "a result of the earlier request is dropped")
  [requests begin];
  PASS(![requests isCurrent:second], "leaving the folder drops a pending result")
  [requests release];
  END_SET("S-VIEW-357 request numbering")
  [pool release];
  return 0;
}
