/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one extended attribute layer of Core, below GSFileMetadata, the Info
 * model and the copier.  Written from the xattr(7), getxattr(2) and
 * extattr(2) manuals.
 *
 * Names are given in the Linux form, with the namespace in front
 * ("user.com.apple.FinderInfo"); where the system keeps the namespace apart
 * (FreeBSD) it is split off here.  A link is never followed: an attribute
 * written through a link would land on whatever it points to.  Systems
 * without user attributes (OpenBSD) answer ENOTSUP, so callers fall back to
 * the "._" sidecar there. */

#import <Foundation/Foundation.h>

#include <sys/types.h>

/* 0, or -1 with errno set. */
int GWXattrSet(const char *path, const char *name, const void *value, size_t size);
/* The same on an open file, for the copier. */
int GWXattrSetOnDescriptor(int descriptor, const char *name, const void *value, size_t size);
/* The length of the value (with value NULL, the length it needs), or -1
 * with errno set. */
ssize_t GWXattrGet(const char *path, const char *name, void *value, size_t size);
/* The names, each ending in a NUL, or the length they need; -1 with errno
 * set. */
ssize_t GWXattrList(const char *path, char *list, size_t size);
/* 0, or -1 with errno set. */
int GWXattrRemove(const char *path, const char *name);

/* Whether errno value code says the file system or the system keeps no
 * such attribute at all (or not this large), so the data belongs in the
 * sidecar; a permission error is no such refusal. */
BOOL GWXattrRefused(int code);

/* The file system type of the volume holding path ("ext4", "vfat",
 * "msdosfs", "cifs", "fuseblk", ...), nil when it cannot be told. */
NSString *GWFileSystemTypeAtPath(NSString *path);
/* Network shares of the SMB family. */
BOOL GWFileSystemTypeIsSMB(NSString *type);
/* Any network share: NFS, SMB, AFP, WebDAV, SSH and the like, by the
 * names this file's reader and the mount tables give. */
BOOL GWFileSystemTypeIsNetwork(NSString *type);
/* HFS and HFS Plus volumes, whose inode numbers are the catalog ids
 * other systems resolve aliases by. */
BOOL GWFileSystemTypeHasCatalogIDs(NSString *type);
/* 1 for volumes another system reads through "._" files rather than
 * extended attributes (FAT, exFAT, NTFS, SMB shares), 0 otherwise. */
NSInteger GWFileSystemTypeWantsAppleDouble(NSString *type);

/* Tests: YES makes every write refused as on a system without attributes. */
void GWXattrSetRefusedForTesting(BOOL refused);
