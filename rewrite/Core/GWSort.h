/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The orders a folder can have (Core.md 1.3). */

#import <Foundation/Foundation.h>

@class GWItem;

/* Stored values of `default_sortorder` and of a folder's own order
 * (S-CORE-013); the numbers are user data and must not change. */
typedef NS_ENUM(NSInteger, GWSortKey) {
  GWSortByName = 0,
  GWSortByKind = 1,
  GWSortByDateModified = 2,
  GWSortBySize = 3,
  GWSortByOwner = 4,
  GWSortByDateCreated = 5,
  GWSortByLabel = 6
};

/* Name order: case ignored, digit runs by value, accents with their base
 * letter, folders without precedence (S-CORE-014). */
NSComparisonResult GWCompareNames(NSString *a, NSString *b);

/* The order of key, ties broken by name (S-CORE-016 to S-CORE-020).
 * ascending is the key's natural direction (A to Z, newest first, folders
 * then largest first); NO reverses the primary key only. */
NSComparisonResult GWCompareItems(GWItem *a, GWItem *b, GWSortKey key, BOOL ascending);

/* items sorted by key; reads each needed attribute once per item
 * (S-CORE-004, S-CORE-050). */
NSArray *GWSortedItems(NSArray *items, GWSortKey key, BOOL ascending);
/* The same, with folders ordered among themselves by the size of what they
 * hold (path -> NSNumber), largest first, where the order is by size; a
 * folder without an entry counts as empty. */
NSArray *GWSortedItemsWithSizes(NSArray *items, GWSortKey key, BOOL ascending,
                                NSDictionary *folderSizes);

/* Whether the order of key needs what only the file system tells of each
 * entry (dates, size, owner).  The order by name needs none of it, and a
 * listing reads none of it (S-CORE-140). */
BOOL GWSortKeyNeedsAttributes(GWSortKey key);

/* Notes that a view orders the folder at path by such a key, as its stored
 * state says or as a sort just did: the next listings of the folder read
 * the attributes on their worker, so the sort that follows reads nothing on
 * the main thread.  Kept for the folders ordered so most recently. */
void GWNoteAttributeOrderInFolder(NSString *path);
BOOL GWFolderHasAttributeOrder(NSString *path);
