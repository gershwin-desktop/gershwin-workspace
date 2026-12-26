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
 *   gwimagewrite --erase NAME -- DEVICE      (Format Disk, S-ISO-505)
 *
 * Output, one line each: "PROGRESS write DONE TOTAL", "PROGRESS verify
 * DONE TOTAL", "ERROR sentence".  Exit status 0 only when the image was
 * written (and verified when asked). */

#include "../Platform/GWFileSystemTools.h"
#include "../Platform/GWImageCopy.h"

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#if defined(__linux__)
#include <linux/blkpg.h>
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

/* S-ISO-202: the device checked again as root and opened for writing, so
 * that no volume of it is mounted; -1 when refused, which is told. */
static int OpenDisk(const char *devicePath, int flags)
{
  char error[256];
  int device;

  if (GWImageCheckTarget(devicePath, error, sizeof(error)) != 0) {
    Fail(error);
    return -1;
  }
#if defined(__linux__)
  /* The kernel refuses an exclusive open while a partition is mounted. */
  flags |= O_EXCL;
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__)
  if (DiskIsMounted(devicePath)) {
    Fail("The disk is in use: a volume on it is still mounted.");
    return -1;
  }
#endif
  device = open(devicePath, flags);
  if (device < 0) {
    Fail(errno == EBUSY ? "The disk is in use: a volume on it is still mounted."
                        : "The disk cannot be opened for writing.");
  }
  return device;
}

/* The size of the disk's sectors, 512 when the system does not say. */
static unsigned SectorSize(int fd)
{
#if defined(__linux__) && defined(BLKSSZGET)
  int size = 0;
  if (ioctl(fd, BLKSSZGET, &size) == 0 && size > 0) {
    return (unsigned)size;
  }
#elif (defined(__FreeBSD__) || defined(__DragonFly__)) && defined(DIOCGSECTORSIZE)
  u_int size = 0;
  if (ioctl(fd, DIOCGSECTORSIZE, &size) == 0 && size > 0) {
    return (unsigned)size;
  }
#elif defined(__OpenBSD__) && defined(DIOCGPDINFO)
  struct disklabel label;
  if (ioctl(fd, DIOCGPDINFO, &label) == 0 && label.d_secsize > 0) {
    return (unsigned)label.d_secsize;
  }
#endif
  (void)fd;
  return 512;
}

/* S-ISO-505: erases the disk and makes one FAT32 file system on it, named
 * name: a new partition table, then the system's own program on the new
 * partition (S-ISO-504).  A disk that cannot hold partitions (a loop
 * device without them) gets the file system on the whole disk.  Progress
 * is told in three steps. */
