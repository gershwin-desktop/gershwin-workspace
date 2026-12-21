/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where desktop icons may go on the primary monitor (S-DESK-011): pure
 * functions over rectangles in the layout's coordinates (origin top left). */

#ifndef GW_DESKTOP_AREA_H
#define GW_DESKTOP_AREA_H

#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

/* The primary monitor without the menu bar strip at its top and without the
 * edge the Dock takes: its thickness at that edge.  A hidden Dock has
 * thickness 0 and takes nothing. */
NSRect GWDesktopUsableArea(NSRect primary, CGFloat menuBarHeight, GWScreenEdge dockEdge,
                           CGFloat dockThickness);

/* The usable area less the grid margins: a small one at the top and the
 * bottom, a side margin on the left. */
NSRect GWDesktopIconArea(NSRect usable);

/* Clean Up's order (S-VIEW-021): the root volume first, then the other
 * mounted volumes in their order, then the rest in the order given. */
NSArray *GWDesktopCleanUpOrder(NSArray *disks, NSArray *others, BOOL (^isRoot)(id disk));

/* Whether an event on the desktop window activates the application: only a
 * click on an inactive application does (S-DESK-004). */
BOOL GWDesktopEventActivates(NSEventType type, BOOL applicationActive);

/* Makes the folders the desktop needs in home when missing; the path of the
 * first one that cannot be made, or nil (S-DESK-014). */
NSString *GWDesktopEnsureFolders(NSString *home, NSArray *names);

#endif
