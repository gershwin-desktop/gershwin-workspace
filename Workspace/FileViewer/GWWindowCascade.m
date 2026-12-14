/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWWindowCascade.h"

const CGFloat GWCascadeShift = 100.0;

/* Kept free between a window and the edge of the screen. */
static const CGFloat GWCascadeMargin = 50.0;

/* Within area, as far as the window fits in it at all. */
static NSRect GWCascadeKeptInArea(NSRect r, NSRect area)
{
  if (NSMaxX(r) > NSMaxX(area) - GWCascadeMargin) {
    r.origin.x = MAX(NSMinX(area), NSMaxX(area) - GWCascadeMargin - NSWidth(r));
  }
  if (NSMinY(r) < NSMinY(area) + GWCascadeMargin) {
    r.origin.y = MIN(NSMaxY(area) - NSHeight(r), NSMinY(area) + GWCascadeMargin);
    r.origin.y = MAX(r.origin.y, NSMinY(area));
  }
  return r;
}

static BOOL GWCascadeCornerTaken(NSRect r, NSArray *openRects)
{
  NSUInteger i;

  for (i = 0; i < [openRects count]; i++) {
    NSRect other = [[openRects objectAtIndex:i] rectValue];

    if (fabs(NSMinX(other) - NSMinX(r)) < 1.0 && fabs(NSMaxY(other) - NSMaxY(r)) < 1.0) {
      return YES;
    }
  }
  return NO;
}

NSRect GWCascadedWindowRect(NSRect proposed, NSArray *openRects, NSUInteger keyIndex, NSRect area)
{
  NSRect r = proposed;
  NSRect from = (keyIndex != NSNotFound && keyIndex < [openRects count])
                    ? [[openRects objectAtIndex:keyIndex] rectValue]
                    : NSMakeRect(NSMinX(area), NSMinY(area), 0, NSHeight(area));
  NSUInteger tries;

  r.origin.x = NSMinX(from) + GWCascadeShift;
  r.origin.y = NSMaxY(from) - GWCascadeShift - NSHeight(r);
  r = GWCascadeKeptInArea(r, area);

  /* Each step can only land on another window's corner once, so as many
   * steps as there are windows always get past them - unless the screen
   * edge holds the window in place, where it then stays. */
  for (tries = 0; tries < [openRects count] && GWCascadeCornerTaken(r, openRects); tries++) {
    r.origin.x += GWCascadeShift;
    r.origin.y -= GWCascadeShift;
    r = GWCascadeKeptInArea(r, area);
  }
  return r;
}
