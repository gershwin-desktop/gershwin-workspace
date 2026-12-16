/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search for a moved original (S-ALIAS-101), shared by GWAlias and the
 * reused alias parser (FSNAlias) so both find an original the same bounded
 * way.  Internal to GWCore. */

#import <Foundation/Foundation.h>

enum {
  /* Levels below each folder searched. */
  GWAliasSearchDepth = 3,
  /* Entries looked at in all the searches for one alias together. */
  GWAliasSearchBudget = 10000
};

/* The item below root, at most GWAliasSearchDepth levels down, with the
 * given inode number (its low 32 bits) and kind, on root's device and
 * without following links; nil when none is found before *budget runs out.
 * Each entry looked at takes one from *budget.  A subtree at skip, already
 * searched from a lower folder, is not searched again. */
NSString *GWAliasFindItem(NSString *root, NSString *skip, uint32_t inode, BOOL isFolder,
                          NSUInteger *budget);

/* The search from the nearest existing folder of path upwards, each folder
 * once, stopping at mountPoint (when given) or below "/". */
NSString *GWAliasFindMovedItem(NSString *path, NSString *mountPoint, uint32_t inode, BOOL isFolder);
