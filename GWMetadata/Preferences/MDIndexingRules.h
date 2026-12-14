/*
 * MDIndexingRules.h - which folders and suffixes the indexing preferences
 * accept
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#ifndef MDINDEXING_RULES_H
#define MDINDEXING_RULES_H

#import <Foundation/Foundation.h>

/* Each answers why the entry cannot be added to its list, nil when it can.
 * Indexed folders must not overlap one another or an excluded folder; an
 * excluded folder must lie inside an indexed one without overlapping
 * another excluded one or covering an indexed one. */
NSString *MDIndexingRefusalToIndex(NSString *path, NSArray *indexed, NSArray *excluded);
NSString *MDIndexingRefusalToExclude(NSString *path, NSArray *indexed, NSArray *excluded);
NSString *MDIndexingRefusalOfSuffix(NSString *suffix, NSArray *suffixes);

#endif
