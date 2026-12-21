/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's icon (T-039, S-DOCK-011): the Workspace picture of the
 * bundle (Resources/Workspace.png), redrawn as a square bitmap, because the
 * Dock and the menu scale a bitmap smoothly and a 500 pixel picture is far
 * larger than any size they show. */

#import <AppKit/AppKit.h>

/* picture as a square bitmap of pixels on a side, scaled to fill it. */
NSImage *GWWorkspaceIconFromImage(NSImage *picture, NSInteger pixels);

/* The bundle's Workspace picture as a square bitmap of pixels on a side. */
NSImage *GWWorkspaceIcon(NSInteger pixels);
