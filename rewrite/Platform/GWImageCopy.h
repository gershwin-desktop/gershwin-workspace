/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The core of the image writer (Network.md part 2), in plain C so the
 * helper that runs it as root links nothing but the C library (S-ISO-201).
 * The application's tests run it on regular files; only the helper ever
 * gives it a device. */

#ifndef GW_IMAGE_COPY_H
#define GW_IMAGE_COPY_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

enum { GWImageOK = 0, GWImageFailed = 1, GWImageStopped = 2 };
enum { GWImagePhaseWrite = 0, GWImagePhaseVerify = 1 };

/* Told after every block; a nonzero answer stops the copy. */
typedef int (*GWImageProgress)(void *context, int phase, unsigned long long done,
                               unsigned long long total);

/* S-ISO-202: 0 when path may be written as a disk: under /dev and a disk
 * device (a block device on Linux, a block or character device on the
 * BSDs).  Never opens it.  Otherwise 1 and the reason in error. */
int GWImageCheckTarget(const char *path, char *error, size_t errorLength);

/* Copies total bytes of image to device in blocks of block bytes. */
int GWImageCopyData(int image, int device, unsigned long long total, size_t block,
                    GWImageProgress progress, void *context, char *error, size_t errorLength);

/* S-ISO-401: compares three samples of sample bytes (start, middle, end).
 * A failed or short read is a mismatch.  Cannot be stopped. */
int GWImageVerifyData(int image, int device, unsigned long long total, size_t sample,
                      GWImageProgress progress, void *context, char *error, size_t errorLength);

/* Format Disk (S-ISO-504): the node of the first partition of disk on the
 * system "systems" (a GWFileSystemOn bit of GWFileSystemTools.h):
 * "/dev/sdb1", "/dev/mmcblk0p1", "/dev/da0s1", "/dev/rsd1i"; 1 for no disk
 * under /dev. */
int GWImagePartitionPath(unsigned systems, const char *disk, char *path, size_t size);

/* S-ISO-505: clears the first and the last MiB of the disk (old partition
 * tables, file system signatures, a backup table at the end) and, with
 * table, writes a boot record with one FAT32 (LBA) partition from 1 MiB to
 * the end.  The disk must be at least 2 MiB. */
int GWImagePrepareDisk(int device, unsigned long long size, unsigned sectorSize, int table,
                       char *error, size_t errorLength);

#ifdef __cplusplus
}
#endif

#endif
