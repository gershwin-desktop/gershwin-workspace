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

@end
