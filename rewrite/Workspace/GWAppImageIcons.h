/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* AppImage icons from the store of expensive images (S-LOOK-411).  An
 * AppImage is looked at once in the background: its verdict, and its icon
 * when it has one, go into the store and hold while the file's stamp is
 * unchanged, so a stored icon paints at once after a restart. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* The icon of an AppImage at size, or nil for the generic icon. */
NSImage *GWAppImageIconForItem(GWItem *item, CGFloat size);
