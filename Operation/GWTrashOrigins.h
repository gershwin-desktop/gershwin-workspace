/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_TRASH_ORIGINS_H
#define GW_TRASH_ORIGINS_H

#import <Foundation/Foundation.h>

/* Where the items in a Trash came from, so they can be put back there in a
 * later session too. Kept in the Trash folder's .DS_Store as the reference
 * keeps it: "ptbN" the item's old name, "ptbL" its old folder from the
 * root, with a slash at the end. */
@interface GWTrashOrigins : NSObject

/* Records each trashed path's original path (the dictionary's keys are the
 * paths in the Trash), and forgets the origins of what has left the Trash
 * since. */
+ (void)recordOrigins:(NSDictionary *)originsByTrashedPath;

/* Where the item at "path" in a Trash came from; nil when unknown. */
+ (NSString *)originOfTrashedItemAtPath:(NSString *)path;

/* The file operations that put the items at "paths" back where they came
 * from: one move out of the Trash for those of one folder that kept their
 * names, a rename for each the Trash renamed. nil when any of them has no
 * origin, its folder is gone or its name there is taken. */
+ (NSArray *)putBackOperationsForPaths:(NSArray *)paths;

@end

#endif /* GW_TRASH_ORIGINS_H */
