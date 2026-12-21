/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppIcon.h"

NSImage *GWWorkspaceIconFromImage(NSImage *picture, NSInteger pixels)
{
  CGFloat side = pixels;
  /* Drawn into an image's own context and kept as a bitmap, which the
   * Dock and the menu scale smoothly. */
  NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, side, side), NSCompositeCopy);
  [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
  [picture drawInRect:NSMakeRect(0, 0, side, side)
             fromRect:NSZeroRect
            operation:NSCompositeSourceOver
             fraction:1.0];
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, side, side)];
  [canvas unlockFocus];

  NSImage *icon = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [icon addRepresentation:rep];
  return icon;
}

NSImage *GWWorkspaceIcon(NSInteger pixels)
{
  return GWWorkspaceIconFromImage([NSImage imageNamed:@"Workspace"], pixels);
}
