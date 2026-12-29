/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Thumbnails in icons (Search.md 2.5): the picture of a file's content in
 * place of its type icon.  A request never blocks the drawing: the cell
 * draws the type icon until the picture is ready, workers on plain threads
 * (a few per folder) make or load it, newest request first, and a burst of
 * finished pictures redraws the windows once (S-LOOK-406).  The images go
 * through the shared thumbnail store, which this application alone writes
 * (S-LOOK-407). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* The thumbnail of item drawn into a square of size, or nil: no picture
 * for this item, thumbnails are off, or the picture is still being made.
 * Asking is the request: a view asks for the items it draws, so pictures
 * are made only for what is shown, and asking again for one that waits
 * puts it ahead of the others. */
NSImage *GWThumbnailForItem(GWItem *item, CGFloat size);

/* Posted on the local center, on the main thread, when pictures asked for
 * have come (or proved to have none), at most once per burst; the info
 * holds the paths under GWThumbnailPathsKey.  A view that keeps what it
 * drew for an item drops that and draws the item again. */
extern NSString *const GWThumbnailsDidArriveNotification;
extern NSString *const GWThumbnailPathsKey;

@interface GWThumbnails : NSObject
/* Whether picture files get thumbnails (`use_thumbnails`, S-LOOK-400). */
+ (BOOL)enabled;
/* Gives up the pictures still waiting for these items (GWItem): a view
 * calls it for items that left its viewport and margin, or when it closes.
 * A picture already being made still arrives; a given-up one is asked for
 * again by drawing its item. */
+ (void)cancelRequestsForItems:(NSArray *)items;
/* By default every visible window is drawn again when pictures come.  A
 * view that observes GWThumbnailsDidArriveNotification and draws just the
 * items named there says so once; its window is then left to it (and to
 * the other views in it that show thumbnails, which must do the same).
 * The view is held weakly. */
+ (void)viewDrawsArrivedPicturesItself:(NSView *)view;
/* The decoded and reduced picture of path fitting a square of pixels, or
 * nil; for a generator (S-LOOK-303).  Never scales up (S-LOOK-404). */
+ (NSBitmapImageRep *)reducedImageOfPath:(NSString *)path pixels:(NSUInteger)pixels;
@end

/* The PNG of a reduced picture as the store keeps it: quick to make
 * (S-LOOK-406). */
NSData *GWThumbnailPNG(NSBitmapImageRep *reduced);
/* The rows of source pictures reduced so far, for tests of how much of a
 * picture is decoded. */
extern NSUInteger GWThumbnailsDecodedRows;
