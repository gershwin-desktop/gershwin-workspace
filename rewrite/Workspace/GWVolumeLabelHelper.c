/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* gwvolumelabel: writes a mounted disk's file system label, run as root
 * through "sudo -A" by WorkspaceNext (S-PLAT-611).  Plain C, linked to the
 * C library only.  Written from the execve(2), stat(2), umount(2),
 * unmount(2), ioctl_fslabel(2), getmntent(3), getmntinfo(3), mount(8),
 * glabel(8) and udevadm(8) manuals.
 *
 *   gwvolumelabel DEVICE LABEL [FOLDER]
 *
 * Every argument is checked again here, as root: the device must be a disk
 * device under /dev named directly (no link), mounted, with a file system
 * GWFileSystemTools.h lists; the label must be one that file system takes
 * as it is.  A file system whose program writes behind its back is
 * unmounted, labelled and mounted again with the options it had, in FOLDER
 * next to its old mount point when that lies in a volume folder (the
 * system named it after the old label), else where it was.  Programs are
 * started with execve, never through a shell, with a fixed environment.  A
 * failure prints one sentence on standard error and exits 1. */

#include "../Platform/GWFileSystemTools.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#if defined(__linux__)
#include <mntent.h>
#include <sys/mount.h>
#elif defined(__FreeBSD__)
#include <pwd.h>
#include <sys/param.h>
#include <sys/ucred.h>
/* After the two above, as getmntinfo(3) lists them. */
#include <sys/mount.h>
#endif

/* FS_IOC_SETFSLABEL of <linux/fs.h>, which clashes with <sys/mount.h>. */
#define GWLabelIoctl _IOW(0x94, 50, char[256])

typedef struct GWMount {
  char device[PATH_MAX];
  char point[PATH_MAX];
  char type[64];
  char options[1024];
  unsigned long owner; /* who mounted it, on FreeBSD; 0 elsewhere */
} GWMount;

static char *const Environment[] = { "PATH=/sbin:/usr/sbin:/bin:/usr/bin", "LC_ALL=C.UTF-8",
                                     "LANG=C.UTF-8", NULL };

static int Fail(const char *message)
{
  fprintf(stderr, "%s\n", message);
  return 1;
}

/* Runs argv (argv[0] a full path) and answers its exit status, -1 when it
 * did not run.  Its own output is dropped: the helper says what failed in
 * one sentence of its own.  With "capture", standard output is read into
 * it instead. */
static int Run(char *const argv[], char *capture, size_t size)
{
  int channel[2] = { -1, -1 };
  int status = 0;
  pid_t pid;

  if (capture != NULL && pipe(channel) != 0) {
    return -1;
  }
  fflush(stderr);
  pid = fork();
  if (pid == 0) {
    int sink = open("/dev/null", O_RDWR);
    dup2(capture != NULL ? channel[1] : sink, 1);
    dup2(sink, 2);
    execve(argv[0], argv, Environment);
    _exit(127);
  }
  if (capture != NULL) {
    size_t used = 0;
    ssize_t n;
    close(channel[1]);
    while (pid > 0 && used + 1 < size &&
           (n = read(channel[0], capture + used, size - used - 1)) > 0) {
      used += (size_t)n;
    }
    capture[used] = '\0';
    close(channel[0]);
  }
  if (pid < 0) {
    return -1;
  }
  while (waitpid(pid, &status, 0) < 0) {
    if (errno != EINTR) {
      return -1;
    }
  }
  return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

/* The mount of the device with number rdev; 0 when it is not mounted.
 * Devices are compared by number, since the table may name them by another
 * path. */
static int FindMount(dev_t rdev, GWMount *mount)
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
      snprintf(mount->device, sizeof(mount->device), "%s", entry->mnt_fsname);
      snprintf(mount->point, sizeof(mount->point), "%s", entry->mnt_dir);
      snprintf(mount->type, sizeof(mount->type), "%s", entry->mnt_type);
      snprintf(mount->options, sizeof(mount->options), "%s", entry->mnt_opts);
      mount->owner = 0;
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
    uint64_t flags = mounts[i].f_flags;
    if (strncmp(mounts[i].f_mntfromname, "/dev/", 5) == 0 &&
        stat(mounts[i].f_mntfromname, &st) == 0 && S_ISCHR(st.st_mode) && st.st_rdev == rdev) {
      snprintf(mount->device, sizeof(mount->device), "%s", mounts[i].f_mntfromname);
      snprintf(mount->point, sizeof(mount->point), "%s", mounts[i].f_mntonname);
      snprintf(mount->type, sizeof(mount->type), "%s", mounts[i].f_fstypename);
      snprintf(mount->options, sizeof(mount->options), "%s%s%s%s%s",
               (flags & MNT_RDONLY) ? "ro" : "rw", (flags & MNT_NOEXEC) ? ",noexec" : "",
               (flags & MNT_NOSUID) ? ",nosuid" : "", (flags & MNT_NOATIME) ? ",noatime" : "",
               (flags & MNT_SYNCHRONOUS) ? ",sync" : "");
      mount->owner = (unsigned long)mounts[i].f_owner;
      found = 1;
    }
  }
