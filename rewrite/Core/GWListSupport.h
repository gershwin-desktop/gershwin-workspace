/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The values and rules of the list view that need no window (Views.md 2.4
 * to 2.6): folder sizes walked in the background, the last opened date,
 * the size order with calculated folder sizes and the bounded recursive
 * expansion of the disclosure triangles. */

#import "GWSort.h"
#import <Foundation/Foundation.h>

/* The rows an option-click may add at most (S-CORE-049). */
extern const NSUInteger GWExpansionRowLimit;

/* The total size of everything below path, in bytes as the size column
 * shows a file (S-VIEW-122): symbolic links count as themselves and are
 * not followed, file systems mounted below path are not entered.  Plain C
 * over the file tree, no object per entry (S-VIEW-123).  The walk stops
 * early, answering what it has, once *cancelled is non-zero. */
unsigned long long GWFolderSpace(const char *path, volatile const int *cancelled);

/* The date the item was last used: its access time, the best equivalent
 * the file systems here keep (S-VIEW-120).  nil when it cannot be read. */
NSDate *GWLastOpenedDate(NSString *path);

/* items in the list's order of key, where folders with a calculated size
 * (folderSizes: path -> NSNumber) sort by that size among the folders
 * (S-VIEW-123); every other key orders as GWSortedItems does. */
NSArray *GWSortedItemsWithFolderSizes(NSArray *items, GWSortKey key, BOOL ascending,
                                      NSDictionary *folderSizes);

/* The folders an option-click on folder expands (S-VIEW-124, S-CORE-049):
 * folder itself, as a plain click would, then the folders below it in the
 * order the list shows them, each only while the rows added so far plus
 * its own children stay within limit; the first folder that does not fit
 * ends the expansion.  children answers the paths shown in a folder, in
 * display order; isFolder tells which of them can be expanded.  *rows
 * receives the number of rows added. */
NSArray *GWRecursiveExpansion(NSString *folder, NSArray * (^children)(NSString *folder),
                              BOOL (^isFolder)(NSString *path), NSUInteger limit, NSUInteger *rows);

/* Walks folder sizes on a background thread (S-VIEW-123).  Each request
 * starts a new generation and cancels the one before it; results of an
 * older generation, or arriving after -cancel, are never delivered.  The
 * handlers run on the main thread. */
@interface GWFolderSizeCalculator : NSObject

- (instancetype)initWithSizeHandler:(void (^)(NSString *path, unsigned long long size))sizeHandler
                         completion:(void (^)(void))completion;

/* Starts walking paths in order, one result each. */
- (void)calculatePaths:(NSArray *)paths;
- (void)cancel;

@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) NSUInteger generation;

@end
