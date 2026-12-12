/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/*
 * Whether the metadata index holds every file below a set of folders, so
 * that a search there can ask the index instead of reading the disk.
 */

/* status is the indexer's record of its indexable folders (status.plist):
 * dictionaries with "path", "indexed" and nested "subpaths".  A folder is
 * covered when the innermost recorded folder holding it is indexed, no
 * recorded folder inside it is still waiting to be indexed, and no folder
 * in excludedPaths holds it or lies inside it. */
BOOL MDKIndexCoversPaths(NSArray *paths, NSArray *status, NSArray *excludedPaths);

/* The same for the user's own index: NO while indexing is turned off. */
BOOL MDKUserIndexCoversPaths(NSArray *paths);