#else
  (void)rdev;
  (void)mount;
#endif
  return found;
}

/* Linux shows options the mount program does not take back. */
static void DropOption(char *options, const char *option)
{
  size_t length = strlen(option);
  char *p = options;

  while ((p = strstr(p, option)) != NULL) {
    if ((p == options || p[-1] == ',') && (p[length] == ',' || p[length] == '\0')) {
      memmove(p, p + length + (p[length] == ','), strlen(p + length + (p[length] == ',')) + 1);
    }
    else {
      p += length;
    }
  }
  length = strlen(options);
  if (length > 0 && options[length - 1] == ',') {
    options[length - 1] = '\0';
  }
}

#if defined(__FreeBSD__)
/* A file system mounted through a GEOM label ("/dev/msdosfs/OLD") loses
 * that device with the label, so it is mounted again from the provider
 * under it, which "glabel status -s" names. */
static void ProviderOfLabel(char *device, size_t size)
{
  char program[PATH_MAX];
  char status[8192];
  char *argv[4];
  char *line;

  if (strchr(device + 5, '/') == NULL ||
      !GWFileSystemProgramPath("glabel", program, sizeof(program))) {
    return;
  }
  argv[0] = program;
  argv[1] = "status";
  argv[2] = "-s";
  argv[3] = NULL;
  if (Run(argv, status, sizeof(status)) != 0) {
    return;
  }
  for (line = strtok(status, "\n"); line != NULL; line = strtok(NULL, "\n")) {
    char name[PATH_MAX];
    char state[64];
    char component[PATH_MAX];
    if (sscanf(line, "%1023s %63s %1023s", name, state, component) == 3 &&
        strcmp(name, device + 5) == 0) {
      snprintf(device, size, "/dev/%s", component);
      return;
    }
  }
}
#endif

/* Unmounts the file system; 0 on success with errno set otherwise. */
static int Unmount(const char *point)
{
#if defined(__linux__)
  return umount2(point, 0);
#elif defined(__FreeBSD__)
  return unmount(point, 0);
#else
  (void)point;
  errno = ENOSYS;
  return -1;
#endif
}

