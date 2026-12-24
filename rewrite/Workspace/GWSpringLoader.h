/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Spring-loaded folders and windows (S-CORE-093 to S-CORE-097).  The item
 * collections report every drag update and every drop; the loader owns the
 * rest time, the flash, the windows opened for the drag and their closing,
 * so no view keeps a timer of its own. */

#import <AppKit/AppKit.h>

@class GWItem, GWItemCollectionController;

@interface GWSpringLoader : NSObject

+ (GWSpringLoader *)sharedLoader;

/* A drag update over a collection; item is what the pointer is over (nil
 * for empty space), paths what is dragged. */
- (void)dragOverCollection:(GWItemCollectionController *)collection
                      item:(GWItem *)item
                     paths:(NSArray *)paths;
/* A drop is about to run in the collection's window: it stays open, every
 * other window opened for the drag closes. */
- (void)dropInCollection:(GWItemCollectionController *)collection;
/* A drag of our own items starts and has ended: while it is under way,
 * silence does not end it (S-CORE-097); without a drop there, a window a
 * folder sprang open in goes back to the folder it showed and the opened
 * windows close (S-CORE-096). */
- (void)dragBegan;
- (void)dragEnded;
/* A drag update over a folder that is no item of the collection's view (a
 * sidebar place), flashed at rect of view; nil item for none. */
- (void)dragOverCollection:(GWItemCollectionController *)collection
                     place:(GWItem *)item
                     paths:(NSArray *)paths
                      view:(NSView *)view
                      rect:(NSRect)rect;

@end
