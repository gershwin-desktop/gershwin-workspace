/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* FSNIconRepForSide.h - the page of an icon to draw it from at a size,
 * shared by FSNodeRepIcons.m and its test. */

#import <AppKit/AppKit.h>

/* Icon files hold one picture in several pixel sizes, all shown at the same
 * point size.  The image itself picks the page matching the screen's
 * resolution, which is always the smallest one, so a large icon would be
 * scaled up from it and look soft.  The page with the fewest pixels that
 * still covers side pixels is picked instead, or the largest one if none
 * does.  A page without pixels of its own is drawn sharp at any size. */
static inline NSImageRep *FSNIconRepForSide(NSArray *reps, CGFloat side)
{
  NSImageRep *best = nil;
  NSInteger bestSide = 0;

  for (NSImageRep *rep in reps) {
    NSInteger repSide = MAX([rep pixelsWide], [rep pixelsHigh]);

    if (repSide <= 0) {
      return rep;
    }
    if (best == nil || (bestSide < side && repSide > bestSide) ||
        (repSide >= side && repSide < bestSide)) {
      best = rep;
      bestSide = repSide;
    }
  }
  return best;
}
