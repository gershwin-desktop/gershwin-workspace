/*
 * GWVolumeLabelTool.h - which program gives a file system its label.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * Shared by volume-label-helper, which runs the program as root, and by
 * Workspace, which offers renaming a disk only where the helper will
 * succeed. Plain C, so the helper needs no Foundation.
 */

#ifndef GW_VOLUME_LABEL_TOOL_H
#define GW_VOLUME_LABEL_TOOL_H

#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#if defined(__linux__) || defined(__FreeBSD__)
#include <unistd.h>
#endif

typedef struct GWVolumeLabelTool {
  /* The file system type as the mount table names it. */
  const char *fsType;
  /* The labeling program, found in GWVolumeLabelToolDirectories. */
  const char *program;
  /* Words between the program and the device; NULL-terminated. */
  const char *verbs[3];
  /* The longest label the file system stores; longer ones are refused
   * rather than cut, so the name shown is the name written. */
  size_t maxLength;
  /* maxLength counts UTF-16 code units (the file system stores the label
   * in UTF-16) instead of UTF-8 bytes. */
  int countsUTF16;
} GWVolumeLabelTool;

/* The tool for file systems of type "fsType", or NULL when this system has
 * none. Only file systems whose label can also be read back without
 * privileges are listed (Linux /dev/disk/by-label, FreeBSD GEOM labels):
 * renaming a disk whose new name could not be shown would look like it
 * failed. OpenBSD and Windows therefore have none. */
static inline const GWVolumeLabelTool *GWVolumeLabelToolForFilesystem(const char *fsType)
{
  static const GWVolumeLabelTool tools[] = {
#if defined(__linux__)
    { "ext2", "e2label", { NULL }, 16, 0 },
    { "ext3", "e2label", { NULL }, 16, 0 },
    { "ext4", "e2label", { NULL }, 16, 0 },
    { "vfat", "fatlabel", { NULL }, 11, 0 },
    { "exfat", "exfatlabel", { NULL }, 11, 1 },
    { "ntfs", "ntfslabel", { NULL }, 128, 1 },
    { "ntfs3", "ntfslabel", { NULL }, 128, 1 },
    { "btrfs", "btrfs", { "filesystem", "label", NULL }, 255, 0 },
#elif defined(__FreeBSD__)
    { "ext2fs", "e2label", { NULL }, 16, 0 },
    { "msdosfs", "fatlabel", { NULL }, 11, 0 },
#endif
    { NULL, NULL, { NULL }, 0, 0 }
  };
  size_t i;

  if (fsType == NULL) {
    return NULL;
  }
  for (i = 0; tools[i].fsType != NULL; i++) {
    if (strcmp(tools[i].fsType, fsType) == 0) {
      return &tools[i];
    }
  }
  return NULL;
}

/* Whether "label" (UTF-8) is short enough for the tool's file system. */
static inline int GWVolumeLabelFits(const GWVolumeLabelTool *tool, const char *label)
{
  size_t length = 0;
  const unsigned char *p;

  if (tool->countsUTF16 == 0) {
    return strlen(label) <= tool->maxLength;
  }
  for (p = (const unsigned char *)label; *p != '\0'; p++) {
    /* One unit per character, two for one beyond the BMP (4-byte UTF-8);
     * continuation bytes add nothing. */
    if ((*p & 0xC0) != 0x80) {
      length += (*p >= 0xF0) ? 2 : 1;
    }
  }
  return length <= tool->maxLength;
}

/* Whether "path" is a disk device a file system can be on: a block device
 * on Linux, a character device on FreeBSD (it has no block devices). Only
 * names under /dev are taken, so the helper cannot be pointed at anything
 * else. */
static inline int GWVolumeLabelIsDiskDevice(const char *path)
{
  struct stat st;

  if (path == NULL || strncmp(path, "/dev/", 5) != 0 || stat(path, &st) != 0) {
    return 0;
  }
#if defined(__linux__)
  return S_ISBLK(st.st_mode);
#elif defined(__FreeBSD__)
  return S_ISCHR(st.st_mode);
#else
  return 0;
#endif
}

/* Finds the tool's program and writes its path into "path". The helper
 * runs as root, so the program is looked up in the system's own
 * directories, never through the caller's PATH; Workspace looks in the
 * same places so that it offers renaming only where it will work. */
static inline int GWVolumeLabelToolPath(const GWVolumeLabelTool *tool, char *path, size_t size)
{
#if defined(__linux__) || defined(__FreeBSD__)
  static const char *const directories[] = { "/sbin", "/usr/sbin", "/usr/local/sbin",
                                             "/bin",  "/usr/bin",  "/usr/local/bin",
                                             NULL };
  size_t i;

  for (i = 0; directories[i] != NULL; i++) {
    int n = snprintf(path, size, "%s/%s", directories[i], tool->program);

    if (n > 0 && (size_t)n < size && access(path, X_OK) == 0) {
      return 1;
    }
  }
#else
  (void)tool;
  (void)path;
  (void)size;
#endif
  return 0;
}

#endif
