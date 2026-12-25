/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The bounce of a launching tile (S-DOCK-022): its height, rhythm and
 * curve, and the side it goes to. */

#include "GWDockBounce.m"
#import "Testing.h"

static BOOL Near(CGFloat a, CGFloat b)
{
  return fabs(a - b) < 0.01;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  /* Measured on the earlier Workspace: the icon rises 17 points (26 pixels
   * at scale 1.5) in a hop of 0.4 s that starts every 0.9 s, on a thrown
   * body's arc. */
  START_SET("S-DOCK-022 the bounce curve")
  PASS(Near(GWDockBouncePeriod, 0.9) && Near(GWDockBounceHopTime, 0.4),
       "a hop of 0.4 s starts every 0.9 s");
  PASS(Near(GWDockBounceLift(0), 0), "the bounce starts from rest");
  PASS(Near(GWDockBounceLift(0.2), 17), "the top of the hop is 17 points up");
  PASS(Near(GWDockBounceLift(0.1), 12.75) && Near(GWDockBounceLift(0.05), 7.4375),
       "it rises fast and slows near the top, as a thrown body does");
  PASS(Near(GWDockBounceLift(0.1), GWDockBounceLift(0.3)), "it falls as it rose");
  PASS(Near(GWDockBounceLift(0.4), 0) && Near(GWDockBounceLift(0.6), 0) &&
           Near(GWDockBounceLift(0.89), 0),
       "it rests for the rest of the period");
  PASS(Near(GWDockBounceLift(0.9 * 5 + 0.1), 12.75), "every period hops the same");
  PASS(Near(GWDockBounceLift(-1), 0), "nothing hops before the bounce starts");
  END_SET("S-DOCK-022 the bounce curve")

  START_SET("S-DOCK-022 the bounce goes away from the screen edge")
  NSRect icon = NSMakeRect(100, 10, 48, 48);
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeBottom), NSMakeRect(100, 27, 48, 48)),
       "a Dock at the bottom bounces up");
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeLeft), NSMakeRect(117, 10, 48, 48)),
       "a Dock on the left bounces to the right");
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeRight), NSMakeRect(83, 10, 48, 48)),
       "a Dock on the right bounces to the left");
  END_SET("S-DOCK-022 the bounce goes away from the screen edge")

  [pool release];
  return 0;
}
