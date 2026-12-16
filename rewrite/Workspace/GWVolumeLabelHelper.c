/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* gwvolumelabel: gives a mounted disk a new label, run as root through
 * "sudo -A" by WorkspaceNext (S-PLAT-611).  Plain C, linked to the C
 * library only.  Written from the execve(2), stat(2), getmntent(3) and
 * getmntinfo(3) manuals.
 *
 *   gwvolumelabel DEVICE LABEL
 *
 * Every argument is checked again here, as root: the device must be a disk
 * device under /dev named directly (no link), mounted, with a file system
 * whose labelling program GWVolumeLabelTool.h lists; the label must fit.
 * The program is started with execve, never through a shell.  A failure
 * prints one sentence on standard error and exits 1. */

#include "GWVolumeLabelTool.h"

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#if defined(__linux__)
#include <mntent.h>
#elif defined(__FreeBSD__)
#include <sys/param.h>
#include <sys/ucred.h>
/* After the two above, as getmntinfo(3) lists them. */
#include <sys/mount.h>
#endif

static int Fail(const char *message)
{
  fprintf(stderr, "%s\n", message);
  return 1;
}

/* The file system type of the mounted file system on the device with
 * number rdev, copied into type; 0 when none is mounted.  Devices are
 * compared by number, since the table may name them by another path. */
static int MountedType(dev_t rdev, char *type, size_t size)
{
  int found = 0;
#if defined(__linux__)
  FILE *table = setmntent("/proc/self/mounts", "r");
  struct mntent *entry;
  if (table == NULL) {
    return 0;
  }
  while (!found && (entry = getmntent(table)) != NULL) {
    struct stat st;
    if (strncmp(entry->mnt_fsname, "/dev/", 5) == 0 && stat(entry->mnt_fsname, &st) == 0 &&
        S_ISBLK(st.st_mode) && st.st_rdev == rdev) {
      snprintf(type, size, "%s", entry->mnt_type);
      found = 1;
    }
  }
  endmntent(table);
#elif defined(__FreeBSD__)
  struct statfs *mounts = NULL;
  int count = getmntinfo(&mounts, MNT_NOWAIT);
  int i;
  for (i = 0; !found && i < count; i++) {
    struct stat st;
    if (strncmp(mounts[i].f_mntfromname, "/dev/", 5) == 0 &&
        stat(mounts[i].f_mntfromname, &st) == 0 && S_ISCHR(st.st_mode) && st.st_rdev == rdev) {
      snprintf(type, size, "%s", mounts[i].f_fstypename);
      found = 1;
    }
  }
#else
  (void)rdev;
  (void)type;
  (void)size;
#endif
  return found;
}

int main(int argc, char **argv)
{
  const char *device;
  const char *label;
  const GWVolumeLabelTool *tool;
  char type[64];
  char program[PATH_MAX];
  char *arguments[8];
  char *environment[4];
  struct stat st;
  int n = 0;
  int i;

  if (argc != 3) {
    return Fail("usage: gwvolumelabel DEVICE LABEL");
  }
  device = argv[1];
  label = argv[2];
  /* The device is named directly: a link could be swapped after the
   * check, so it is refused rather than followed. */
  if (strncmp(device, "/dev/", 5) != 0 || strstr(device, "/../") != NULL ||
      lstat(device, &st) != 0 || S_ISLNK(st.st_mode) || !GWVolumeLabelIsDiskDevice(device)) {
    return Fail("The device is not a disk.");
  }
  if (!MountedType(st.st_rdev, type, sizeof(type))) {
    return Fail("The disk is not mounted.");
  }
  tool = GWVolumeLabelToolForFilesystem(type);
  if (tool == NULL) {
    return Fail("This kind of disk cannot be renamed.");
  }
  /* A label that starts with a hyphen would be read as an option by the
   * labelling programs, which reorder their arguments; control characters
   * have no place in a name. */
  if (label[0] == '\0' || label[0] == '-') {
    return Fail("This name cannot be used.");
  }
  for (i = 0; label[i] != '\0'; i++) {
    if ((unsigned char)label[i] < 0x20 || label[i] == 0x7f) {
      return Fail("This name cannot be used.");
    }
  }
  if (!GWVolumeLabelFits(tool, label)) {
    return Fail("The name is too long for this disk.");
  }
  if (!GWVolumeLabelToolPath(tool, program, sizeof(program))) {
    return Fail("The program that renames this kind of disk is not installed.");
  }
  arguments[n++] = program;
  for (i = 0; i < 3 && tool->verbs[i] != NULL; i++) {
    arguments[n++] = (char *)tool->verbs[i];
  }
  arguments[n++] = (char *)device;
  arguments[n++] = (char *)label;
  arguments[n] = NULL;
  /* The label is passed in UTF-8; the FAT and exFAT programs convert it by
   * the locale, so they get a UTF-8 one.  Nothing of the caller's
   * environment is passed on. */
  environment[0] = "PATH=/sbin:/usr/sbin:/bin:/usr/bin";
  environment[1] = "LC_ALL=C.UTF-8";
  environment[2] = "LANG=C.UTF-8";
  environment[3] = NULL;
  if (strcmp(type, "vfat") != 0 && strcmp(type, "exfat") != 0 && strcmp(type, "msdosfs") != 0) {
    environment[1] = "LC_ALL=C";
    environment[2] = NULL;
  }
  fflush(stderr);
  execve(program, arguments, environment);
  return Fail(strerror(errno));
}
