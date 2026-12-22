/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Between the item and the folder model only; not installed. */

#import "GWItem.h"

/* Name order pieces shared by the sort and the item's cached key. */
NSString *GWFoldedName(NSString *name);
NSComparisonResult GWCompareFoldedNames(NSString *a, NSString *b);

@interface GWItem (GWPrivate)

/* Name order of the displayed names; the folded form is cached with the
 * display name so a sort folds each name once (S-CORE-050). */
- (NSComparisonResult)compareDisplayName:(GWItem *)other;
- (NSString *)foldedDisplayName;

/* YES when this item's attributes were read earlier and a fresh item for
 * the same entry shows that content, size, or metadata moved on since.
 * Items nobody looked at cannot be stale, so they are not compared. */
- (BOOL)isStaleComparedTo:(GWItem *)fresh;

/* YES when the entry's content was last written after date.  A file
 * renamed keeps its modification time; one made under a reused inode
 * number has a newer one. */
- (BOOL)wasModifiedAfter:(NSDate *)date;

/* Carries the decoration only the model knows (badge, cut) over to the
 * item that replaces this one. */
- (void)copyModelDecorationTo:(GWItem *)other;

@end
