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

#endif /* FSN_BITMAP_H */