static int Mount(const GWMount *mount, const char *point)
{
  char program[PATH_MAX];
  char *argv[12];
  int n = 0;

#if defined(__FreeBSD__)
  /* FAT keeps no owners: a disk the user mounted stays the user's. */
  char user[32];
  char group[32];
  struct passwd *owner = getpwuid((uid_t)mount->owner);
  if (mount->owner != 0 && owner != NULL && strcmp(mount->type, "msdosfs") == 0 &&
      GWFileSystemProgramPath("mount_msdosfs", program, sizeof(program))) {
    snprintf(user, sizeof(user), "%lu", mount->owner);
    snprintf(group, sizeof(group), "%lu", (unsigned long)owner->pw_gid);
    argv[n++] = program;
    argv[n++] = "-u";
    argv[n++] = user;
    argv[n++] = "-g";
    argv[n++] = group;
  }
#endif
  if (n == 0) {
    if (!GWFileSystemProgramPath("mount", program, sizeof(program))) {
      return -1;
    }
    argv[n++] = program;
    argv[n++] = "-t";
    argv[n++] = (char *)mount->type;
  }
  if (mount->options[0] != '\0') {
    argv[n++] = "-o";
    argv[n++] = (char *)mount->options;
  }
  argv[n++] = (char *)mount->device;
  argv[n++] = (char *)point;
  argv[n] = NULL;
  return Run(argv, NULL, 0);
}

/* Where the file system is mounted again: "folder" next to the old mount
 * point when that is in a volume folder and "folder" is free, else the old
 * mount point.  Called once it is unmounted, so the old folder's own owner
 * and mode are read.  Answers 1 when the folder was made here. */
static int NewMountPoint(const char *old, const char *folder, char *point, size_t size)
{
  char parent[PATH_MAX];
  char *slash;
  struct stat was;
  struct stat st;
  struct stat up;

  snprintf(point, size, "%s", old);
  snprintf(parent, sizeof(parent), "%s", old);
  slash = strrchr(parent, '/');
  if (folder == NULL || slash == NULL || folder[0] == '\0' || folder[0] == '.' ||
      strchr(folder, '/') != NULL || strlen(folder) > NAME_MAX || stat(old, &was) != 0) {
    return 0;
  }
  *slash = '\0';
  if (strncmp(parent, "/media", 6) != 0 && strncmp(parent, "/run/media/", 11) != 0) {
    return 0;
  }
  if (strncmp(parent, "/media", 6) == 0 && parent[6] != '\0' && parent[6] != '/') {
    return 0;
  }
  if ((size_t)snprintf(point, size, "%s/%s", parent, folder) >= size) {
    snprintf(point, size, "%s", old);
    return 0;
  }
  if (strcmp(point, old) == 0) {
    return 0;
  }
  if (lstat(point, &st) != 0) {
    if (errno == ENOENT && mkdir(point, was.st_mode & 07777) == 0) {
      if (chown(point, was.st_uid, was.st_gid) != 0) {
        rmdir(point);
      }
      else {
        return 1;
      }
    }
  }
  else if (S_ISDIR(st.st_mode) && stat(parent, &up) == 0 && st.st_dev == up.st_dev) {
    /* An empty folder that nothing is mounted on can be taken. */
    DIR *dir = opendir(point);
    struct dirent *entry;
    int empty = dir != NULL;
    while (empty && (entry = readdir(dir)) != NULL) {
      empty = strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0;
    }
    if (dir != NULL) {
      closedir(dir);
    }
    if (empty) {
      return 0;
    }
  }
  snprintf(point, size, "%s", old);
  return 0;
}

/* Writes the label of the file system on "device", mounted at "point"; the
 * program's exit status, 0 on success. */
static int WriteLabel(const GWFileSystemTool *tool, const char *device, const char *point,
                      const char *label)
{
  char program[PATH_MAX];
  const char *argv[8];

  if (tool->labelProgram == NULL) {
#if defined(__linux__)
    char buffer[256];
    int file = open(point, O_RDONLY | O_DIRECTORY);
    int status;
    memset(buffer, 0, sizeof(buffer));
    snprintf(buffer, sizeof(buffer), "%s", label);
    status = (file >= 0 && ioctl(file, GWLabelIoctl, buffer) == 0) ? 0 : 1;
    if (file >= 0) {
      close(file);
    }
    return status;
#else
    (void)point;
    return 1;
#endif
  }
  if (!GWFileSystemProgramPath(tool->labelProgram, program, sizeof(program)) ||
      GWLabelCommand(tool, program, device, label, argv, 8) == 0) {
    return 1;
  }
  return Run((char *const *)argv, NULL, 0);
}

