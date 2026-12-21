/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

/* The names of the application's own pictures for volumes (S-DESK-050). */
extern NSString *const GWPictureDisc;
extern NSString *const GWPictureNetwork;
extern NSString *const GWPictureEject;

/* S-DESK-050: the own picture a volume wears instead of the theme's disk,
 * or nil for the theme's.  A shared network folder wears the globe; an
 * optical disc, read from its device or its file system, the disc. */
NSString *GWVolumePictureName(GWVolumeKind kind, NSString *fileSystemType, NSString *device);

/* S-DOCK-040: the picture of the Dock's last tile.  A drag that carries
 * only mount points turns it into the eject symbol, whatever else is in
 * the Trash; otherwise the theme's full or empty bin (theme names). */
NSString *GWDockTrashPictureName(BOOL trashIsEmpty, BOOL carryingOnlyDisks);

/* S-DESK-016: the hard disk the installed theme provides, a new image each
 * call; nil when the theme has none.  Every volume that has no picture of
 * its own wears it. */
NSImage *GWThemeHardDiskPicture(void);

/* The picture file of name in directory, nil when it is missing. */
NSImage *GWPictureInDirectory(NSString *name, NSString *directory);

/* The picture of name from the application's Resources. */
NSImage *GWOwnPicture(NSString *name);

/* S-NET-110: YES for the folder behind the Network window. */
BOOL GWPathIsNetworkPlace(NSString *path);

/* S-DESK-050: the picture of volume, always one: its own for a disc or a
 * share, else the theme's hard disk (nil only when the theme has none). */
NSImage *GWVolumePicture(GWVolume *volume);

/* S-DESK-050, S-DESK-017: the picture of path when it is the mount point of
 * a volume (its own for a disc or a share, else the theme's hard disk), or
 * the Network window's folder; nil for everything else.  The mount table is read at most once a
 * second, so a window that builds its path bar and its sidebar reads it once. */
NSImage *GWVolumePictureForPath(NSString *path);
