/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one pass over a directory that builds a snapshot (S-CORE-003).
 * Internal to the framework. */

#import <Foundation/Foundation.h>

@interface GWFolderListing : NSObject

/* Every entry of path as an item, without the names that are never listed
 * ("." and "..", names not decodable, S-CORE-005, and S-CORE-006).  Returns
 * nil when the folder cannot be read. */
+ (NSArray *)itemsInFolder:(NSString *)path;

/* The names in the folder's `.hidden` file (S-CORE-009). */
+ (NSSet *)hiddenNamesInFolder:(NSString *)path;

@end
