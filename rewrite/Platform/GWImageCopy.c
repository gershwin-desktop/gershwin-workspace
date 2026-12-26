/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Written from the read(2), write(2), pread(2), pwrite(2) and stat(2) manuals
 * and the layout of the PC boot record (partition entries at byte 446,
 * signature 55 AA at byte 510). */

#include "GWImageCopy.h"
#include "GWFileSystemTools.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

static void SetError(char *error, size_t length, const char *text)
{
  if (error != NULL && length > 0) {
    snprintf(error, length, "%s", text);
  }
}

int GWImageCheckTarget(const char *path, char *error, size_t errorLength)
{
  struct stat info;

  if (path == NULL || strncmp(path, "/dev/", 5) != 0 || strstr(path, "/..") != NULL) {
    SetError(error, errorLength, "The target is not a device.");
    return 1;
  }
  if (stat(path, &info) != 0) {
    SetError(error, errorLength, "The disk is not there any more.");
    return 1;
  }
#if defined(__linux__)
  if (!S_ISBLK(info.st_mode)) {
#else
  if (!S_ISBLK(info.st_mode) && !S_ISCHR(info.st_mode)) {
#endif
    SetError(error, errorLength, "The target is not a disk device.");
    return 1;
  }
  return 0;
}

/* Writes all of buffer, also when the system takes it in parts. */
static int WriteAll(int fd, const char *buffer, size_t length)
{
  while (length > 0) {
    ssize_t written = write(fd, buffer, length);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      return -1;
    }
    buffer += written;
    length -= (size_t)written;
  }
  return 0;
}

int GWImageCopyData(int image, int device, unsigned long long total, size_t block,
                    GWImageProgress progress, void *context, char *error, size_t errorLength)
{
  char *buffer = malloc(block);
  unsigned long long done = 0;
  int result = GWImageOK;

  if (buffer == NULL) {
    SetError(error, errorLength, "There is not enough memory.");
    return GWImageFailed;
  }
  while (done < total) {
    size_t want = (total - done) < block ? (size_t)(total - done) : block;
    ssize_t got = read(image, buffer, want);
    if (got < 0 && errno == EINTR) {
      continue;
    }
    if (got <= 0) {
      SetError(error, errorLength, "The image could not be read to its end.");
      result = GWImageFailed;
      break;
    }
    if (WriteAll(device, buffer, (size_t)got) != 0) {
      char text[160];
      snprintf(text, sizeof(text), "Writing to the disk failed: %s.", strerror(errno));
      SetError(error, errorLength, text);
      result = GWImageFailed;
      break;
    }
    done += (unsigned long long)got;
    if (progress != NULL && progress(context, GWImagePhaseWrite, done, total) != 0) {
      result = GWImageStopped;
      break;
    }
  }
  free(buffer);
  return result;
}

/* Reads exactly length bytes at offset; -1 for a failed or short read. */
static int ReadAt(int fd, char *buffer, size_t length, unsigned long long offset)
{
  size_t got = 0;

  while (got < length) {
    ssize_t n = pread(fd, buffer + got, length - got, (off_t)(offset + got));
    if (n < 0 && errno == EINTR) {
      continue;
    }
    if (n <= 0) {
      return -1;
    }
    got += (size_t)n;
  }
  return 0;
}

int GWImageVerifyData(int image, int device, unsigned long long total, size_t sample,
                      GWImageProgress progress, void *context, char *error, size_t errorLength)
{
  static const char *const places[3] = { "start", "middle", "end" };
  unsigned long long offsets[3];
  size_t length = (unsigned long long)sample < total ? sample : (size_t)total;
  char *expected = malloc(length > 0 ? length : 1);
  char *actual = malloc(length > 0 ? length : 1);
  int result = GWImageOK;
  int i;

  if (expected == NULL || actual == NULL) {
    free(expected);
    free(actual);
    SetError(error, errorLength, "There is not enough memory.");
    return GWImageFailed;
  }
  offsets[0] = 0;
  offsets[1] = total / 2 > length / 2 ? total / 2 - length / 2 : 0;
  offsets[2] = total - length;
  for (i = 0; i < 3; i++) {
    char text[160];
    if (ReadAt(image, expected, length, offsets[i]) != 0) {
      snprintf(text, sizeof(text), "The image could not be read again at its %s.", places[i]);
      SetError(error, errorLength, text);
      result = GWImageFailed;
      break;
    }
    /* A failed read is a mismatch: nothing is compared past what came. */
    if (ReadAt(device, actual, length, offsets[i]) != 0 || memcmp(expected, actual, length) != 0) {
      snprintf(text, sizeof(text),
               "The disk does not hold the image at its %s; the disk may be defective.", places[i]);
      SetError(error, errorLength, text);
      result = GWImageFailed;
      break;
    }
    if (progress != NULL) {
      progress(context, GWImagePhaseVerify, (unsigned long long)(i + 1), 3);
    }
  }
  free(expected);
  free(actual);
  return result;
}

