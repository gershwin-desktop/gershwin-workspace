/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef FSN_BITMAP_IMAGE_H
#define FSN_BITMAP_IMAGE_H

#import <AppKit/AppKit.h>

/* GNUstep keeps every image drawn with a cache, and every image focused
 * for drawing into, in an unmapped X window of its own for as long as the
 * image lives.  The icons and pictures that views and caches keep, one for
 * each file of a folder of pictures, are made of this class instead: it
 * holds only bitmaps and draws them on screen straight, without a cache.
 * Anywhere else (printing) it draws through a cache made for that drawing
 * alone, as before: the PostScript the cairo backend makes of a partly
 * transparent bitmap drawn straight took minutes for a window of icons. */
@interface FSNBitmapImage : NSImage
@end

/* An autoreleased FSNBitmapImage of size points holding bitmap. */
NSImage *FSNWindowlessImage(NSBitmapImageRep *bitmap, NSSize size);

/* An autoreleased FSNBitmapImage with the size and representations of
 * image, such as one read from a file. */
NSImage *FSNWindowlessCopy(NSImage *image);

/* Draws an image of size points without leaving a window behind: the
 * canvas FSNBeginWindowlessImage() returns is focused for drawing into,
 * and FSNEndWindowlessImage() reads back what was drawn, frees the canvas
 * with its window and returns the pixels as FSNWindowlessImage(). */
NSImage *FSNBeginWindowlessImage(NSSize size);
NSImage *FSNEndWindowlessImage(NSImage *canvas);

#endif /* FSN_BITMAP_IMAGE_H */
