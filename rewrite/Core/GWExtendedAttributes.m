/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWExtendedAttributes.h"

#include <errno.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/param.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs, which has the same f_mntonname,
 * f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#if defined(__linux__)
#include <mntent.h>
#include <sys/statfs.h>
#include <sys/xattr.h>
#elif defined(__FreeBSD__) || defined(__NetBSD__)
#include <sys/extattr.h>
#endif

static BOOL refusedForTesting = NO;

void GWXattrSetRefusedForTesting(BOOL refused)
{
  refusedForTesting = refused;
}

#if defined(__FreeBSD__) || defined(__NetBSD__)
/* FreeBSD and NetBSD name the namespace apart; only the user namespace is
 * used.  FreeBSD keeps a name there without "user.".  NetBSD keeps it
 * whole, as its setxattr and getxattr do, which other programs and its
 * own tools use for the same attributes. */
#if defined(__NetBSD__)
#define GW_STORED_PREFIX 0
#else
#define GW_STORED_PREFIX 5
#endif
static const char *UserName(const char *name)
{
  if (strncmp(name, "user.", 5) != 0) {
    errno = EOPNOTSUPP;
    return NULL;
  }
  return name + GW_STORED_PREFIX;
}
#endif

int GWXattrSet(const char *path, const char *name, const void *value, size_t size)
{
  if (refusedForTesting) {
    errno = ENOTSUP;
    return -1;
  }
#if defined(__linux__)
  return lsetxattr(path, name, value, size, 0);
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  const char *user = UserName(name);
  if (user == NULL) {
    return -1;
  }
  return extattr_set_link(path, EXTATTR_NAMESPACE_USER, user, value, size) < 0 ? -1 : 0;
#else
  (void)path;
  (void)name;
  (void)value;
  (void)size;
  errno = ENOTSUP;
  return -1;
#endif
}

int GWXattrSetOnDescriptor(int descriptor, const char *name, const void *value, size_t size)
{
  if (refusedForTesting) {
    errno = ENOTSUP;
    return -1;
  }
#if defined(__linux__)
  return fsetxattr(descriptor, name, value, size, 0);
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  const char *user = UserName(name);
  if (user == NULL) {
    return -1;
  }
  return extattr_set_fd(descriptor, EXTATTR_NAMESPACE_USER, user, value, size) < 0 ? -1 : 0;
#else
  (void)descriptor;
  (void)name;
  (void)value;
  (void)size;
  errno = ENOTSUP;
  return -1;
#endif
}

ssize_t GWXattrGet(const char *path, const char *name, void *value, size_t size)
{
#if defined(__linux__)
  return lgetxattr(path, name, value, size);
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  const char *user = UserName(name);
  if (user == NULL) {
    return -1;
  }
  return extattr_get_link(path, EXTATTR_NAMESPACE_USER, user, value, size);
#else
  (void)path;
  (void)name;
  (void)value;
  (void)size;
  errno = ENOTSUP;
  return -1;
#endif
}

ssize_t GWXattrList(const char *path, char *list, size_t size)
{
#if defined(__linux__)
  return llistxattr(path, list, size);
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  /* The kernel gives each name after a length byte; the needed length is
   * worked out from the kernel's list first. */
  ssize_t raw = extattr_list_link(path, EXTATTR_NAMESPACE_USER, NULL, 0);
  if (raw <= 0) {
    return raw;
  }
  NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)raw];
  raw = extattr_list_link(path, EXTATTR_NAMESPACE_USER, [buffer mutableBytes], (size_t)raw);
  if (raw < 0) {
    return -1;
  }
  /* A name is passed on as "user." and what FreeBSD keeps, or as NetBSD
   * keeps it; there a name without "user." is not one of these and is
   * left out. */
  const unsigned char *b = [buffer bytes];
  const size_t added = GW_STORED_PREFIX;
  size_t needed = 0;
  for (ssize_t at = 0; at < raw && at + 1 + b[at] <= raw; at += 1 + b[at]) {
    if (added == 0 && (b[at] < 5 || memcmp(b + at + 1, "user.", 5) != 0)) {
      continue;
    }
    needed += added + b[at] + 1;
  }
  if (list == NULL) {
    return (ssize_t)needed;
  }
  if (size < needed) {
    errno = ERANGE;
    return -1;
  }
  size_t out = 0;
  for (ssize_t at = 0; at < raw && at + 1 + b[at] <= raw; at += 1 + b[at]) {
    if (added == 0 && (b[at] < 5 || memcmp(b + at + 1, "user.", 5) != 0)) {
      continue;
    }
    memcpy(list + out, "user.", added);
    memcpy(list + out + added, b + at + 1, b[at]);
    out += added + b[at];
    list[out++] = '\0';
  }
  return (ssize_t)out;
#else
  (void)path;
  (void)list;
  (void)size;
  errno = ENOTSUP;
  return -1;
#endif
}

int GWXattrRemove(const char *path, const char *name)
{
  if (refusedForTesting) {
    errno = ENOTSUP;
    return -1;
  }
#if defined(__linux__)
  return lremovexattr(path, name);
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  const char *user = UserName(name);
  if (user == NULL) {
    return -1;
  }
  return extattr_delete_link(path, EXTATTR_NAMESPACE_USER, user);
#else
  (void)path;
  (void)name;
  errno = ENOTSUP;
  return -1;
#endif
}

BOOL GWXattrRefused(int code)
{
  /* E2BIG and ENOSPC: the value does not fit (ext4 keeps about 4 KiB per
   * file), which a sidecar can hold. */
  return code == ENOTSUP || code == EOPNOTSUPP || code == E2BIG || code == ENOSPC;
}

