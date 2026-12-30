/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppIcon.h"
#import "GWRenderingCache.h"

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

static NSString *KeptKey(NSInteger pixels)
{
  return [NSString stringWithFormat:@"appicon|%ld", (long)pixels];
}

static NSArray *Sources(void)
{
  NSString *path = [[NSBundle mainBundle] pathForResource:@"Workspace" ofType:@"png"];
  return path != nil ? @[ path ] : nil;
}

NSImage *GWKeptWorkspaceIcon(NSInteger pixels)
{
  NSArray *sources = Sources();
  NSBitmapImageRep *rep = sources != nil ? GWKeptRendering(KeptKey(pixels), sources) : nil;
  if (rep == nil) {
    return nil;
  }
  NSImage *icon = [[NSImage alloc] initWithSize:NSMakeSize(pixels, pixels)];
  [icon addRepresentation:rep];
  return icon;
}

NSImage *GWWorkspaceIcon(NSInteger pixels)
{
  NSImage *icon = GWKeptWorkspaceIcon(pixels);
  if (icon != nil) {
    return icon;
  }
  icon = GWWorkspaceIconFromImage([NSImage imageNamed:@"Workspace"], pixels);
  NSArray *sources = Sources();
  NSImageRep *rep = [[icon representations] firstObject];
  if (sources != nil && [rep isKindOfClass:[NSBitmapImageRep class]]) {
    GWKeepRendering((NSBitmapImageRep *)rep, KeptKey(pixels), sources);
  }
  return icon;
}
