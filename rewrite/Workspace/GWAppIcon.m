/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppIcon.h"

NSImage *GWWorkspaceIcon(NSInteger pixels)
{
  CGFloat side = pixels;
  /* Drawn into an image's own context and kept as a bitmap, which the
   * Dock and the menu scale smoothly. */
  NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, side, side), NSCompositeCopy);

  /* A pixel of margin so the rim is not cut by the bitmap's edge. */
  NSRect body = NSInsetRect(NSMakeRect(0, 0, side, side), side * 0.01, side * 0.01);
  CGFloat radius = side * 0.18;
  NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:body xRadius:radius yRadius:radius];
  NSGradient *metal =
      [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.92 alpha:1]
                                    endingColor:[NSColor colorWithCalibratedWhite:0.55 alpha:1]];
  [metal drawInBezierPath:rim angle:-90];

  NSRect face = NSInsetRect(body, side * 0.05, side * 0.05);
  CGFloat faceRadius = radius - side * 0.05;
  NSBezierPath *facePath = [NSBezierPath bezierPathWithRoundedRect:face
                                                           xRadius:faceRadius
                                                           yRadius:faceRadius];
  NSGradient *slate = [[NSGradient alloc]
      initWithStartingColor:[NSColor colorWithCalibratedRed:0.30 green:0.34 blue:0.38 alpha:1]
                endingColor:[NSColor colorWithCalibratedRed:0.13 green:0.15 blue:0.17 alpha:1]];
  [slate drawInBezierPath:facePath angle:-90];

  NSString *sign = [NSString stringWithFormat:@"%C", (unichar)0x2318];
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont systemFontOfSize:side * 0.62],
    NSForegroundColorAttributeName : [NSColor colorWithCalibratedWhite:0.95 alpha:1]
  };
  NSSize size = [sign sizeWithAttributes:attributes];
  [sign drawAtPoint:NSMakePoint(NSMidX(face) - size.width / 2, NSMidY(face) - size.height / 2)
      withAttributes:attributes];
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, side, side)];
  [canvas unlockFocus];

  NSImage *icon = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [icon addRepresentation:rep];
  return icon;
}
