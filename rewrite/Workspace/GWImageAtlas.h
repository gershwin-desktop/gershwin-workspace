/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Small pictures that are drawn again and again (the squares of
 * thumbnails) kept side by side on shared offscreen pages.
 *
 * GNUstep draws a picture quickly only from an offscreen window: an image
 * that holds its pixels in memory is copied into a new offscreen window,
 * and that window thrown away, every time it is drawn, and an image that
 * keeps a window of its own keeps one X window per picture (S-PLAT-653).
 * A page is one such window for many pictures (256 of 64 points), so
 * drawing one costs a copy inside the window server and a thousand
 * pictures hold four windows.  Main thread only. */

#import <AppKit/AppKit.h>

@interface GWImageAtlas : NSObject
/* An image of size holding what draw puts into it (in the coordinates of a
 * view that is not flipped, origin at the picture's lower left, over a
 * transparent ground).  Its place on a page is free again when the image
 * is released. */
+ (NSImage *)imageOfSize:(NSSize)size byDrawing:(void (^)(void))draw;
/* The pages (X windows) held now, and the pictures on them. */
+ (NSUInteger)pageCount;
+ (NSUInteger)pictureCount;
@end
