/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* GWDesktopBackImageBitmap.h - the desktop picture's bitmap in the form the
 * graphics backend draws as is, shared by GWDesktopView.m and its test. */

#import <AppKit/AppKit.h>
#include <string.h>

/* The PNG reader marks every bitmap as having non-premultiplied alpha, even
 * one with no alpha at all.  The backend draws only bitmaps without format
 * flags as they are; any other one it converts pixel by pixel each time it
 * is drawn, which for a desktop picture is most of the time Workspace needs
 * to show the desktop.  Without alpha the flag means nothing, so the same
 * pixels are returned without it; any other bitmap is returned as it is. */
static inline NSBitmapImageRep *GWDesktopPlainBitmap(NSBitmapImageRep *rep)
{
  NSBitmapImageRep *plain;

  if ([rep hasAlpha] || [rep isPlanar] ||
      [rep bitmapFormat] != NSAlphaNonpremultipliedBitmapFormat) {
    return rep;
  }
  plain = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                  pixelsWide:[rep pixelsWide]
                                                  pixelsHigh:[rep pixelsHigh]
                                               bitsPerSample:[rep bitsPerSample]
                                             samplesPerPixel:[rep samplesPerPixel]
                                                    hasAlpha:NO
                                                    isPlanar:NO
                                              colorSpaceName:[rep colorSpaceName]
                                                bitmapFormat:0
                                                 bytesPerRow:[rep bytesPerRow]
                                                bitsPerPixel:[rep bitsPerPixel]];
  memcpy([plain bitmapData], [rep bitmapData], [rep bytesPerRow] * [rep pixelsHigh]);
  [plain setSize:[rep size]];
  return AUTORELEASE(plain);
}
