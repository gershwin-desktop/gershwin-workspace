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
