/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Opening a disk image attaches it (S-PLAT-609); opening an archive
 * extracts it, and Mount shows it as a volume (S-OPS-702, S-OPS-707). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* YES when item is a disk image, whose attaching has then started on a
 * background thread: a window opens on it once it is really mounted, and
 * one alert says why when no tool could attach it. */
BOOL GWOpenDiskImageItem(GWItem *item);

/* YES when item is an archive or a compressed file, whose extraction
 * beside itself has then started as an operation. */
BOOL GWOpenArchiveItem(GWItem *item);

/* What Extract and Mount act on: one archive or compressed file, never a
 * folder that happens to have such a name. */
BOOL GWIsExtractableItem(GWItem *item);

/* YES when the file at path is an archive Mount can show as a volume. */
BOOL GWIsMountableArchivePath(NSString *path);

/* Mounts the archive at path read-only on a background thread; a window
 * opens on it once it is mounted, one alert says why when it cannot be. */
void GWMountArchiveAtPath(NSString *path);

/* The context menu's entries for items: Extract, and Mount when the
 * archive can be one, in place of Compress for one archive; Compress
 * titled for the items otherwise.  firstName titles Compress. */
NSArray *GWArchiveMenuPaths(NSArray *items, NSString *firstName);
