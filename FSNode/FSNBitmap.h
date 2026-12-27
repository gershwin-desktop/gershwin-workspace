/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef FSN_BITMAP_H
#define FSN_BITMAP_H

#import <AppKit/AppKit.h>

/* An autoreleased w by h bitmap of 8 bit RGBA with tightly packed rows,
 * premultiplied unless asked otherwise, for code to fill pixel by pixel.
 * Inline, as the sources that use it are also built on their own. */
static inline NSBitmapImageRep *FSNRGBABitmap(NSInteger w, NSInteger h, BOOL premultiplied)
{
  NSBitmapFormat format = premultiplied ? 0 : NSAlphaNonpremultipliedBitmapFormat;

  return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                  pixelsWide: w
                                                  pixelsHigh: h
                                               bitsPerSample: 8
                                             samplesPerPixel: 4
                                                    hasAlpha: YES
                                                    isPlanar: NO
                                              colorSpaceName: NSDeviceRGBColorSpace
                                                bitmapFormat: format
                                                 bytesPerRow: w * 4
                                                bitsPerPixel: 32] autorelease];
}

/* GNUstep keeps every image drawn with a cache, and every image focused
 * for drawing into, in an unmapped X window of its own for as long as the
 * image lives.  Icons and pictures that views and caches keep are made
 * windowless instead: an autoreleased image of size points holding only
 * bitmap, drawn straight from it, never cached. */
static inline NSImage *FSNWindowlessImage(NSBitmapImageRep *bitmap, NSSize size)
{
  NSImage *image = [[NSImage alloc] initWithSize:size];

  [image setCacheMode:NSImageCacheNever];
  if (bitmap != nil) {
    [image addRepresentation:bitmap];
  }
  return [image autorelease];
}

/* Draws an image of size points without leaving a window behind: the
 * canvas FSNBeginWindowlessImage() returns is focused for drawing into,
 * and FSNEndWindowlessImage() reads back what was drawn, frees the canvas
 * with its window and returns the pixels as FSNWindowlessImage(). */
static inline NSImage *FSNBeginWindowlessImage(NSSize size)
{
  NSImage *canvas = [[NSImage alloc] initWithSize:size];

  [canvas lockFocus];
  return canvas;
}

static inline NSImage *FSNEndWindowlessImage(NSImage *canvas)
{
  NSSize size = [canvas size];
  NSBitmapImageRep *bitmap =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)];
  NSImage *image = FSNWindowlessImage(bitmap, size);

  [canvas unlockFocus];
  [canvas release];
  [bitmap release];
  return image;
}

#endif /* FSN_BITMAP_H */
