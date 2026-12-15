/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* FSNSelectionIdentity.h - Finds the items of a selection again after a
 * folder was read anew. */

#ifndef _FSNSELECTIONIDENTITY_H_
#define _FSNSELECTIONIDENTITY_H_

#import <Foundation/Foundation.h>

/* One place for all views (icons, list, browser columns): an item stays
 * selected through a reload when its path is still there, and when it was
 * renamed in place - same device and inode under another name in the
 * folder - the new name is selected.  An item an editor replaced by a new
 * file keeps its path and is found by it. */
@interface FSNSelectionIdentity : NSObject

/* "device:inode" of the item at the path, links not followed; nil when it
 * cannot be examined. */
+ (NSString *)identityOfPath:(NSString *)path;

/* The paths of the nodes, in order. */
+ (NSArray *)pathsOfNodes:(NSArray *)nodes;

/* Path -> identity for the given nodes' paths, each examined now.  The views
 * keep this from the last selection change and again after every reload:
 * after a rename the old path no longer exists to be examined, and an entry
 * kept from before an item was replaced by a new file would name an inode
 * that is gone and may be handed to another file. */
+ (NSDictionary *)identitiesForNodes:(NSArray *)nodes;

/* The members of currentPaths to select after a reload: for each selected
 * path in order that path if it is in currentPaths, else the path in
 * currentPaths that now has the identity the selected path had.  Paths that
 * are neither are left out. */
+ (NSArray *)pathsToSelectAmong:(NSArray *)currentPaths
               forSelectedPaths:(NSArray *)selectedPaths
                     identities:(NSDictionary *)identities;

@end

#endif /* _FSNSELECTIONIDENTITY_H_ */
