/*
 * GWUmountMountPoint.h - removing the directory a volume was mounted on.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * After a successful unmount the umount and eject wrappers remove the
 * empty directory the volume was mounted on, as automounters leave one
 * behind for every volume. They usually run as root, and the path comes
 * from the command line, so the directory is only removed when it was a
 * mount point before the unmount and is none any more, when no part of the
 * path is a symbolic link, and when it is not a directory directly under
 * the root such as /mnt or /media. Plain C.
 */

#ifndef GW_UMOUNT_MOUNT_POINT_H
#define GW_UMOUNT_MOUNT_POINT_H

#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
/* sys/param.h first: the BSDs' sys/mount.h needs what it defines. */
#include <sys/param.h>

#include <sys/mount.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs: getmntinfo() fills struct statvfs,
 * which has the same f_mntonname, f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#else
#include <mntent.h>
#include <stdio.h>
#endif

/* Whether the mount table lists a file system mounted on "path". */
static inline int GWUmountIsListedMountPoint(const char *path)
{
  int listed = 0;
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
  struct statfs *mounts;
  int count = getmntinfo(&mounts, MNT_NOWAIT);

  for (int i = 0; i < count && !listed; i++) {
    listed = (strcmp(mounts[i].f_mntonname, path) == 0);
  }
#else
  /* getmntent() undoes the octal escapes of blanks in /proc/self/mounts. */
  FILE *table = setmntent("/proc/self/mounts", "r");
  struct mntent *entry;

  if (table == NULL) {
    return 0;
  }
  while (!listed && (entry = getmntent(table)) != NULL) {
    listed = (strcmp(entry->mnt_dir, path) == 0);
  }
  endmntent(table);
#endif
  return listed;
}

/* Opens the directory that holds the last component of the absolute path
 * "path", following no symbolic link on the way, and copies that last
 * component to "name". -1 when the path is not a plain absolute path at
 * least two levels deep. */
static inline int GWUmountOpenParentNoFollow(const char *path, char *name, size_t nameSize)
{
  char component[PATH_MAX];
  const char *start;
  const char *slash;
  int fd;

  if (path[0] != '/' || strlen(path) >= PATH_MAX) {
    return -1;
  }
  /* A directory right under the root, such as /mnt or /media, is where
   * mount points are made, not one itself. */
  slash = strrchr(path, '/');
  if (slash == path) {
    return -1;
  }

  fd = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  start = path + 1;
  while (fd >= 0) {
    size_t length;
    int next;

    slash = strchr(start, '/');
    length = (slash != NULL) ? (size_t)(slash - start) : strlen(start);
    /* Empty, "." and ".." components would make the path mean something
     * other than it says. */
    if (length == 0 || (length == 1 && start[0] == '.') ||
        (length == 2 && start[0] == '.' && start[1] == '.')) {
      close(fd);
      return -1;
    }
    memcpy(component, start, length);
    component[length] = '\0';
    if (slash == NULL) {
      if (length >= nameSize) {
        close(fd);
        return -1;
      }
      memcpy(name, component, length + 1);
      return fd;
    }
    next = openat(fd, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    close(fd);
    fd = next;
    start = slash + 1;
  }
  return -1;
}

/* Removes "path" if it is an empty directory, reached without a symbolic
 * link, that is not a mount point (any more). 1 when it was removed. */
static inline int GWUmountRemoveMountPointDirectory(const char *path)
{
  char name[PATH_MAX];
  struct stat parent;
  struct stat directory;
  int parentFD = GWUmountOpenParentNoFollow(path, name, sizeof(name));
  int removed = 0;

  if (parentFD < 0) {
    return 0;
  }
  /* Still on another device than its parent: something is mounted there
   * again, so it is not the empty directory below the volume. */
  if (fstat(parentFD, &parent) == 0 &&
      fstatat(parentFD, name, &directory, AT_SYMLINK_NOFOLLOW) == 0 && S_ISDIR(directory.st_mode) &&
      directory.st_dev == parent.st_dev) {
    /* Removes nothing but an empty directory, and does not follow a link
     * put in its place since. */
    removed = (unlinkat(parentFD, name, AT_REMOVEDIR) == 0);
  }
  close(parentFD);
  return removed;
}

#endif
