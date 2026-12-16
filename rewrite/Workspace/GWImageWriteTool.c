/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* gwimagewrite: writes a disk image to a disk, run as root through
 * "sudo -A" by WorkspaceNext (S-ISO-201 to S-ISO-204, S-ISO-401).  Plain C,
 * linked to the C library only, so sudo clearing the library path does not
 * matter.  Written from the open(2), ioctl(2), fsync(2), sigaction(2) and
 * the block device manuals of each system.
 *
 *   gwimagewrite [--verify] -- IMAGE DEVICE
 *
 * Output, one line each: "PROGRESS write DONE TOTAL", "PROGRESS verify
 * DONE TOTAL", "ERROR sentence".  Exit status 0 only when the image was
 * written (and verified when asked). */

#include "../Platform/GWImageCopy.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#if defined(__linux__)
#include <linux/fs.h>
#elif defined(__FreeBSD__) || defined(__DragonFly__)
#include <sys/disk.h>
#elif defined(__OpenBSD__) || defined(__NetBSD__)
#include <sys/disklabel.h>
#include <sys/dkio.h>
#endif
#if defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__)
#include <sys/mount.h>
#include <sys/param.h>
#endif

#ifndef O_CLOEXEC
#define O_CLOEXEC 0
#endif

static const size_t BlockSize = 4 * 1024 * 1024;
static const size_t SampleSize = 4 * 1024 * 1024;
static volatile sig_atomic_t stopRequested = 0;

static void RequestStop(int signal)
{
  (void)signal;
  stopRequested = 1;
}

static int Fail(const char *message)
{
  printf("ERROR %s\n", message);
  fflush(stdout);
  return 1;
}

static int Report(void *context, int phase, unsigned long long done, unsigned long long total)
{
  (void)context;
  printf("PROGRESS %s %llu %llu\n", phase == GWImagePhaseVerify ? "verify" : "write", done, total);
  fflush(stdout);
  /* S-ISO-402: verification is never stopped halfway. */
  return phase == GWImagePhaseWrite && stopRequested;
}

/* The size of the disk, 0 when the system does not say. */
static unsigned long long DeviceSize(int fd)
{
  unsigned long long size = 0;
  off_t end;
#if defined(__linux__) && defined(BLKGETSIZE64)
  if (ioctl(fd, BLKGETSIZE64, &size) == 0) {
    return size;
  }
#elif (defined(__FreeBSD__) || defined(__DragonFly__)) && defined(DIOCGMEDIASIZE)
  off_t media = 0;
  if (ioctl(fd, DIOCGMEDIASIZE, &media) == 0) {
    return (unsigned long long)media;
  }
#elif defined(__OpenBSD__) && defined(DIOCGPDINFO)
  struct disklabel label;
  if (ioctl(fd, DIOCGPDINFO, &label) == 0) {
    return (unsigned long long)DL_GETDSIZE(&label) * label.d_secsize;
  }
#endif
  end = lseek(fd, 0, SEEK_END);
  if (end > 0) {
    size = (unsigned long long)end;
  }
  lseek(fd, 0, SEEK_SET);
  return size;
}

#if defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__)
/* The BSDs have no exclusive open of a disk that refuses while one of its
 * partitions is mounted, so the mount table is asked: a mounted file
 * system whose device is the disk or one of its partitions means the disk
 * is in use.  OpenBSD names the raw disk "rsd1c" and its partitions
 * "sd1a", so the leading r and the partition letter are left out. */
static int DiskIsMounted(const char *devicePath)
{
  char disk[MAXPATHLEN];
  const char *name = strrchr(devicePath, '/') ? strrchr(devicePath, '/') + 1 : devicePath;
  struct statfs *mounts;
  size_t length;
  int count, i;

#if defined(__OpenBSD__)
  if (name[0] == 'r') {
    name++;
  }
#endif
  snprintf(disk, sizeof(disk), "/dev/%s", name);
  length = strlen(disk);
#if defined(__OpenBSD__)
  if (length > 5 && disk[length - 1] >= 'a' && disk[length - 1] <= 'p') {
    disk[--length] = '\0';
  }
#endif
  count = getmntinfo(&mounts, MNT_NOWAIT);
  for (i = 0; i < count; i++) {
    if (strncmp(mounts[i].f_mntfromname, disk, length) == 0) {
      return 1;
    }
  }
  return 0;
}
#endif

int main(int argc, char **argv)
{
  const char *imagePath, *devicePath;
  int verify = 0, first = 1, image, device, result, flags = O_WRONLY | O_CLOEXEC;
  unsigned long long total, capacity;
  struct stat info;
  struct sigaction action;
  char error[256];

  if (first < argc && strcmp(argv[first], "--verify") == 0) {
    verify = 1;
    first++;
  }
  if (first < argc && strcmp(argv[first], "--") == 0) {
    first++;
  }
  if (argc - first != 2) {
    return Fail("Usage: gwimagewrite [--verify] -- IMAGE DEVICE");
  }
  imagePath = argv[first];
  devicePath = argv[first + 1];

  memset(&action, 0, sizeof(action));
  action.sa_handler = RequestStop;
  sigaction(SIGTERM, &action, NULL);
  sigaction(SIGINT, &action, NULL);
  sigaction(SIGHUP, &action, NULL);

  /* S-ISO-202: checked again as root. */
  image = open(imagePath, O_RDONLY | O_CLOEXEC);
  if (image < 0 || fstat(image, &info) != 0 || !S_ISREG(info.st_mode) || info.st_size <= 0) {
    return Fail("The image is not a readable file.");
  }
  total = (unsigned long long)info.st_size;
  if (GWImageCheckTarget(devicePath, error, sizeof(error)) != 0) {
    return Fail(error);
  }
#if defined(__linux__)
  /* The kernel refuses an exclusive open while a partition is mounted. */
  flags |= O_EXCL;
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__)
  if (DiskIsMounted(devicePath)) {
    return Fail("The disk is in use: a volume on it is still mounted.");
  }
#endif
  device = open(devicePath, flags);
  if (device < 0) {
    return Fail(errno == EBUSY ? "The disk is in use: a volume on it is still mounted."
                               : "The disk cannot be opened for writing.");
  }
  capacity = DeviceSize(device);
  if (capacity > 0 && total > capacity) {
    return Fail("The image is larger than the disk.");
  }

  result = GWImageCopyData(image, device, total, BlockSize, Report, NULL, error, sizeof(error));
  if (result == GWImageStopped) {
    return Fail("The write was stopped.");
  }
  if (result != GWImageOK) {
    return Fail(error);
  }
  if (fsync(device) != 0) {
    return Fail("The disk did not take all the data.");
  }
#if defined(__linux__) && defined(BLKFLSBUF)
  /* Verification must read the disk, not what is still in memory. */
  ioctl(device, BLKFLSBUF, 0);
#endif
  if (verify) {
    int reader = open(devicePath, O_RDONLY | O_CLOEXEC);
    if (reader < 0) {
      return Fail("The disk cannot be read back for verification.");
    }
    result =
        GWImageVerifyData(image, reader, total, SampleSize, Report, NULL, error, sizeof(error));
    close(reader);
    if (result != GWImageOK) {
      return Fail(error);
    }
  }
#if defined(__linux__) && defined(BLKRRPART)
  /* S-ISO-204: the system reads the new partition table and mounts the
   * new volumes by itself. */
  ioctl(device, BLKRRPART, 0);
#endif
  close(device);
  close(image);
  return 0;
}