/* Format Disk */

int GWImagePartitionPath(unsigned systems, const char *disk, char *path, size_t size)
{
  size_t length;
  int n;

  if (disk == NULL || strncmp(disk, "/dev/", 5) != 0 || strstr(disk, "/..") != NULL) {
    return 1;
  }
  length = strlen(disk);
  if (systems & GWFileSystemOnFreeBSD) {
    n = snprintf(path, size, "%ss1", disk);
  }
  else if (systems & GWFileSystemOnOpenBSD) {
    /* The whole disk is written through its "c" node; a disk without an
     * OpenBSD partition shows its first foreign one as "i". */
    if (length > 0 && disk[length - 1] == 'c') {
      length--;
    }
    n = snprintf(path, size, "%.*si", (int)length, disk);
  }
  else {
    /* sdb1, but mmcblk0p1, nvme0n1p1 and loop3p1 after a digit. */
    n = snprintf(path, size, "%s%s1", disk,
                 length > 0 && disk[length - 1] >= '0' && disk[length - 1] <= '9' ? "p" : "");
  }
  return n > 0 && (size_t)n < size ? 0 : 1;
}

/* Writes length bytes of buffer at offset, also when taken in parts. */
static int WriteAt(int fd, const unsigned char *buffer, size_t length, unsigned long long offset)
{
  while (length > 0) {
    ssize_t written = pwrite(fd, buffer, length, (off_t)offset);
    if (written < 0) {
      if (errno == EINTR) {
        continue;
      }
      return -1;
    }
    buffer += written;
    length -= (size_t)written;
    offset += (unsigned long long)written;
  }
  return 0;
}

static void PutLittle32(unsigned char *p, unsigned long value)
{
  p[0] = (unsigned char)(value & 0xff);
  p[1] = (unsigned char)((value >> 8) & 0xff);
  p[2] = (unsigned char)((value >> 16) & 0xff);
  p[3] = (unsigned char)((value >> 24) & 0xff);
}

int GWImagePrepareDisk(int device, unsigned long long size, unsigned sectorSize, int table,
                       char *error, size_t errorLength)
{
  const unsigned long long mib = 1024 * 1024;
  unsigned char *zeros;
  unsigned long long start, count, end;
  int result = 0;

  if (sectorSize < 512 || sectorSize > 65536 || mib % sectorSize != 0) {
    sectorSize = 512;
  }
  if (size < 2 * mib) {
    SetError(error, errorLength, "The disk is too small to be formatted.");
    return 1;
  }
  zeros = calloc(1, (size_t)mib);
  if (zeros == NULL) {
    SetError(error, errorLength, "There is not enough memory.");
    return 1;
  }
  end = size / sectorSize * sectorSize;
  if (WriteAt(device, zeros, (size_t)mib, 0) != 0 ||
      WriteAt(device, zeros, (size_t)mib, end - mib) != 0) {
    SetError(error, errorLength, "The disk could not be written.");
    result = 1;
  }
  else if (table) {
    unsigned char *record = zeros; /* sector 0, cleared above */
    unsigned char *entry = record + 446;
    start = mib / sectorSize;
    count = end / sectorSize - start;
    if (count > 0xffffffffULL) {
      count = 0xffffffffULL;
    }
    /* A disk signature the system can name the partition by. */
    PutLittle32(record + 440, (unsigned long)time(NULL) ^ (unsigned long)getpid());
    /* LBA only: both cylinder-head-sector fields say "beyond reach". */
    entry[1] = 0xfe;
    entry[2] = 0xff;
    entry[3] = 0xff;
    entry[4] = 0x0c; /* FAT32 with LBA */
    entry[5] = 0xfe;
    entry[6] = 0xff;
    entry[7] = 0xff;
    PutLittle32(entry + 8, (unsigned long)start);
    PutLittle32(entry + 12, (unsigned long)count);
    record[510] = 0x55;
    record[511] = 0xaa;
    if (WriteAt(device, record, sectorSize, 0) != 0) {
      SetError(error, errorLength, "The partition table could not be written.");
      result = 1;
    }
  }
  free(zeros);
  return result;
}
