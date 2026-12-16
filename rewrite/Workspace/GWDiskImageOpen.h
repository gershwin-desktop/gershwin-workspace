/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Opening a disk image attaches it (S-PLAT-609). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* YES when item is a disk image, whose attaching has then started on a
 * background thread: a window opens on it once it is really mounted, and
 * one alert says why when no tool could attach it. */
BOOL GWOpenDiskImageItem(GWItem *item);
