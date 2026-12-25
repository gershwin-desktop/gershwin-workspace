/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The mark under a running application's Dock tile (S-DOCK-059), as the
 * earlier Workspace draws it: a small sunken box, dark on its top and left
 * and light on its bottom and right, close to the screen edge.  It is
 * placed on whole pixels, so it is as crisp at scale 1.5 as at 1. */

#ifndef GW_DOCK_RUNNING_MARK_H
#define GW_DOCK_RUNNING_MARK_H

#import <AppKit/AppKit.h>

/* The box of the mark of a tile in cell (points) of a Dock on edge (a
 * GWScreenEdge) drawn at scale pixels a point; on whole pixels. */
NSRect GWDockRunningMarkRect(NSRect cell, NSInteger edge, CGFloat scale);

/* Draws the mark in mark at scale; glow, when given, fills it with one
 * colour instead (the shelf's light). */
void GWDockDrawRunningMark(NSRect mark, CGFloat scale, NSColor *glow);

#endif
