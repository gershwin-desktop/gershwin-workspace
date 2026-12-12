/* GWVolumeID.h
 *
 * Stable volume identifier for .DS_Store per-volume cache.
 * Provides volume UUID from statfs, network/read-only detection,
 * and cache path generation matching macOS Finder's convention:
 *   ~/Library/Caches/com.apple.finder/<VOLUME_ID>.DS_Store
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import <Foundation/Foundation.h>

@interface GWVolumeID : NSObject

/**
 * Return a stable identifier string for the volume containing @p path.
 * On Linux: hex-encoded f_fsid (two 32-bit ints) from statfs.
 * Falls back to an MD5 hash of the mount source if f_fsid is zero.
 * Results are cached in-process.
 */
+ (NSString *)volumeIDForPath:(NSString *)path;

/* The name a file system's identity carries in one of @p directories
 * (Linux /dev/disk/by-uuid, FreeBSD /dev/ufsid and /dev/gptid): the entry
 * that is, or links to, the same device as @p devicePath.  nil when none
 * is.  Unlike f_fsid, which follows the device number, it is the same every
 * time removable media is inserted. */
+ (NSString *)filesystemIdentityForDevice:(NSString *)devicePath
                            inDirectories:(NSArray *)directories;

/**
 * Return the cache directory ~/Library/Caches/com.apple.finder/,
 * creating it if necessary.
 */
+ (NSString *)cacheDirectory;

/**
 * Return the full path to the per-volume cache file for @p path:
 *   ~/Library/Caches/com.apple.finder/<VOLUME_ID>.DS_Store
 */
+ (NSString *)cacheFilePathForPath:(NSString *)path;

/* A cache file that older versions named after the device id of the
 * volume @p path is on is renamed to the name +cacheFilePathForPath: gives,
 * so the layouts kept in it are found again. */
+ (void)adoptLegacyCacheFileForPath:(NSString *)path;

/**
 * Return YES if @p path resides on a network mount.
 * On Linux: checks f_type for NFS (0x6969), CIFS/SMB (0xFF534D42),
 * or any FUSE mount (0xBEEF) whose source contains common network
 * indicators (sshfs, gvfsd, etc.).
 */
+ (BOOL)isNetworkMount:(NSString *)path;

/**
 * Return YES if @p path resides on a read-only volume.
 * Checks statfs f_flags & MS_RDONLY (Linux) or MNT_RDONLY (BSD).
 */
+ (BOOL)isReadOnlyVolume:(NSString *)path;

/**
 * Return the filesystem type name (e.g. @"ext4", @"nfs", @"fuseblk").
 * Uses statfs f_type mapped to well-known magic numbers.
 */
+ (NSString *)filesystemTypeForPath:(NSString *)path;

/**
 * Return the mount source device path for the volume containing @p path.
 * On Linux reads /proc/self/mountinfo; on BSD uses f_mntfromname.
 */
+ (NSString *)mountSourceForPath:(NSString *)path;

/**
 * Return the mount point for the volume containing @p path.
 */
+ (NSString *)mountPointForPath:(NSString *)path;

/**
 * Flush the in-process volume-ID cache (useful when volumes change).
 */
+ (void)flushCache;

/**
 * Enumerate the whole mount table without statting any mount point: one
 * dictionary per entry, with the same "mountPoint"/"source"/"fsType" keys
 * +mountPointForPath: etc. build from. On Linux this reads @p tablePath
 * with getmntent - pass nil for the live table (/proc/self/mounts, the
 * only one that also supports poll(2) POLLPRI, which is what
 * GWDesktopManager's mount-change watcher blocks on), or a fixture file
 * path from a test. On the BSDs getmntinfo(3) always reads the live
 * kernel table and @p tablePath is ignored - there is no on-disk file to
 * redirect it to. Returns an empty array (never nil) if the table could
 * not be read.
 */
+ (NSArray *)mountedFilesystemsFromTable:(NSString *)tablePath;

/** Convenience for +mountedFilesystemsFromTable: against the live table. */
+ (NSArray *)mountedFilesystems;

/** Of @p paths, the ones the mount table at @p tablePath (nil: the live
 * one, as for +mountedFilesystemsFromTable:) no longer lists as mount
 * points. Reads the table only, so a hung mount cannot block it. */
+ (NSArray *)pathsNoLongerMounted:(NSArray *)paths inTable:(NSString *)tablePath;

/** Waits up to @p limit seconds for the live mount table to stop listing
 * @p path; YES once it does. Reads the table only, so a mount whose server
 * has gone cannot hang it. */
+ (BOOL)waitUntilUnmounted:(NSString *)path within:(NSTimeInterval)limit;

/** The entry of @p mounts (as +mountedFilesystems gives them) whose mount
 * point is @p path, nil when @p path is not a mount point there. */
+ (NSDictionary *)mountEntryAtPath:(NSString *)path inMounts:(NSArray *)mounts;

/** Whether a mount table's file system type is FUSE serving @p subtype
 * ("sshfs"): "fuse.sshfs" on Linux, "fusefs.sshfs" on FreeBSD. With a nil
 * subtype, any FUSE file system that names what serves it. */
+ (BOOL)isFUSEFilesystemType:(NSString *)fsType subtype:(NSString *)subtype;

@end
