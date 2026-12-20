/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0248: the flight to the Trash is a cubic bow from the start to the
 * target, bowed upward with no zero-width arc, and ends exactly on the
 * target.  (Its timing from elapsed wall-clock time is in the timer, which
 * needs a display.) */

#include "GWTrashFlightPath.m"
#import "Testing.h"

static NSPoint Centre(NSRect rect)
{
  return NSMakePoint(NSMidX(rect), NSMidY(rect));
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect start = NSMakeRect(100, 100, 64, 64);
  NSRect end = NSMakeRect(700, 20, 32, 32);

  START_SET("Q-B-0248 flight path")
  {
    NSRect middle = GWTrashFlightRectAtTime(start, end, 0.5);
    NSPoint mid = Centre(middle);
    NSPoint a = Centre(start);
    NSPoint b = Centre(end);
    CGFloat dx = b.x - a.x;
    CGFloat dy = b.y - a.y;
    CGFloat length = sqrt(dx * dx + dy * dy);
    /* The distance of the midpoint from the straight line. */
    CGFloat off = ((mid.x - a.x) * -dy + (mid.y - a.y) * dx) / length;

    PASS(NSEqualRects(GWTrashFlightRectAtTime(start, end, 0), start),
         "it starts exactly on the start");
    PASS(NSEqualRects(GWTrashFlightRectAtTime(start, end, -1), start), "before the start, too");
    PASS(NSEqualRects(GWTrashFlightRectAtTime(start, end, 1), end),
         "it ends exactly on the target");
    PASS(NSEqualRects(GWTrashFlightRectAtTime(start, end, 3), end), "and stays there after");
    PASS(fabs(GWTrashFlightEaseInOut(0.5) - 0.5) < 1e-9 &&
             fabs(GWTrashFlightEaseInOut(0.25) + GWTrashFlightEaseInOut(0.75) - 1) < 1e-9,
         "the easing is symmetric");
    PASS(fabs(fabs(off) - 0.75 * GWTrashFlightBowFraction * length) < 1e-6,
         "the midpoint bows by 0.75 of the bow fraction of the distance");
    PASS(mid.y > (a.y + b.y) / 2, "and bows upward");
    PASS(fabs(NSWidth(middle) - (NSWidth(start) + NSWidth(end)) / 2) < 1e-6,
         "the size runs from the start's to the target's");
  }
  END_SET("Q-B-0248 flight path")

  START_SET("Q-B-0248 vertical and degenerate paths")
  {
    NSRect up = NSMakeRect(300, 0, 40, 40);
    NSRect down = NSMakeRect(300, 500, 40, 40);
    NSPoint mid = Centre(GWTrashFlightRectAtTime(down, up, 0.5));
    NSPoint mid2 = Centre(GWTrashFlightRectAtTime(up, down, 0.5));

    PASS(fabs(mid.x - 320) > 1.0 && fabs(mid2.x - 320) > 1.0,
         "a straight vertical path still bows, sideways: no zero-width arc");
    PASS(NSEqualRects(GWTrashFlightRectAtTime(start, start, 1), start) &&
             fabs(Centre(GWTrashFlightRectAtTime(start, start, 0.5)).x - Centre(start).x) < 1e-9,
         "start and target at one place stay put without dividing by zero");
  }
  END_SET("Q-B-0248 vertical and degenerate paths")

  [pool release];
  return 0;
}
