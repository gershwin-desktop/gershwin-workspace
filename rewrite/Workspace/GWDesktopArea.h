/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where desktop icons may go on the primary monitor (S-DESK-011): pure
 * functions over rectangles in the layout's coordinates (origin top left). */

#ifndef GW_DESKTOP_AREA_H
#define GW_DESKTOP_AREA_H

#import <GWPlatform/GWPlatform.h>

/* The primary monitor without the menu bar strip at its top and without the
 * edge the Dock takes: its thickness at that edge.  A hidden Dock has
 * thickness 0 and takes nothing. */
NSRect GWDesktopUsableArea(NSRect primary, CGFloat menuBarHeight, GWScreenEdge dockEdge,
                           CGFloat dockThickness);

/* The usable area less the grid margins: a small one at the top and the
 * bottom, a side margin on the left. */
NSRect GWDesktopIconArea(NSRect usable);

#endif
