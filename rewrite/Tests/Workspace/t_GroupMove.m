/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Icons moved inside their view stay inside it, and a group meets an edge
 * in formation (S-CORE-087, T-041); the cases come from the old
 * application's own test of the same rule. */

#import "GWLayoutHost.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-CORE-087 a moved group stays inside its view")
  NSRect bounds = NSMakeRect(0, 0, 400, 300);
  NSRect icon = NSMakeRect(100, 100, 64, 64);
  NSSize d = GWClampedGroupOffset(icon, bounds, NSMakeSize(50, -30));
  PASS(d.width == 50 && d.height == -30, "a move that stays inside is left alone");
  d = GWClampedGroupOffset(icon, bounds, NSMakeSize(1000, 0));
  PASS(NSMaxX(icon) + d.width == NSMaxX(bounds), "a move past the right edge stops there");
  d = GWClampedGroupOffset(icon, bounds, NSMakeSize(-1000, 0));
  PASS(NSMinX(icon) + d.width == NSMinX(bounds), "a move past the left edge stops there");
  d = GWClampedGroupOffset(icon, bounds, NSMakeSize(0, 1000));
  PASS(NSMaxY(icon) + d.height == NSMaxY(bounds), "a move past the far edge stops there");
  d = GWClampedGroupOffset(icon, bounds, NSMakeSize(0, -1000));
  PASS(NSMinY(icon) + d.height == NSMinY(bounds), "a move past the near edge stops there");

  NSRect a = NSMakeRect(300, 100, 64, 64);
  NSRect b = NSMakeRect(200, 100, 64, 64);
  d = GWClampedGroupOffset(NSUnionRect(a, b), bounds, NSMakeSize(500, 0));
  PASS(NSMaxX(a) + d.width == NSMaxX(bounds), "the leading icon of a group stops at the edge");
  d = GWClampedGroupOffset(NSUnionRect(a, b), bounds, NSMakeSize(-500, 0));
  PASS(NSMinX(b) + d.width == NSMinX(bounds), "so does the other side's");

  d = GWClampedGroupOffset(NSMakeRect(-50, 100, 600, 64), bounds, NSZeroSize);
  PASS(-50 + d.width == NSMinX(bounds), "a group wider than the view keeps to the left edge");
  d = GWClampedGroupOffset(NSMakeRect(100, 600, 64, 64), NSMakeRect(0, 500, 400, 300),
                           NSMakeSize(0, -1000));
  PASS(600 + d.height == 500, "the view's own origin counts");
  END_SET("S-CORE-087 a moved group stays inside its view")
  [pool release];
  return 0;
}
