/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The indexing settings fswatcher, the indexer, its preferences and the
 * search window share, with what each falls back to when the user chose
 * nothing.
 */

#ifndef DBK_INDEXING_DEFAULTS_H
#define DBK_INDEXING_DEFAULTS_H

#import <Foundation/Foundation.h>

/* The folders to index: the configured ones, or else the home folder, every
 * Applications folder and the Headers and Documentation folders of every
 * Library that has them. */
NSArray *DBKIndexedPaths(NSArray *configured);

/* The file suffixes left out of the index: the configured ones, or else
 * build products, logs and temporary files. */
NSArray *DBKExcludedSuffixes(NSArray *configured);

#endif
