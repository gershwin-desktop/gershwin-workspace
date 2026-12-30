/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one way the application draws a picture into something it has not
 * made the orientation of, so no picture comes out upside down.  GNUstep
 * puts a picture's top where the destination's y is largest unless it is
 * told to respect a flipped destination, and a bitmap context has its
 * origin at the first row of memory, so both need the same care. */

#import <AppKit/AppKit.h>

/* Draws image (the part of it in from, all of it for NSZeroRect) into rect of the
 * focused view or image the right way up: the plain
 * -drawInRect:fromRect:operation:fraction: ignores a flipped view and draws the picture upside
 * down there. */
static inline void GWDrawImage(NSImage *image, NSRect rect, NSRect from,
                               NSCompositingOperation operation, CGFloat fraction)
{
  [image drawInRect:rect
            fromRect:from
           operation:operation
            fraction:fraction
      respectFlipped:YES
               hints:nil];
}

/* The usual case of GWDrawImage: all of the picture over what is there. */
static inline void GWDrawImageUpright(NSImage *image, NSRect rect, CGFloat fraction)
{
  GWDrawImage(image, rect, NSZeroRect, NSCompositeSourceOver, fraction);
}

/* How much of a cut item, and of one in a running operation, shows
 * (S-CORE-031, S-OPS-007a). */
static const CGFloat GWDimmedFraction = 0.4;

/* Text color at GWDimmedFraction.  A named system color, as textColor is,
 * keeps no alpha of its own, so it is made an RGB color first. */
static inline NSColor *GWDimmedTextColor(NSColor *color)
{
  return [[color colorUsingColorSpaceName:NSCalibratedRGBColorSpace]
      colorWithAlphaComponent:GWDimmedFraction];
}

/* A disclosure triangle centred in rect, pointing right when closed and down when open: the
 * one look of the list's and the column view's "there is more inside". */
static inline void GWDrawDisclosureTriangle(BOOL open, NSRect rect, NSColor *color)
{
  CGFloat cx = NSMidX(rect), cy = NSMidY(rect);
  NSBezierPath *triangle = [NSBezierPath bezierPath];
  if (open) {
    [triangle moveToPoint:NSMakePoint(cx - 4, cy - 2)];
    [triangle lineToPoint:NSMakePoint(cx + 4, cy - 2)];
    [triangle lineToPoint:NSMakePoint(cx, cy + 3)];
  }
  else {
    [triangle moveToPoint:NSMakePoint(cx - 2, cy - 4)];
    [triangle lineToPoint:NSMakePoint(cx + 3, cy)];
    [triangle lineToPoint:NSMakePoint(cx - 2, cy + 4)];
  }
  [triangle closePath];
  [color set];
  [triangle fill];
}

/* The rubber band of a selection: a thin grey outline over a faint grey
 * wash (S-CORE-061). */
static inline void GWDrawBand(NSRect band)
{
  if (NSIsEmptyRect(band)) {
    return;
  }
  [[NSColor colorWithCalibratedWhite:0 alpha:0.1] set];
  NSRectFillUsingOperation(band, NSCompositeSourceOver);
  [[NSColor colorWithCalibratedWhite:0.33 alpha:1] set];
  NSFrameRect(band);
}

/* The pixels of what draw puts into a transparent square or rectangle of size (in the
 * coordinates of a view that is not flipped), row 0 at the top.  A bitmap is drawn through an
 * image's focus: GNUstep's backend has no bitmap context, so a context made for a bitmap
 * receives nothing and the bitmap stays blank. */
static inline NSBitmapImageRep *GWBitmapByDrawing(NSSize size, void (^draw)(void))
{
  NSImage *canvas = [[NSImage alloc] initWithSize:size];
  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, size.width, size.height), NSCompositeCopy);
  draw();
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)];
  [canvas unlockFocus];
  return rep;
}

/* Draws each image once, into nothing that is shown.  The toolkit draws an image through a copy
 * it keeps in a window of the window server, made (with questions to the window manager) when
 * the image is first drawn: drawn once here, the image is ready when a window first shows it
 * (S-VIEW-437). */
static inline void GWDrawImagesOnce(NSArray *images)
{
  NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(64, 64)];
  [canvas lockFocus];
  for (NSImage *image in images) {
    NSSize size = [image size];
    [image drawInRect:NSMakeRect(0, 0, size.width, size.height)
             fromRect:NSZeroRect
            operation:NSCompositeSourceOver
             fraction:1.0];
  }
  [canvas unlockFocus];
#if !__has_feature(objc_arc)
  [canvas release];
#endif
}

/* An image of size holding the pixels draw puts into it.  GNUstep keeps every image it draws, and
 * every image drawn into, in an unmapped X window for as long as the image lives; this one keeps
 * its pixels and is drawn from them, so a cache that holds one for each item holds no X windows
 * (S-PLAT-653).  The pixels are those the window would have held, so it draws the same. */
static inline NSImage *GWImageByDrawing(NSSize size, void (^draw)(void))
{
  NSImage *image = [[NSImage alloc] initWithSize:size];
  [image addRepresentation:GWBitmapByDrawing(size, draw)];
  [image setCacheMode:NSImageCacheNever];
  return image;
}