static int Erase(const char *devicePath, const char *label)
{
  const GWFATFormatter *format = GWFATFormatterFor(GWFileSystemThisSystem());
  const GWFileSystemTool *fat = GWFileSystemToolFor("vfat", GWFileSystemOnLinux);
  char partition[256], program[256], error[256] = "";
  const char *arguments[10];
  char *environment[] = { "PATH=/sbin:/usr/sbin:/bin:/usr/bin", "LC_ALL=C", NULL };
  unsigned long long size;
  int device, table = 1, status = 0, i;
  struct stat info;
  pid_t child;

  /* The application shaped the name (S-ISO-503); it is checked again. */
  if (fat == NULL || !GWLabelIsValid(fat, label)) {
    return Fail("This name cannot be used for a FAT volume.");
  }
  if (format == NULL) {
    return Fail("This system cannot format disks.");
  }
  if (!GWFileSystemProgramPath(format->program, program, sizeof(program))) {
    snprintf(error, sizeof(error), "%s is not installed.", format->program);
    return Fail(error);
  }
  device = OpenDisk(devicePath, O_RDWR | O_CLOEXEC);
  if (device < 0) {
    return 1;
  }
  size = DeviceSize(device);
  Report(NULL, GWImagePhaseWrite, 0, 3);
  if (GWImagePrepareDisk(device, size, SectorSize(device), 1, error, sizeof(error)) != 0 ||
      fsync(device) != 0) {
    return Fail(error[0] != '\0' ? error : "The disk did not take the new partition table.");
  }
#if defined(__linux__) && defined(BLKRRPART)
  /* The kernel reads the new table now; a disk that holds no partitions
   * says EINVAL, and is cleared again for a file system of its own. */
  if (ioctl(device, BLKRRPART, 0) != 0 && errno == EINVAL) {
    table = 0;
    if (GWImagePrepareDisk(device, size, SectorSize(device), 0, error, sizeof(error)) != 0 ||
        fsync(device) != 0) {
      return Fail(error);
    }
  }
  else {
    /* A kernel without the PC table reader drops the old partitions but
     * shows no new one; it is added by hand then, as partition editors do.
     * Where the reader added it already this is refused, which is fine. */
    struct blkpg_partition part;
    struct blkpg_ioctl_arg request;
    unsigned sector = SectorSize(device);
    memset(&part, 0, sizeof(part));
    memset(&request, 0, sizeof(request));
    part.pno = 1;
    part.start = 1024 * 1024;
    part.length = (long long)(size / sector * sector) - part.start;
    request.op = BLKPG_ADD_PARTITION;
    request.datalen = sizeof(part);
    request.data = &part;
    ioctl(device, BLKPG, &request);
  }
#endif
  /* FreeBSD reads the table again when the disk is closed after writing. */
  close(device);
  Report(NULL, GWImagePhaseWrite, 1, 3);
  if (!table) {
    snprintf(partition, sizeof(partition), "%s", devicePath);
  }
  else if (GWImagePartitionPath(GWFileSystemThisSystem(), devicePath, partition,
                                sizeof(partition)) != 0) {
    return Fail("The new partition has no name.");
  }
  /* The system makes the node of the new partition in its own time. */
  for (i = 0; i < 100 &&
              (stat(partition, &info) != 0 || !(S_ISBLK(info.st_mode) || S_ISCHR(info.st_mode)));
       i++) {
    usleep(100000);
  }
  if (i == 100) {
    return Fail("The system did not show the new partition.");
  }
  Report(NULL, GWImagePhaseWrite, 2, 3);
  if (GWFileSystemCommand(program, format->arguments, partition, label, arguments,
                          sizeof(arguments) / sizeof(arguments[0])) == 0) {
    return Fail("The file system cannot be made.");
  }
  fflush(stdout);
  child = fork();
  if (child == 0) {
    /* Its messages go to the application with this helper's own. */
    dup2(STDOUT_FILENO, STDERR_FILENO);
    execve(program, (char *const *)arguments, environment);
    _exit(127);
  }
  if (child < 0) {
    return Fail("The program that makes the file system could not be started.");
  }
  while (waitpid(child, &status, 0) < 0 && errno == EINTR) {
  }
  if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
    snprintf(error, sizeof(error), "%s could not make the file system.", format->program);
    return Fail(error);
  }
  sync();
  Report(NULL, GWImagePhaseWrite, 3, 3);
  return 0;
}

int main(int argc, char **argv)
{
  const char *imagePath, *devicePath;
  int verify = 0, first = 1, image, device, result, flags = O_WRONLY | O_CLOEXEC;
  unsigned long long total, capacity;
  struct stat info;
  struct sigaction action;
  char error[256];

  /* S-ISO-505: gwimagewrite --erase NAME -- DEVICE */
  if (argc == 5 && strcmp(argv[1], "--erase") == 0 && strcmp(argv[3], "--") == 0) {
    return Erase(argv[4], argv[2]);
  }
  if (first < argc && strcmp(argv[first], "--verify") == 0) {
    verify = 1;
    first++;
  }
  if (first < argc && strcmp(argv[first], "--") == 0) {
    first++;
  }
  if (argc - first != 2) {
    return Fail("Usage: gwimagewrite [--verify] -- IMAGE DEVICE, or --erase NAME -- DEVICE");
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
  device = OpenDisk(devicePath, flags);
  if (device < 0) {
    return 1;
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
