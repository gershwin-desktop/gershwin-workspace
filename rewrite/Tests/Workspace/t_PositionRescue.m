/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A stored icon position outside the reachable area is rescued in a view
 * that scrolls and dropped in one that cannot (S-VIEW-033, Q-A-0172,
 * Q-A-0305). */

#import "GWLayoutHost.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-VIEW-033 stored positions off the reachable area")
  NSRect usable = NSMakeRect(100, 22, 800, 600);
  NSValue *v = GWUsablePosition(NSMakePoint(300, 200), 64, usable, YES);
  PASS(v != nil && NSEqualPoints([v pointValue], NSMakePoint(300, 200)),
       "a position inside is used as is in a scrolling view");
  v = GWUsablePosition(NSMakePoint(300, 200), 64, usable, NO);
  PASS(v != nil && NSEqualPoints([v pointValue], NSMakePoint(300, 200)),
       "and in a view that cannot scroll");
  v = GWUsablePosition(NSMakePoint(-500, -40), 64, usable, YES);
  PASS(v != nil && NSEqualPoints([v pointValue], NSMakePoint(132, 54)),
       "a position before the origin is moved to the nearest place with the icon whole");
  v = GWUsablePosition(NSMakePoint(5000, 4000), 64, usable, YES);
  PASS(v != nil && NSEqualPoints([v pointValue], NSMakePoint(5000, 4000)),
       "a position far along is reachable by scrolling and kept");
  v = GWUsablePosition(NSMakePoint(5000, 300), 64, usable, NO);
  PASS(v == nil, "a view that cannot scroll drops a position beyond its far edge");
  v = GWUsablePosition(NSMakePoint(110, 300), 64, usable, NO);
  PASS(v == nil, "and one under the Dock strip, where the icon is not whole inside");
  v = GWUsablePosition(NSMakePoint(868, 590), 64, usable, NO);
  PASS(v != nil, "an icon touching the far edges is kept");
  END_SET("S-VIEW-033 stored positions off the reachable area")
  [pool release];
  return 0;
}
