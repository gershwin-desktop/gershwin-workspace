/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where the Info windows and the progress window open (S-INSP-003,
 * S-OPS-202), and how a stored viewer and preview window fit the screen
 * (Q-C-0104, Q-C-0203). */

#include "GWWindowPlace.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect visible = NSMakeRect(0, 0, 1000, 800);
  NSSize small = NSMakeSize(300, 400);

  START_SET("S-INSP-003 Info window cascade")
  NSPoint first = GWCascadeTopLeft(NSZeroPoint, NO, small, visible, 22);
  PASS(NSEqualPoints(first, NSMakePoint(60, 770)), "the first window starts at the top left");
  NSPoint next = GWCascadeTopLeft(first, YES, small, visible, 22);
  PASS(NSEqualPoints(next, NSMakePoint(82, 748)), "the next steps down and to the right");
  NSSize tall = NSMakeSize(300, 1000);
  NSPoint t = GWCascadeTopLeft(NSMakePoint(100, 700), YES, tall, visible, 22);
  PASS(NSEqualPoints(t, NSMakePoint(122, 678)),
       "a window taller than the screen steps on while its upper half shows");
  t = GWCascadeTopLeft(NSMakePoint(100, 300), YES, tall, visible, 22);
  PASS(NSEqualPoints(t, first), "and starts over once the upper half would not show");
  t = GWCascadeTopLeft(NSMakePoint(690, 500), YES, small, visible, 22);
  PASS(NSEqualPoints(t, first), "the steps start over when the window would not fit on the right");
  t = GWCascadeTopLeft(NSMakePoint(678, 500), YES, small, visible, 22);
  PASS(NSEqualPoints(t, NSMakePoint(700, 478)), "a window ending exactly at the edge fits");
  END_SET("S-INSP-003 Info window cascade")

  START_SET("S-OPS-202 progress window placement")
  NSRect frame = NSMakeRect(0, 0, 460, 100);
  NSArray *screens = @[ [NSValue valueWithRect:NSMakeRect(0, 0, 1000, 800)] ];
  NSRect r = GWProgressPanelFrame(frame, YES, NSMakePoint(100, 500), screens, visible);
  PASS(NSEqualRects(r, NSMakeRect(100, 400, 460, 100)),
       "the stored top-left is used when the window lies on a screen");
  r = GWProgressPanelFrame(frame, YES, NSMakePoint(700, 500), screens, visible);
  PASS(NSEqualRects(r, NSMakeRect(270, 620, 460, 100)),
       "a window not wholly on a screen is centred, 80 below the top");
  r = GWProgressPanelFrame(frame, NO, NSZeroPoint, screens, visible);
  PASS(NSEqualRects(r, NSMakeRect(270, 620, 460, 100)),
       "with nothing stored it is centred near the top");
  END_SET("S-OPS-202 progress window placement")

  START_SET("Q-C-0104 fitting to the screen")
  NSRect inside = NSMakeRect(100, 100, 400, 300);
  PASS(NSEqualRects(GWWindowPlaceFit(inside, visible, 24), inside), "a rectangle inside is kept")
  NSRect high = GWWindowPlaceFit(NSMakeRect(100, 700, 400, 300), visible, 24);
  PASS(NSMaxY(high) + 24 <= NSMaxY(visible) && NSHeight(high) == 300,
       "a window hanging off the top is moved down so that its title bar is on the screen")
  NSRect big = GWWindowPlaceFit(NSMakeRect(0, 0, 2000, 800), visible, 24);
  PASS(NSWidth(big) == 1000 && NSHeight(big) == 776 && NSMaxY(big) + 24 <= NSMaxY(visible),
       "shrunk when larger than the screen, the title bar counted")
  NSRect side = GWWindowPlaceFit(NSMakeRect(800, -50, 400, 300), visible, 24);
  PASS(NSMaxX(side) == 1000 && NSMinY(side) == 0, "moved in from the right and bottom edges")
  END_SET("Q-C-0104 fitting to the screen")

  START_SET("Q-C-0203 content size at a scale factor")
  NSRect scaled = GWWindowPlaceScaled(NSMakeRect(40, 30, 800, 600), 2.0);
  PASS(NSEqualSizes(scaled.size, NSMakeSize(400, 300)), "the size is divided by 2.0")
  PASS(NSEqualPoints(scaled.origin, NSMakePoint(40, 30)), "the origin is not")
  PASS(NSEqualRects(GWWindowPlaceScaled(NSMakeRect(40, 30, 800, 600), 1.0),
                    NSMakeRect(40, 30, 800, 600)),
       "at 1.0 nothing changes")
  END_SET("Q-C-0203 content size at a scale factor")

  [pool release];
  return 0;
}