#pragma mark - File system types

#if defined(__linux__)
/* The statfs(2) magic numbers of the types the metadata rules tell apart. */
static NSString *TypeForMagic(unsigned long magic)
{
  static const struct {
    unsigned long magic;
    const char *name;
  } types[] = {
    { 0xEF53, "ext4" },        { 0x58465342, "xfs" },   { 0x9123683E, "btrfs" },
    { 0x01021994, "tmpfs" },   { 0x2FC12FC1, "zfs" },   { 0xF2F52010, "f2fs" },
    { 0x4d44, "vfat" },        { 0x2011BAB0, "exfat" }, { 0x5346544e, "ntfs" },
    { 0xFF534D42, "cifs" },    { 0xFE534D42, "smb3" },  { 0x517B, "smbfs" },
    { 0x6969, "nfs" },         { 0x9660, "iso9660" },   { 0x15013346, "udf" },
    { 0x794c7630, "overlay" }, { 0x65735546, "fuse" },  { 0x482b, "hfsplus" },
    { 0x4244, "hfs" },
  };
  for (size_t i = 0; i < sizeof(types) / sizeof(types[0]); i++) {
    if (types[i].magic == magic) {
      return [NSString stringWithUTF8String:types[i].name];
    }
  }
  return [NSString stringWithFormat:@"0x%lx", magic];
}

/* A FUSE volume says what it is only in the mount table ("fuseblk" for
 * ntfs-3g and exFAT drivers, "fuse.rclone", ...): the entry with the
 * longest mount point above path. */
static NSString *FuseTypeOf(const char *path)
{
  char resolved[PATH_MAX];
  if (realpath(path, resolved) == NULL) {
    return nil;
  }
  FILE *table = setmntent("/proc/self/mounts", "r");
  if (table == NULL) {
    return nil;
  }
  NSString *type = nil;
  size_t best = 0;
  struct mntent entry;
  /* A buffer of this read's own: other threads read the table at the
   * same time, and getmntent(3) shares one buffer per process. */
  char line[4 * PATH_MAX];
  while (getmntent_r(table, &entry, line, sizeof(line)) != NULL) {
    size_t length = strlen(entry.mnt_dir);
    BOOL above = strncmp(resolved, entry.mnt_dir, length) == 0 &&
                 (resolved[length] == '/' || resolved[length] == '\0' || length == 1);
    if (above && length >= best) {
      best = length;
      type = [NSString stringWithUTF8String:entry.mnt_type];
    }
  }
  endmntent(table);
  return type;
}
#endif

NSString *GWFileSystemTypeAtPath(NSString *path)
{
  const char *rep = [path fileSystemRepresentation];
  struct statfs info;
  if (rep == NULL || statfs(rep, &info) != 0) {
    return nil;
  }
#if defined(__linux__)
  NSString *type = TypeForMagic((unsigned long)info.f_type);
  if ([type isEqualToString:@"fuse"]) {
    return FuseTypeOf(rep) ?: type;
  }
  return type;
#else
  return [NSString stringWithUTF8String:info.f_fstypename];
#endif
}

BOOL GWFileSystemTypeIsSMB(NSString *type)
{
  NSString *lower = [type lowercaseString];
  return [lower isEqualToString:@"cifs"] || [lower isEqualToString:@"smb3"] ||
         [lower isEqualToString:@"smb2"] || [lower isEqualToString:@"smbfs"];
}

BOOL GWFileSystemTypeIsNetwork(NSString *type)
{
  static NSSet *types;
  if (types == nil) {
    types = [NSSet setWithObjects:@"nfs", @"nfs4", @"cifs", @"smb3", @"smbfs", @"ncpfs", @"afs",
                                  @"afpfs", @"davfs", @"webdav", @"ceph", @"glusterfs", @"9p",
                                  @"fuse.sshfs", @"sshfs", @"fusefs.sshfs", @"fuse.rclone",
                                  @"fuse.davfs2", @"fuse.afpfs", @"fuse.glusterfs",
                                  @"fuse.curlftpfs", @"fuse.smbnetfs", @"fusefs.smbnetfs", nil];
  }
  return [types containsObject:type];
}

BOOL GWFileSystemTypeHasCatalogIDs(NSString *type)
{
  /* The kernel drivers and the FUSE one of the BSDs. */
  NSString *lower = [type lowercaseString];
  return [lower isEqualToString:@"hfsplus"] || [lower isEqualToString:@"hfs"] ||
         [lower isEqualToString:@"fusefs.hfsfuse"] || [lower isEqualToString:@"fuse.hfsfuse"];
}

NSInteger GWFileSystemTypeWantsAppleDouble(NSString *type)
{
  static NSSet *types = nil;
  if (types == nil) {
    /* Linux, FreeBSD and OpenBSD names, the FUSE drivers' and the names
     * Windows gives its volumes; rclone mounts cloud storage that other
     * systems read too. */
    types = [[NSSet alloc] initWithObjects:@"vfat", @"msdos", @"msdosfs", @"fat", @"fat32",
                                           @"exfat", @"fusefs.exfat", @"ntfs", @"ntfs3", @"fuseblk",
                                           @"fusefs.ntfs", @"fuse.rclone", @"fusefs.rclone", nil];
  }
  NSString *lower = [type lowercaseString];
  return ([types containsObject:lower] || GWFileSystemTypeIsSMB(lower)) ? 1 : 0;
}
