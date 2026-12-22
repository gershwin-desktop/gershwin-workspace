/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLinkArrow.h"

/* A small white tile with a grey frame and a curved arrow. */
void GWDrawLinkArrow(NSRect icon)
{
  CGFloat s = MAX(8, floor(NSWidth(icon) * 0.3));
  NSRect tile = NSMakeRect(NSMinX(icon) + 1, NSMinY(icon) + 1, s, s);
  CGFloat line = MAX(1, s / 12);
  NSBezierPath *frame = [NSBezierPath bezierPathWithRect:NSInsetRect(tile, line / 2, line / 2)];
  [[NSColor whiteColor] set];
  [frame fill];
  [[NSColor colorWithCalibratedWhite:0.4 alpha:1.0] set];
  [frame setLineWidth:line];
  [frame stroke];
  [[NSColor blackColor] set];
  CGFloat x = NSMinX(tile);
  CGFloat y = NSMinY(tile);
  NSBezierPath *shaft = [NSBezierPath bezierPath];
  [shaft moveToPoint:NSMakePoint(x + s * 0.28, y + s * 0.18)];
  [shaft curveToPoint:NSMakePoint(x + s * 0.6, y + s * 0.6)
        controlPoint1:NSMakePoint(x + s * 0.28, y + s * 0.48)
        controlPoint2:NSMakePoint(x + s * 0.4, y + s * 0.6)];
  [shaft setLineWidth:MAX(1, s * 0.13)];
  [shaft stroke];
  NSBezierPath *head = [NSBezierPath bezierPath];
  [head moveToPoint:NSMakePoint(x + s * 0.56, y + s * 0.82)];
  [head lineToPoint:NSMakePoint(x + s * 0.84, y + s * 0.6)];
  [head lineToPoint:NSMakePoint(x + s * 0.56, y + s * 0.38)];
  [head closePath];
  [head fill];
}
