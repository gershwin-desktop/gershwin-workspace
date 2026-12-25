/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockBounce.h"
#import <GWPlatform/GWGeometry.h>
#include <math.h>

/* The figures of the earlier Workspace, measured frame by frame on the
 * screen: a hop every 0.9 s, 0.4 s in the air, 17 points high (26 pixels at
 * scale 1.5). */
const NSTimeInterval GWDockBouncePeriod = 0.9;
const NSTimeInterval GWDockBounceHopTime = 0.4;
const CGFloat GWDockBounceHeight = 17;
CGFloat GWDockBounceLift(NSTimeInterval elapsed)
{
  if (elapsed < 0) {
    return 0;
  }
  NSTimeInterval phase = fmod(elapsed, GWDockBouncePeriod);
  if (phase >= GWDockBounceHopTime) {
    return 0;
  }
  /* A thrown body's arc: fast off the tile, slow at the top, fast back;
   * the measured hop follows it within a pixel. */
  double part = phase / GWDockBounceHopTime;
  return 4 * part * (1 - part) * GWDockBounceHeight;
}

NSRect GWDockBouncedRect(NSRect icon, CGFloat lift, NSInteger edge)
{
  switch (edge) {
    case GWScreenEdgeLeft:
      return NSOffsetRect(icon, lift, 0);
    case GWScreenEdgeRight:
      return NSOffsetRect(icon, -lift, 0);
    default:
      return NSOffsetRect(icon, 0, lift);
  }
}
