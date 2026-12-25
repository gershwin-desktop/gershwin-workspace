/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockRunningMark.h"
#import <GWPlatform/GWGeometry.h>

/* The earlier Workspace's mark, read off its screen: 4 by 2 pixels at
 * scale 1 and 5 by 3 at 1.5, 2 and 4 pixels from the screen edge.  The
 * sizes below give those figures at both scales and follow between and
 * beyond them. */
static NSInteger AlongPixels(CGFloat scale)
{
  return (NSInteger)floor(3 * scale) + 1;
}

static NSInteger AcrossPixels(CGFloat scale)
{
  return (NSInteger)round(2 * scale);
}

static NSInteger GapPixels(CGFloat scale)
{
  return (NSInteger)floor(2.5 * scale + 0.25);
}

NSRect GWDockRunningMarkRect(NSRect cell, NSInteger edge, CGFloat scale)
{
  CGFloat s = scale > 0 ? scale : 1;
  CGFloat along = AlongPixels(s), across = AcrossPixels(s), gap = GapPixels(s);
  NSRect box;
  switch (edge) {
    case GWScreenEdgeLeft:
      box = NSMakeRect(round(NSMinX(cell) * s) + gap, round(NSMidY(cell) * s - along / 2), across,
                       along);
      break;
    case GWScreenEdgeRight:
      box = NSMakeRect(round(NSMaxX(cell) * s) - gap - across, round(NSMidY(cell) * s - along / 2),
                       across, along);
      break;
    default:
      box = NSMakeRect(round(NSMidX(cell) * s - along / 2), round(NSMinY(cell) * s) + gap, along,
                       across);
      break;
  }
  return NSMakeRect(NSMinX(box) / s, NSMinY(box) / s, NSWidth(box) / s, NSHeight(box) / s);
}

/* Pixels i to i + wi along the mark and j to j + hj across it, counted
 * from its left and bottom as it lies under a tile.  An upright mark, beside
 * a tile on the left or right, is that turned so its top and left stay dark
 * and its bottom and right light: along runs down, across runs leftward. */
static void FillPixels(NSRect mark, CGFloat p, BOOL upright, NSInteger i, NSInteger j, NSInteger wi,
                       NSInteger hj, NSColor *color)
{
  if (wi <= 0 || hj <= 0) {
    return;
  }
  NSRect pixels = NSMakeRect(i, j, wi, hj);
  if (upright) {
    NSInteger along = (NSInteger)round(NSHeight(mark) / p);
    NSInteger across = (NSInteger)round(NSWidth(mark) / p);
    pixels = NSMakeRect(across - (j + hj), along - (i + wi), hj, wi);
  }
  [color set];
  NSRectFillUsingOperation(NSMakeRect(NSMinX(mark) + NSMinX(pixels) * p,
                                      NSMinY(mark) + NSMinY(pixels) * p, NSWidth(pixels) * p,
                                      NSHeight(pixels) * p),
                           NSCompositeSourceOver);
}

void GWDockDrawRunningMark(NSRect mark, CGFloat scale, NSColor *glow)
{
  if (glow != nil) {
    [glow set];
    [[NSBezierPath bezierPathWithOvalInRect:mark] fill];
    return;
  }
  CGFloat p = 1 / (scale > 0 ? scale : 1);
  BOOL upright = NSHeight(mark) > NSWidth(mark);
  NSInteger w = (NSInteger)round((upright ? NSHeight(mark) : NSWidth(mark)) / p);
  NSInteger h = (NSInteger)round((upright ? NSWidth(mark) : NSHeight(mark)) / p);
  /* Lit from the top left as every bevel of the desktop: the floor of the
   * box, its left side a shade over what lies under the Dock, the dark rim
   * at the top and left, the light rim at the bottom and right. */
  FillPixels(mark, p, upright, 1, 0, w - 1, h, [NSColor colorWithCalibratedWhite:0.53 alpha:1]);
  FillPixels(mark, p, upright, 0, 0, 1, h, [NSColor colorWithCalibratedWhite:0 alpha:0.45]);
  FillPixels(mark, p, upright, 1, h - 1, w - 2, 1, [NSColor blackColor]);
  FillPixels(mark, p, upright, 1, 1, 1, h - 1, [NSColor blackColor]);
  FillPixels(mark, p, upright, 1, 0, 1, 1, [NSColor colorWithCalibratedWhite:0.35 alpha:1]);
  FillPixels(mark, p, upright, 2, 0, w - 3, 1, [NSColor whiteColor]);
  FillPixels(mark, p, upright, w - 1, 0, 1, h, [NSColor colorWithCalibratedWhite:0.75 alpha:1]);
  /* A box three pixels deep or more has a corner catching the light at each
   * end of its right side; the earlier Workspace's does at scale 1.5. */
  if (h > 2) {
    FillPixels(mark, p, upright, w - 1, 0, 1, 1, [NSColor whiteColor]);
    FillPixels(mark, p, upright, w - 1, h - 1, 1, 1, [NSColor whiteColor]);
  }
}
