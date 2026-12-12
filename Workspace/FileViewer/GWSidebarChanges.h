/*
 * GWSidebarChanges.h - which file operations change what the sidebar lists.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_SIDEBAR_CHANGES_H
#define GW_SIDEBAR_CHANGES_H

#import <Foundation/Foundation.h>

/* Whether the file operation described by opinfo (operation, source,
 * destination, files, as GWFileSystemDidChangeNotification carries it) can
 * change a sidebar that lists shownPaths: a disk mounted or ejected, a
 * listed path or a folder holding one moved or removed, or an item coming or
 * going in a folder that holds a listed path or in one of mountRoots. */
BOOL GWSidebarChangeAffects(NSDictionary *opinfo, NSArray *shownPaths, NSArray *mountRoots);

#endif
