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
  PASS(NSEqualPoints(first, NSMakePoint(650, 776)),
       "the first window starts right of the middle, below the top");
  NSPoint next = GWCascadeTopLeft(first, YES, small, visible, 22);
  PASS(NSEqualPoints(next, NSMakePoint(672, 754)), "the next steps down and to the right");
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
  PASS(GWProgressPanelStoresMove(NO, YES), "a move of the visible window is the user's, stored");
  PASS(!GWProgressPanelStoresMove(NO, NO), "a move before the first show is not");
  PASS(!GWProgressPanelStoresMove(YES, YES), "nor is the window's own layout while it shows");
  END_SET("S-OPS-202 progress window placement")

  START_SET("S-OPS-203 progress window geometry")
  NSSize one = GWProgressPanelContentSize(1, 460, 64, 4, 15);
  PASS(one.width == 460 && one.height == 64, "one row: 460 wide, one row tall");
  NSSize none = GWProgressPanelContentSize(0, 460, 64, 4, 15);
  PASS(NSEqualSizes(none, one), "with no rows it keeps the room of one");
  NSSize two = GWProgressPanelContentSize(2, 460, 64, 4, 15);
  PASS(two.width == 460 && two.height == 2 * 64 + 1, "two rows and the one-point line between");
  NSSize four = GWProgressPanelContentSize(4, 460, 64, 4, 15);
  PASS(four.width == 460 && four.height == 4 * 64 + 3, "four rows show whole, with no scroller");
  NSSize five = GWProgressPanelContentSize(5, 460, 64, 4, 15);
  PASS(five.height == four.height && five.width == 460 + 15,
       "a fifth row keeps the height of four and brings the scroller beside them");
  PASS(NSEqualRects(GWProgressRowFrame(0, 460, 64), NSMakeRect(0, 0, 460, 64)) &&
           NSEqualRects(GWProgressRowFrame(2, 460, 64), NSMakeRect(0, 130, 460, 64)),
       "rows from the top, each one row and one point below the last");
  PASS(NSEqualRects(GWProgressSeparatorRect(1, 460, 64), NSMakeRect(0, 64, 460, 1)) &&
           NSEqualRects(GWProgressSeparatorRect(3, 460, 64), NSMakeRect(0, 194, 460, 1)),
       "a one-point line fills the gap above each row but the first");
  NSRect kept = GWFrameKeepingTop(NSMakeRect(100, 300, 460, 100), NSMakeSize(460, 229));
  PASS(NSEqualRects(kept, NSMakeRect(100, 171, 460, 229)),
       "a new size keeps the left and top edges where they are");
  END_SET("S-OPS-203 progress window geometry")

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

  START_SET("S-VIEW-323 where a new viewer window opens")
  NSSize frameSize = NSMakeSize(860, 622);
  NSRect screen = NSMakeRect(0, 0, 1920, 1080);
  NSRect free = NSMakeRect(0, 64, 1920, 994);
  NSRect one = GWNewViewerFrame(frameSize, NO, NSZeroRect, NO, screen, free);
  PASS(NSEqualRects(one, NSMakeRect(100, 358, 860, 622)),
       "the first window has its top left 100 points in from the top left of the screen");
  NSRect two = GWNewViewerFrame(frameSize, NO, one, YES, screen, free);
  PASS(NSEqualRects(two, NSMakeRect(200, 217, 860, 622)),
       "the next steps 100 points right and 141 down from the one in front");
  NSRect three = GWNewViewerFrame(frameSize, NO, two, YES, screen, free);
  PASS(NSEqualRects(three, NSMakeRect(300, 114, 860, 622)),
       "a window is kept 50 points above the bottom of the free area");
  NSRect small1 = NSMakeRect(0, 0, 1024, 768);
  NSRect smallFree = NSMakeRect(0, 64, 1024, 682);
  one = GWNewViewerFrame(frameSize, NO, NSZeroRect, NO, small1, smallFree);
  PASS(NSEqualRects(one, NSMakeRect(100, 114, 860, 622)),
       "on a smaller screen the first window is pushed up to keep that distance");
  two = GWNewViewerFrame(frameSize, NO, one, YES, small1, smallFree);
  PASS(NSEqualRects(two, NSMakeRect(114, 114, 860, 622)),
       "and the next is kept 50 points from the right edge");
  one = GWNewViewerFrame(frameSize, NO, NSZeroRect, NO, NSMakeRect(0, 0, 800, 600),
                         NSMakeRect(0, 64, 800, 514));
  PASS(NSEqualRects(one, NSMakeRect(0, 64, 800, 514)),
       "a window larger than the free area fills it");
  NSSize spatialSize = NSMakeSize(516, 322);
  NSRect s1 = GWNewViewerFrame(spatialSize, YES, NSZeroRect, NO, NSMakeRect(0, 0, 1280, 1024),
                               NSMakeRect(0, 64, 1280, 958));
  PASS(NSEqualRects(s1, NSMakeRect(100, 602, 516, 322)),
       "the first spatial window is 516 by 322, 100 points from the top left");
  NSRect s2 = GWNewViewerFrame(spatialSize, YES, s1, YES, NSMakeRect(0, 0, 1280, 1024),
                               NSMakeRect(0, 64, 1280, 958));
  PASS(NSEqualRects(s2, NSMakeRect(200, 502, 516, 322)),
       "the next spatial window steps 100 right and 100 down");
  NSRect tiny = NSMakeRect(0, 0, 800, 600);
  NSRect tinyFree = NSMakeRect(0, 64, 800, 514);
  s1 = GWNewViewerFrame(spatialSize, YES, NSZeroRect, NO, tiny, tinyFree);
  s2 = GWNewViewerFrame(spatialSize, YES, s1, YES, tiny, tinyFree);
  NSRect s3 = GWNewViewerFrame(spatialSize, YES, s2, YES, tiny, tinyFree);
  PASS(NSEqualRects(s1, NSMakeRect(100, 178, 516, 322)) &&
           NSEqualRects(s2, NSMakeRect(200, 78, 516, 322)),
       "on a small screen the first spatial windows keep the steps");
  PASS(NSEqualRects(s3, NSMakeRect(234, 64, 516, 322)),
       "a spatial window may touch the bottom of the free area but stays 50 from the right edge");
  END_SET("S-VIEW-323 where a new viewer window opens")

  START_SET("S-VIEW-323 past a taken corner")
  NSRect area = NSMakeRect(0, 64, 1024, 682);
  NSRect taken = NSMakeRect(200, 280, 516, 322);
  NSArray *others = @[ [NSValue valueWithRect:taken] ];
  PASS(NSEqualRects(GWFramePastTakenCorners(taken, others, 100, area),
                    NSMakeRect(300, 180, 516, 322)),
       "a spatial window steps 100 past a taken corner")
  NSArray *two =
      @[ [NSValue valueWithRect:taken], [NSValue valueWithRect:NSMakeRect(300, 180, 516, 322)] ];
  PASS(NSEqualRects(GWFramePastTakenCorners(taken, two, 100, area), NSMakeRect(400, 80, 516, 322)),
       "and on past the next one")
  NSRect low = NSMakeRect(458, 64, 516, 322);
  PASS(NSEqualRects(GWFramePastTakenCorners(low, @[ [NSValue valueWithRect:low] ], 100, area), low),
       "where it can step no further it shares the corner")
  END_SET("S-VIEW-323 past a taken corner")

  START_SET("S-PREF-001 the Preferences window stays clear of the Dock")
  NSRect usable = NSMakeRect(0, 64, 800, 514);
  PASS(NSEqualRects(GWFrameClearOfBottom(NSMakeRect(81, 20, 396, 325), usable),
                    NSMakeRect(81, 64, 396, 325)),
       "a window reaching under the Dock moves up until its bottom clears it")
  PASS(NSEqualRects(GWFrameClearOfBottom(NSMakeRect(81, 200, 396, 325), usable),
                    NSMakeRect(81, 200, 396, 325)),
       "a window clear of it stays where it is")
  PASS(NSEqualRects(GWFrameClearOfBottom(NSMakeRect(81, 20, 396, 600), usable),
                    NSMakeRect(81, -22, 396, 600)),
       "one taller than the usable area keeps its top, and title bar, at the top")
  END_SET("S-PREF-001 the Preferences window stays clear of the Dock")

  [pool release];
  return 0;
}
