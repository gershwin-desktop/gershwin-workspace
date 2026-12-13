/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Where a folder window with no place of its own opens: down and to the
 * right of the key window, or at the top left of the screen when no window
 * is key - and never exactly over a window already open, which would hide
 * it completely.  A folder sprung open during a drag has no key window to
 * go by, and opened right over the window the drag came from. */

#include "GWWindowCascade.m"
#import "Testing.h"

static NSValue *rect(CGFloat x, CGFloat y, CGFloat w, CGFloat h)
{
  return [NSValue valueWithRect:NSMakeRect(x, y, w, h)];
}

static BOOL sameTopLeft(NSRect a, NSRect b)
{
  return NSMinX(a) == NSMinX(b) && NSMaxY(a) == NSMaxY(b);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect area = NSMakeRect(0, 64, 800, 514);
  NSRect proposed = NSMakeRect(200, 200, 516, 300);
  NSRect first, placed;
  NSArray *open;

  first = GWCascadedWindowRect(proposed, [NSArray array], NSNotFound, area);
  PASS(NSMinX(first) == GWCascadeShift && NSMaxY(first) == NSMaxY(area) - GWCascadeShift,
       "the first window opens at the top left of the screen");
  PASS(NSEqualSizes(first.size, proposed.size), "at the size proposed");

  open = [NSArray arrayWithObject:[NSValue valueWithRect:first]];
  placed = GWCascadedWindowRect(proposed, open, NSNotFound, area);
  PASS(sameTopLeft(placed, first) == NO, "a second one with no key window does not cover it");
  PASS(NSMinX(placed) > NSMinX(first) && NSMaxY(placed) < NSMaxY(first),
       "it steps down and to the right of it");

  open = [NSArray arrayWithObjects:rect(300, 200, 400, 300), nil];
  placed = GWCascadedWindowRect(NSMakeRect(0, 0, 200, 200), open, 0, area);
  PASS(NSMinX(placed) == 300 + GWCascadeShift && NSMaxY(placed) == 500 - GWCascadeShift,
       "with a key window, the new one opens down and to the right of it");

  open = [NSArray arrayWithObjects:rect(500, 200, 200, 300), nil];
  placed = GWCascadedWindowRect(proposed, open, 0, area);
  PASS(NSMaxX(placed) <= NSMaxX(area), "and stays on the screen (right edge %.0f)",
       NSMaxX(placed));
  placed = GWCascadedWindowRect(NSMakeRect(0, 0, 200, 400), open, 0, area);
  PASS(NSMinY(placed) >= NSMinY(area), "at the bottom too (bottom edge %.0f)", NSMinY(placed));

  [arp release];
  return 0;
}
