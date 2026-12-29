/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Looking things up in items that are already in order (S-CORE-151): the
 * place of an item, the place a new one goes, and the item a typed name
 * selects.  Each halves the items until it has the place; none sorts,
 * copies or walks them. */

#import "GWSort.h"

@class GWFolderChange;

/* The place of item in sorted, which is in the order GWSortedItems gives
 * for key and ascending; NSNotFound when it is not there.  An item object
 * the model has since replaced is found by its identity where its keys
 * still lead to its place. */
NSUInteger GWIndexOfItemInSortedItems(NSArray *sorted, GWItem *item, GWSortKey key, BOOL ascending);

/* Where item goes in sorted to keep that order: after the items that sort
 * the same. */
NSUInteger GWInsertionIndexInSortedItems(NSArray *sorted, GWItem *item, GWSortKey key,
                                         BOOL ascending);

/* sorted, which holds the items a folder had before change in the order
 * of key and ascending, as it is after change: what went is taken out and
 * what came is put at its place, each found by halving.  nil when that
 * cannot say it (a changed or renamed item may have moved; sorted is not
 * what the folder had): the caller then sorts the folder's items. */
NSArray *GWSortedItemsAfterChange(NSArray *sorted, GWFolderChange *change, GWSortKey key,
                                  BOOL ascending);

/* Type-ahead (S-CORE-072): the place in items, which are in ascending name
 * order, of the first whose shown name starts with typed whatever the
 * case; without one, of the first that sorts after typed, else of the
 * last.  NSNotFound for no items. */
NSUInteger GWIndexOfTypedNameInItems(NSArray *items, NSString *typed);

/* How many items the searches above looked at so far; tests pin with it
 * that a search does not walk the folder. */
extern NSUInteger GWSortedSearchSteps;
