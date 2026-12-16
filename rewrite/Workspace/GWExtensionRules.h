/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The rules of the extension manager that need no running application:
 * where bundles are found and in which order (S-EXT-001 to S-EXT-004), and
 * how a call into an extension is kept from harming the application
 * (S-EXT-010 to S-EXT-013).  Plain functions without object state, so the
 * tests include them as they are. */

#ifndef GW_EXTENSION_RULES_H
#define GW_EXTENSION_RULES_H

#import "GWExtension.h"

/* <Library>/WorkspaceNext/Extensions of every domain, the user's first. */
NSArray *GWExtensionSearchFolders(void);

/* The bundles to load: every folder entry with the suffix .gwext that is
 * a directory, one per name (the first folder that has the name wins),
 * names in disabled left out, sorted by name. */
NSArray *GWExtensionBundlePaths(NSArray *folders, NSArray *disabled);

/* Whether class can be an extension's principal class. */
BOOL GWExtensionClassIsUsable(Class principal);

/* Asks extension for items for paths and moves them to the end of menu,
 * after a separator when menu already has items.  An exception drops
 * everything the call added, and the function answers NO with the
 * reason; YES otherwise, whether or not items were added. */
BOOL GWExtensionAppendItems(id extension, NSMenu *menu, NSArray *paths, NSString **failure);

/* The badge picture and count of path; nil and 0 when the extension has
 * none or raised, in which case failed is set. */
NSImage *GWExtensionBadgeImage(id extension, NSString *path, BOOL *failed);
NSInteger GWExtensionBadgeCount(id extension, NSString *path, BOOL *failed);

#endif
