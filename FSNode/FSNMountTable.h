/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_MOUNT_TABLE_H
#define FSN_MOUNT_TABLE_H

#import <Foundation/Foundation.h>

/** The mount table as text in the /proc/mounts format, or nil where the
 * system has none (the BSDs). */
NSString *FSNCurrentMountTable(void);

/** The entries of a mount table in the /proc/mounts and fstab format, one
 * { mountPoint, source, fsType } dictionary per line, with the escapes the
 * table writes for spaces and the like undone; empty for no table. */
NSArray *FSNMountEntriesInTable(NSString *mounts);

/** For a FUSE mount at mountPoint in mounts (the /proc/mounts format), the
 * name of the program behind it ("sshfs" for "fuse.sshfs"); an empty
 * string for a FUSE mount that names none; nil when mountPoint is not a
 * FUSE mount in mounts. */
NSString *FSNFUSESubtypeOfMountPoint(NSString *mountPoint, NSString *mounts);

/** YES for the FUSE programs that mount disk images (fuseiso, darling-dmg,
 * apfs-fuse, squashfuse); the rest reach files over a network or through an archive. */
BOOL FSNIsDiskImageFUSESubtype(NSString *subtype);

/** YES when mountPoint is a FUSE mount in mounts whose program is known
 * and does not mount disk images: sshfs and the like.  A FUSE mount that
 * names no program (ntfs-3g shows up as plain "fuseblk") is no share. */
BOOL FSNIsNetworkFUSEMount(NSString *mountPoint, NSString *mounts);

/** Where the file system mounted at mountPoint comes from ("/dev/da0s1",
 * "user@host:/"): read from mounts (the /proc/mounts format) when given,
 * else from the system (the BSDs, which have no such table). nil when
 * nothing is mounted there. */
NSString *FSNMountSourceOfMountPoint(NSString *mountPoint, NSString *mounts);

/** YES when source names a disk device (a USB stick, an SD card, a hard
 * disk); NO for the devices that hold disk images (md, loop, vnd), for
 * FUSE and for anything that is no device at all. */
BOOL FSNIsDiskDeviceSource(NSString *source);

#endif
