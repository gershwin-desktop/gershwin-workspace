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
/* The emblem of path for a square of side points, likewise. */
NSImage *GWExtensionEmblem(id extension, NSString *path, CGFloat side, BOOL *failed);

/* Where an emblem is drawn over icon (S-EXT-029): a disc of about half the
 * icon's side over the middle of a folder's body, a little right of and
 * below the icon's center. */
NSRect GWExtensionEmblemRect(NSRect icon, BOOL flipped);

/* The smallest icon side that shows a count (S-EXT-026). */
extern const CGFloat GWExtensionCountSmallestIcon;

/* The pill a count is drawn in over icon, as a rectangle of the view the
 * icon is drawn in: a third of the icon's side high, two points inside
 * its top right corner, and as wide as its text with room at either end
 * (S-EXT-026).  textWidth is the width of the count's text in
 * GWExtensionCountFont(icon). */
NSRect GWExtensionCountRect(NSRect icon, CGFloat textWidth, BOOL flipped);
NSFont *GWExtensionCountFont(NSRect icon);
/* "99+" above 99. */
NSString *GWExtensionCountText(NSInteger count);
/* Draws count over icon: a pure red pill with the number in white. */
void GWExtensionDrawCount(NSInteger count, NSRect icon, BOOL flipped);

#endif
