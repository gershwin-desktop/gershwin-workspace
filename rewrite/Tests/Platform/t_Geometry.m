/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Coordinate conversion, the primary monitor rule, struts, the birth
 * animation property and the Dock's pointer reading, without a display. */

#import "GWGeometry.h"
#import "Testing.h"

static BOOL StrutIs(const long strut[12], const long expected[12])
{
  int i;

  for (i = 0; i < 12; i++) {
    if (strut[i] != expected[i]) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  @autoreleasepool {
    long strut[12];
    long values[9];

    START_SET("coordinates (S-PLAT-202, S-PLAT-206)")
    {
      NSRect rect = NSMakeRect(10, 20, 30, 40);
      PASS(NSEqualRects(GWFlipRect(rect, 768), NSMakeRect(10, 708, 30, 40)),
           "Y down from the top becomes Y up from the bottom");
      PASS(NSEqualRects(GWFlipRect(GWFlipRect(rect, 768), 768), rect),
           "the conversion is its own inverse");
      PASS(NSEqualRects(GWRootRectFromScreenRect(NSMakeRect(10.4, 20.6, 30.2, 40), 768),
                        NSMakeRect(10, 707, 31, 41)),
           "rectangles for the window manager are rounded outwards to whole pixels");
      PASS(NSEqualRects(GWScreenRectFromRootRect(NSMakeRect(0, 1436, 200, 100), 1536),
                        NSMakeRect(0, 0, 200, 100)),
           "screen coordinates are device pixels like the root's, whatever the scale");
      PASS(NSEqualRects(GWScaledRect(NSMakeRect(10, 20, 30, 40), 1.5), NSMakeRect(15, 30, 45, 60)),
           "a layout in points is the screen divided by the scale");
      PASS(NSEqualRects(GWScaledRect(NSMakeRect(10, 20, 30, 40), 0), NSMakeRect(10, 20, 30, 40)),
           "a scale of zero counts as 1");
      PASS(
          NSEqualRects(GWScreenRectFromViewRect(NSMakeRect(4, 6, 64, 64), NSMakePoint(100, 0), 1.5),
                       NSMakeRect(106, 9, 96, 96)),
          "a view's rectangle in points lands on the screen from the window's pixel origin");
      PASS(NSEqualPoints(GWViewPointFromScreenPoint(NSMakePoint(106, 9), NSMakePoint(100, 0), 1.5),
                         NSMakePoint(4, 6)),
           "and a screen point goes back into the view");
      PASS(NSEqualRects(GWRoundRectOutward(NSMakeRect(-0.5, 0.5, 1, 1)), NSMakeRect(-1, 0, 2, 2)),
           "rounding outwards covers the fraction on both sides");
    }
    END_SET("coordinates (S-PLAT-202, S-PLAT-206)")

    START_SET("a window along a screen edge (S-PLAT-206)")
    {
      /* A 1200 by 900 pixel monitor at 1.5 is 800 by 600 points; a window
       * 200 points from the top or left end, 300 long and 64 thick. */
      NSRect monitor = NSMakeRect(0, 0, 1200, 900);
      PASS(NSEqualRects(GWEdgeWindowFrame(monitor, GWScreenEdgeBottom, 200, 300, 64, 1.5),
                        NSMakeRect(300, 0, 450, 96)),
           "at the bottom it stands on the edge, sizes and place times the scale");
      PASS(NSEqualRects(GWEdgeWindowFrame(monitor, GWScreenEdgeRight, 200, 300, 64, 1.5),
                        NSMakeRect(1104, 150, 96, 450)),
           "at the right it touches the right edge of the screen in pixels");
      PASS(NSEqualRects(GWEdgeWindowFrame(monitor, GWScreenEdgeLeft, 200, 300, 64, 1.5),
                        NSMakeRect(0, 150, 96, 450)),
           "at the left it touches the left edge, counted from the top");
      PASS(NSEqualRects(
               GWEdgeWindowFrame(NSMakeRect(1200, 0, 800, 600), GWScreenEdgeRight, 0, 600, 64, 1),
               NSMakeRect(1936, 0, 64, 600)),
           "on a second monitor at 1.0 it is the monitor's own edge");
      NSRect odd = GWEdgeWindowFrame(monitor, GWScreenEdgeBottom, 100.3, 200.3, 64.3, 1.5);
      PASS(NSEqualRects(odd, NSIntegralRect(odd)), "the frame is whole pixels");
    }
    END_SET("a window along a screen edge (S-PLAT-206)")

    START_SET("primary monitor (S-PLAT-201)")
    {
      NSRect sideBySide[2] = { NSMakeRect(1920, 0, 1280, 1024), NSMakeRect(0, 0, 1920, 1080) };
      NSRect offset[2] = { NSMakeRect(1920, 0, 1280, 1024), NSMakeRect(3200, 0, 800, 600) };
      PASS(GWPrimaryMonitorIndex(sideBySide, 2, 0) == 0, "the RandR primary wins when lit");
      PASS(GWPrimaryMonitorIndex(sideBySide, 2, -1) == 1,
           "else the monitor holding the root origin");
      PASS(GWPrimaryMonitorIndex(offset, 2, -1) == 0, "else the first lit monitor");
      PASS(GWPrimaryMonitorIndex(offset, 0, -1) == -1, "with none, the whole screen (-1)");
      PASS(GWPrimaryMonitorIndex(sideBySide, 2, 5) == 1, "a primary that is not lit is ignored");
      PASS(NSEqualRects(GWMonitorRectOnRoot(NSMakeRect(0, 0, 1280, 1024), NSMakeSize(1024, 768)),
                        NSMakeRect(0, 0, 1024, 768)),
           "a crtc reported larger than the root shows only the root");
      PASS(NSEqualRects(GWMonitorRectOnRoot(NSMakeRect(1920, 0, 1280, 1024), NSMakeSize(3200, 1080)),
                        NSMakeRect(1920, 0, 1280, 1024)),
           "a crtc within the root is kept as it is");
      PASS(NSIsEmptyRect(GWMonitorRectOnRoot(NSMakeRect(1024, 0, 800, 600), NSMakeSize(1024, 768))),
           "a crtc wholly off the root shows nothing");
    }
    END_SET("primary monitor (S-PLAT-201)")

    START_SET("struts (S-PLAT-103)")
    {
      long bottom[12] = { 0, 0, 0, 60, 0, 0, 0, 0, 0, 0, 200, 1719 };
      long left[12] = { 48, 0, 0, 0, 100, 899, 0, 0, 0, 0, 0, 0 };
      long right[12] = { 0, 50, 0, 0, 0, 0, 0, 1079, 0, 0, 0, 0 };
      long top[12] = { 0, 0, 22, 0, 0, 0, 0, 0, 0, 1919, 0, 0 };
      long none[12] = { 0 };

      GWStrutForBar(NSMakeRect(200, 1020, 1520, 60), NSMakeSize(1920, 1080), GWScreenEdgeBottom,
                    strut);
      PASS(StrutIs(strut, bottom), "a bottom Dock reserves only its own rectangle");
      GWStrutForBar(NSMakeRect(0, 100, 48, 800), NSMakeSize(1920, 1080), GWScreenEdgeLeft, strut);
      PASS(StrutIs(strut, left), "a left Dock");
      GWStrutForBar(NSMakeRect(3790, 0, 50, 1080), NSMakeSize(3840, 1200), GWScreenEdgeRight,
                    strut);
      PASS(StrutIs(strut, right), "a right Dock on the right monitor of two, measured from the "
                                  "root edge, limited to its own extent");
      GWStrutForBar(NSMakeRect(0, 0, 1920, 22), NSMakeSize(1920, 1080), GWScreenEdgeTop, strut);
      PASS(StrutIs(strut, top), "a top bar");
      {
        long shorter[12] = { 0, 0, 0, 280, 0, 0, 0, 0, 0, 0, 1920, 3199 };
        GWStrutForBar(NSMakeRect(1920, 920, 1280, 104), NSMakeSize(3200, 1200), GWScreenEdgeBottom,
                      strut);
        PASS(StrutIs(strut, shorter), "a Dock on a shorter monitor reserves from the root edge to "
                                      "its inner side, over its own extent");
      }
      GWStrutForBar(NSZeroRect, NSMakeSize(1920, 1080), GWScreenEdgeBottom, strut);
      PASS(StrutIs(strut, none), "a hidden Dock releases its edge (S-PLAT-104)");
    }
    END_SET("struts (S-PLAT-103)")

    START_SET("birth animation property (S-PLAT-309)")
    GWBirthAnimationValues(NSMakeRect(100, 200, 64, 0), NSMakeRect(10, 20, 600, 400), 2, values);
    PASS(values[0] == 100 && values[1] == 192 && values[2] == 64 && values[3] == 16,
         "a zero-height source grows to 16 about its centre");
    PASS(values[4] == 10 && values[5] == 20 && values[6] == 600 && values[7] == 400 &&
             values[8] == 2,
         "then the target rectangle and the type");
    PASS(sizeof(values[0]) == sizeof(long), "the values are longs, as Xlib reads 32-bit data");
    END_SET("birth animation property (S-PLAT-309)")

    START_SET("close animation message (S-PLAT-310)")
    {
      long close[5];

      GWCloseAnimationValues(NSMakeRect(936.4, 213.2, 48, 48), close);
      PASS(close[0] == 0 && close[1] == 936 && close[2] == 213 && close[3] == 49 && close[4] == 49,
           "the type comes first (0: shrink into the icon), then the rectangle in whole pixels");
      GWCloseAnimationValues(NSZeroRect, close);
      PASS(close[0] == 2 && close[1] == 0 && close[2] == 0 && close[3] == 0 && close[4] == 0,
           "an empty target is type 2 (plain fade) with a zero rectangle");
    }
    END_SET("close animation message (S-PLAT-310)")

    START_SET("Dock pointer reading (S-PLAT-402)")
    {
      NSRect bar = NSMakeRect(0, 1000, 1920, 80);
      PASS(GWPointerIsNearBar(bar, NSMakePoint(500, 950), NSMakePoint(500, 950), 0.1, 100),
           "close to the bar: read every frame");
      PASS(!GWPointerIsNearBar(bar, NSMakePoint(500, 300), NSMakePoint(500, 300), 0.1, 100),
           "far and at rest: rarely");
      PASS(GWPointerIsNearBar(bar, NSMakePoint(500, 500), NSMakePoint(500, 300), 0.1, 100),
           "far but approaching at 2000 pixels a second: every frame");
      PASS(!GWPointerIsNearBar(bar, NSMakePoint(500, 350), NSMakePoint(500, 300), 0.1, 100),
           "far and approaching at 500 pixels a second: rarely");
      PASS(!GWPointerIsNearBar(bar, NSMakePoint(500, 100), NSMakePoint(500, 500), 0.1, 100),
           "moving away fast: rarely");
    }
    END_SET("Dock pointer reading (S-PLAT-402)")

    START_SET("stored window geometry (S-VIEW-329)")
    {
      /* Finder 10.6.8, evidence E7: content bounds {l, t, r, b} on a 768 high
       * screen are WindowBounds {{l, 768 - b}, {r - l, (b - t) + 22}}. */
      NSRect content = GWContentRectFromStoredBounds(NSMakeRect(200, 168, 500, 422), 1);
      PASS(NSEqualRects(content, NSMakeRect(200, 168, 500, 400)),
           "WindowBounds {{200, 168}, {500, 422}} is a 500 x 400 content rect");
      PASS(NSEqualRects(GWStoredBoundsFromContentRect(NSMakeRect(200, 168, 500, 400), 1),
                        NSMakeRect(200, 168, 500, 422)),
           "a content rect stores 22 points taller, same origin");
      /* AppleScript content bounds (left, top, right, bottom), screen 768. */
      static const int e7[4][4] = {
        { 200, 200, 700, 600 }, { 100, 390, 600, 668 }, { 50, 140, 450, 368 }, { 300, 90, 900, 468 }
      };
      static const int e7stored[4][4] = { { 200, 168, 500, 422 },
                                          { 100, 100, 500, 300 },
                                          { 50, 400, 400, 250 },
                                          { 300, 300, 600, 400 } };
      for (int i = 0; i < 4; i++) {
        NSRect fromBounds = GWContentRectFromStoredBounds(
            NSMakeRect(e7stored[i][0], e7stored[i][1], e7stored[i][2], e7stored[i][3]), 1);
        NSRect fromScript =
            NSMakeRect(e7[i][0], 768 - e7[i][3], e7[i][2] - e7[i][0], e7[i][3] - e7[i][1]);
        PASS(NSEqualRects(fromBounds, fromScript), "E7 row %d: stored record <-> content bounds",
             i);
      }
      /* E30 c1: fwi0 top 575, left 10, bottom 728, right 1014 with bwsp
       * {{10, 40}, {1004, 175}} on a 768 high screen are one content rect. */
      NSRect legacy = NSMakeRect(10, 575, 1004, 153);
      NSRect fromLegacy = GWContentRectFromLegacyRect(legacy, 768, 1);
      NSRect fromBounds = GWContentRectFromStoredBounds(NSMakeRect(10, 40, 1004, 175), 1);
      PASS(NSEqualRects(fromLegacy, NSMakeRect(10, 40, 1004, 153)), "fwi0 counts from the top");
      PASS(NSEqualRects(fromLegacy, fromBounds),
           "E30 c1: fwi0 and bwsp name the same content rect");
      PASS(NSEqualRects(GWLegacyRectFromContentRect(fromBounds, 768, 1), legacy),
           "a content rect writes back the fwi0 rect");
      /* Frames are device pixels, the store points. */
      NSRect px = NSMakeRect(300, 150, 750, 600);
      NSRect stored = GWStoredBoundsFromContentRect(px, 1.5);
      PASS(NSEqualRects(stored, NSMakeRect(200, 100, 500, 422)), "pixels become points at 1.5");
      PASS(NSEqualRects(GWContentRectFromStoredBounds(stored, 1.5), px), "and back without drift");
      NSRect twice = GWContentRectFromStoredBounds(GWStoredBoundsFromContentRect(px, 1.5), 1.5);
      PASS(NSEqualRects(GWStoredBoundsFromContentRect(twice, 1.5), stored),
           "a second trip is stable");
      NSRect odd = NSMakeRect(101, 53, 777, 433);
      NSRect once = GWContentRectFromStoredBounds(GWStoredBoundsFromContentRect(odd, 1.5), 1.5);
      NSRect again = GWContentRectFromStoredBounds(GWStoredBoundsFromContentRect(once, 1.5), 1.5);
      PASS(NSEqualRects(once, again),
           "a size that is no whole number of points settles after one trip");
      PASS(NSEqualRects(GWLegacyRectFromContentRect(px, 1152, 1.5), NSMakeRect(200, 268, 500, 400)),
           "fwi0 in points at 1.5 on a 1152 pixel high screen");
      PASS(NSEqualRects(GWContentRectFromLegacyRect(NSMakeRect(200, 268, 500, 400), 1152, 1.5), px),
           "and back");
      PASS(NSEqualRects(GWContentRectFromStoredBounds(NSMakeRect(1, 2, 3, 4), 0),
                        NSMakeRect(1, 2, 3, -18)),
           "an unusable scale counts as 1");
    }
    END_SET("stored window geometry (S-VIEW-329)")
  }
  return 0;
}
