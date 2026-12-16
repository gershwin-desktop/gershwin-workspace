/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Written from the read(2), write(2), pread(2) and stat(2) manuals. */

#include "GWImageCopy.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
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
