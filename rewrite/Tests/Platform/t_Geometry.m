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
      PASS(NSEqualRects(GWRootRectFromScreenRect(NSMakeRect(10.4, 20.6, 30.2, 40), 768, 1),
                        NSMakeRect(10, 707, 31, 41)),
           "rectangles for the window manager are rounded outwards to whole pixels");
      PASS(NSEqualRects(GWRootRectFromScreenRect(NSMakeRect(0, 0, 100, 50), 1536, 2),
                        NSMakeRect(0, 1436, 200, 100)),
           "points become device pixels at scale 2, against the pixel height");
      PASS(NSEqualRects(GWScreenRectFromRootRect(NSMakeRect(0, 1436, 200, 100), 1536, 2),
                        NSMakeRect(0, 0, 100, 50)),
           "and back");
      PASS(NSEqualRects(GWRoundRectOutward(NSMakeRect(-0.5, 0.5, 1, 1)), NSMakeRect(-1, 0, 2, 2)),
           "rounding outwards covers the fraction on both sides");
    }
    END_SET("coordinates (S-PLAT-202, S-PLAT-206)")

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
  }
  return 0;
}