/* Tells udev the device changed, so the label links show the new label;
 * a kernel rename writes no device, so nothing else would. */
static void AnnounceChange(const char *device)
{
#if defined(__linux__)
  char program[PATH_MAX];
  if (GWFileSystemProgramPath("udevadm", program, sizeof(program))) {
    char *trigger[] = { program, "trigger", "--action=change", (char *)device, NULL };
    char *settle[] = { program, "settle", "--timeout=5", NULL };
    Run(trigger, NULL, 0);
    Run(settle, NULL, 0);
  }
#else
  (void)device;
#endif
}

/* Unmounts the file system, writes its label and mounts it again with the
 * options it had, in "folder" where NewMountPoint allows; 0 on success. */
static int Relabel(const GWFileSystemTool *tool, GWMount *mount, const char *label,
                   const char *folder)
{
  char point[PATH_MAX];
  int made;
  int written;

#if defined(__FreeBSD__)
  ProviderOfLabel(mount->device, sizeof(mount->device));
#endif
  DropOption(mount->options, "seclabel");
  if (Unmount(mount->point) != 0) {
    return Fail(errno == EBUSY ? "The disk is in use, so it could not be renamed."
                               : "The disk could not be unmounted to rename it.");
  }
  written = WriteLabel(tool, mount->device, mount->point, label);
  made = NewMountPoint(mount->point, written == 0 ? folder : NULL, point, sizeof(point));
  if (Mount(mount, point) == 0) {
    if (strcmp(point, mount->point) != 0) {
      rmdir(mount->point);
    }
  }
  else {
    if (made) {
      rmdir(point);
    }
    if (strcmp(point, mount->point) == 0 || Mount(mount, mount->point) != 0) {
      AnnounceChange(mount->device);
      return Fail(written == 0 ? "The disk was renamed but could not be mounted again."
                               : "The disk could not be renamed or mounted again.");
    }
  }
  AnnounceChange(mount->device);
  return written == 0 ? 0 : Fail("The disk could not be renamed.");
}

int main(int argc, char **argv)
{
  const char *device;
  const char *label;
  const GWFileSystemTool *tool;
  GWMount mount;
  char point[PATH_MAX];
  struct stat st;

  if (argc != 3 && argc != 4) {
    return Fail("usage: gwvolumelabel DEVICE LABEL [FOLDER]");
  }
  device = argv[1];
  label = argv[2];
  /* The device is named directly: a link could be swapped after the
   * check, so it is refused rather than followed. */
  if (strncmp(device, "/dev/", 5) != 0 || strstr(device, "/../") != NULL ||
      lstat(device, &st) != 0 || S_ISLNK(st.st_mode) || !GWIsDiskDevice(device)) {
    return Fail("The device is not a disk.");
  }
  if (!FindMount(st.st_rdev, &mount)) {
    return Fail("The disk is not mounted.");
  }
  tool = GWFileSystemToolFor(mount.type, GWFileSystemThisSystem());
  if (tool == NULL) {
    return Fail("This kind of disk cannot be renamed.");
  }
  if (strcmp(mount.point, "/") == 0) {
    return Fail("The startup disk cannot be renamed.");
  }
  if (!GWLabelIsValid(tool, label)) {
    return Fail("This name cannot be used for this disk.");
  }
  if (tool->labelProgram != NULL &&
      !GWFileSystemProgramPath(tool->labelProgram, point, sizeof(point))) {
    return Fail("The program that renames this kind of disk is not installed.");
  }
  if (!tool->labelOffline) {
    if (WriteLabel(tool, device, mount.point, label) != 0) {
      return Fail("The disk could not be renamed.");
    }
    AnnounceChange(device);
    return 0;
  }
  return Relabel(tool, &mount, label, argc == 4 ? argv[3] : NULL);
}
