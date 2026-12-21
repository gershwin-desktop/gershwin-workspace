/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A picture shown at the sharpest size it has: of the pictures an icon
 * carries, the one that fits the shown size best is drawn pixel for pixel,
 * not a smaller one stretched (S-INSP-107). */

#import <AppKit/AppKit.h>

/* A picture of only the one representation of icon that suits a square of
 * limit points on a display of scale pixels per point: the smallest with
 * at least that many pixels, else the largest.  Its size in points is its
 * pixel count over scale, reduced to fit limit; so a small icon stays small
 * and a large one is shrunk from its own pixels.  An icon with no pixel
 * representation (a drawn or vector one) is answered as a copy of size
 * limit. */
NSImage *GWImageAtNativeSize(NSImage *icon, CGFloat limit, CGFloat scale);

/* Shows its image at its size, centred, on whole points so the pixels are
 * not spread over their neighbours. */
@interface GWNativeImageView : NSView
@property (nonatomic, strong) NSImage *image;
@end
