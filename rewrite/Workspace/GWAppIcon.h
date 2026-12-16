/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's icon (T-039, S-DOCK-011): a dark rounded square with
 * a light rim and the Command key sign, drawn here because the bundle has
 * no cleared icon file, and an application without one shows the
 * toolkit's black and white logo in the Dock and the menu. */

#import <AppKit/AppKit.h>

/* The icon as a square bitmap of pixels on a side. */
NSImage *GWWorkspaceIcon(NSInteger pixels);
