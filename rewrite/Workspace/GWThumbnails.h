/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Thumbnails in icons (Search.md 2.5): the picture of a file's content in
 * place of its type icon.  A request never blocks the drawing: the cell
 * draws the type icon until the picture is ready, workers on plain threads
 * (one per folder) make or load it, and a burst of finished pictures
 * redraws the windows once (S-LOOK-406).  The images go through the shared
 * thumbnail store, which this application alone writes (S-LOOK-407). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* The thumbnail of item drawn into a square of size, or nil: no picture
 * for this item, thumbnails are off, or the picture is still being made. */
NSImage *GWThumbnailForItem(GWItem *item, CGFloat size);

@interface GWThumbnails : NSObject
/* Whether picture files get thumbnails (`use_thumbnails`, S-LOOK-400). */
+ (BOOL)enabled;
/* The decoded and reduced picture of path fitting a square of pixels, or
 * nil; for a generator (S-LOOK-303).  Never scales up (S-LOOK-404). */
+ (NSBitmapImageRep *)reducedImageOfPath:(NSString *)path pixels:(NSUInteger)pixels;
@end
