/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* GWFileSystemTools.h - the one table of what each file system needs from
 * the system's programs (S-PLAT-611): which program writes its label, with
 * which arguments, how long a label may be and in which characters, and
 * whether the file system must be unmounted for it.  Plain C, shared by
 * gwvolumelabel, which runs the program as root, and by GWVolumes, which
 * offers a rename only where the helper will succeed and shapes the name
 * before it is written.  Written from the e2label(8), fatlabel(8),
 * exfatlabel(8), ntfslabel(8), f2fslabel(8), tunefs(8) and ioctl_fslabel(2)
 * manuals and checked against labels each program wrote to file system
 * images (rewrite/Tests/Platform/t_VolumeLabelDisks.m). */

#ifndef GW_FILE_SYSTEM_TOOLS_H
#define GW_FILE_SYSTEM_TOOLS_H

#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

/* The systems an entry holds on, as bits of the GWSystem values of
 * GWVolumes.h (Linux 0, FreeBSD 1).  Only systems whose labels an
 * unprivileged program can read back (Linux /dev/disk/by-label, FreeBSD
 * GEOM labels) are listed: a rename whose result cannot be shown would look
 * like it failed. */
#define GWFileSystemOnLinux (1u << 0)
#define GWFileSystemOnFreeBSD (1u << 1)
/* Only Format Disk (GWFATFormatterFor) holds on OpenBSD. */
#define GWFileSystemOnOpenBSD (1u << 2)

/* How a label's length is counted. */
#define GWLabelCountsBytes 0 /* bytes of UTF-8 */
#define GWLabelCountsUTF16 1 /* UTF-16 code units: the file system stores UTF-16 */

/* Which characters a label may hold beyond printable text. */
#define GWLabelAnyText 0
/* The FAT rules other systems agree on: ASCII, capitals, none of
 * *?.,;:/\|+=<>[]" (fatlabel refuses those and any byte above 0x7f). */
#define GWLabelFATText 1
/* Letters, digits, "_", "-" and "." only (tunefs -L). */
#define GWLabelPortableText 2

typedef struct GWFileSystemTool {
  /* The file system type as the mount table names it. */
  const char *fsType;
  unsigned systems;
  /* The labelling program, looked up in the system's own directories; NULL
   * for the FS_IOC_SETFSLABEL call on the mount point, which renames a
   * mounted file system without any program. */
  const char *labelProgram;
  /* Its arguments: "@D" is the device, "@L" the label; NULL-terminated. */
  const char *labelArguments[5];
  size_t labelMax;
  int labelCounts;
  int labelText;
  /* The program writes to the device behind the file system's back, so the
   * file system is unmounted first and mounted again afterwards. */
  int labelOffline;
} GWFileSystemTool;

/* clang-format off: one file system per line reads as a table. */
#define GWFileSystemLinux(type, program, a, b, c, max, counts, text, offline)                      \
  {                                                                                                \
    type, GWFileSystemOnLinux, program, { a, b, c, NULL }, max, counts, text, offline              \
  }
#define GWFileSystemFreeBSD(type, program, a, b, c, max, counts, text, offline)                    \
  {                                                                                                \
    type, GWFileSystemOnFreeBSD, program, { a, b, c, NULL }, max, counts, text, offline            \
  }
/* clang-format on */

/* The entry for file systems of type "fsType" on the systems "systems", or
 * NULL when there is none.  Not listed, on purpose: ISO 9660 and UDF (read
 * only), HFS+ (no system here has a program that writes its name), ZFS (a
 * pool's name is how the system finds it, not a label: renaming it means
 * exporting and importing the pool and moves every dataset), FUSE file
 * systems (FreeBSD's exFAT and NTFS: the program serving them owns the
 * device), and everything on OpenBSD and NetBSD (FFS keeps no label, and
 * there is no unprivileged way to read one back). */
static inline const GWFileSystemTool *GWFileSystemToolFor(const char *fsType, unsigned systems)
{
  /* clang-format off */
  static const GWFileSystemTool tools[] = {
    GWFileSystemLinux("ext2", "e2label", "@D", "@L", NULL, 16, GWLabelCountsBytes, GWLabelAnyText, 0),
    GWFileSystemLinux("ext3", "e2label", "@D", "@L", NULL, 16, GWLabelCountsBytes, GWLabelAnyText, 0),
    GWFileSystemLinux("ext4", "e2label", "@D", "@L", NULL, 16, GWLabelCountsBytes, GWLabelAnyText, 0),
    /* fatlabel writes the boot sector and the root directory's label entry,
     * the one other systems show, through the device: offline. */
    GWFileSystemLinux("vfat", "fatlabel", "@D", "@L", NULL, 11, GWLabelCountsBytes, GWLabelFATText, 1),
    GWFileSystemLinux("exfat", "exfatlabel", "@D", "@L", NULL, 11, GWLabelCountsUTF16, GWLabelAnyText, 1),
    /* NTFS takes 128 units, but other systems' own tools stop at 32. */
    GWFileSystemLinux("ntfs3", "ntfslabel", "@D", "@L", NULL, 32, GWLabelCountsUTF16, GWLabelAnyText, 1),
    /* f2fslabel takes 512 characters; the label link's name stops at 255
     * bytes. */
    GWFileSystemLinux("f2fs", "f2fslabel", "@D", "@L", NULL, 255, GWLabelCountsBytes, GWLabelAnyText, 1),
    /* The kernel renames these while mounted; xfs_admin and xfs_io split a
     * label at its spaces, so no program is used. */
    GWFileSystemLinux("btrfs", NULL, NULL, NULL, NULL, 255, GWLabelCountsBytes, GWLabelAnyText, 0),
    GWFileSystemLinux("xfs", NULL, NULL, NULL, NULL, 12, GWLabelCountsBytes, GWLabelAnyText, 0),
    GWFileSystemFreeBSD("msdosfs", "fatlabel", "@D", "@L", NULL, 11, GWLabelCountsBytes, GWLabelFATText, 1),
    GWFileSystemFreeBSD("ext2fs", "e2label", "@D", "@L", NULL, 16, GWLabelCountsBytes, GWLabelAnyText, 1),
    /* MAXVOLLEN is 32 with the terminating zero. */
    GWFileSystemFreeBSD("ufs", "tunefs", "-L", "@L", "@D", 31, GWLabelCountsBytes, GWLabelPortableText, 1),
  };
  /* clang-format on */
  size_t i;

  for (i = 0; fsType != NULL && i < sizeof(tools) / sizeof(tools[0]); i++) {
    if ((tools[i].systems & systems) != 0 && strcmp(tools[i].fsType, fsType) == 0) {
      return &tools[i];
    }
  }
  return NULL;
}

static inline unsigned GWFileSystemThisSystem(void)
{
#if defined(__linux__)
  return GWFileSystemOnLinux;
#elif defined(__FreeBSD__)
  return GWFileSystemOnFreeBSD;
#elif defined(__OpenBSD__)
  return GWFileSystemOnOpenBSD;
#else
  return 0;
#endif
}

/* The length of "label" (UTF-8) as the tool's file system counts it. */
static inline size_t GWLabelLength(const GWFileSystemTool *tool, const char *label)
{
  size_t length = 0;
  const unsigned char *p;

  if (tool->labelCounts == GWLabelCountsBytes) {
    return strlen(label);
  }
  for (p = (const unsigned char *)label; *p != '\0'; p++) {
    /* One unit per character, two for one beyond the BMP (4-byte UTF-8);
     * continuation bytes add nothing. */
    if ((*p & 0xC0) != 0x80) {
      length += (*p >= 0xF0) ? 2 : 1;
    }
  }
  return length;
}

/* Whether the tool's file system takes "label" as it is.  The application
 * shapes a name with GWVolumeLabelForName first, so the helper's refusal is
 * the last line only.  A leading hyphen is refused everywhere: the
 * labelling programs reorder their arguments and would read it as an
 * option. */
static inline int GWLabelIsValid(const GWFileSystemTool *tool, const char *label)
{
  const unsigned char *p;

  if (label == NULL || label[0] == '\0' || label[0] == '-' ||
      GWLabelLength(tool, label) > tool->labelMax) {
    return 0;
  }
  for (p = (const unsigned char *)label; *p != '\0'; p++) {
    if (*p < 0x20 || *p == 0x7f) {
      return 0;
    }
    if (tool->labelText == GWLabelFATText &&
        (*p > 0x7f || (*p >= 'a' && *p <= 'z') || strchr("*?.,;:/\\|+=<>[]\"", *p) != NULL)) {
      return 0;
    }
    if (tool->labelText == GWLabelPortableText &&
        !((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') ||
          *p == '_' || *p == '-' || *p == '.')) {
      return 0;
    }
  }
  return 1;
}

/* Fills argv (room for "size" pointers) with a command: program, its
 * arguments with the device ("@D") and the label ("@L") put in, and a
 * closing NULL.  Answers the number of arguments, 0 when there is no
 * room. */
static inline int GWFileSystemCommand(const char *program, const char *const *arguments,
                                      const char *device, const char *label, const char **argv,
                                      size_t size)
{
  size_t n = 0;
  size_t i;

  if (size < 2) {
    return 0;
  }
  argv[n++] = program;
  for (i = 0; arguments[i] != NULL; i++) {
    if (n + 1 >= size) {
      return 0;
    }
    if (strcmp(arguments[i], "@D") == 0) {
      argv[n++] = device;
    }
    else if (strcmp(arguments[i], "@L") == 0) {
      argv[n++] = label;
    }
    else {
      argv[n++] = arguments[i];
    }
  }
  argv[n] = NULL;
  return (int)n;
}

/* The labelling command of tool; 0 when it has no program. */
static inline int GWLabelCommand(const GWFileSystemTool *tool, const char *program,
                                 const char *device, const char *label, const char **argv,
                                 size_t size)
{
  if (tool->labelProgram == NULL) {
    return 0;
  }
  return GWFileSystemCommand(program, tool->labelArguments, device, label, argv, size);
}

/* Format Disk (S-ISO-504): the program that makes a FAT32 file system on
 * the systems "systems", with its arguments ("@L" the name, "@D" the
 * partition, NULL-terminated); NULL where there is none.  Written from the
 * mkfs.fat(8) and newfs_msdos(8) manuals; the name is taken by the FAT
 * rules of the "vfat" entry above, which are the same everywhere. */
typedef struct GWFATFormatter {
  unsigned systems;
  const char *program;
  const char *arguments[6];
} GWFATFormatter;

static inline const GWFATFormatter *GWFATFormatterFor(unsigned systems)
{
  static const GWFATFormatter formatters[] = {
    { GWFileSystemOnLinux, "mkfs.vfat", { "-F", "32", "-n", "@L", "@D", NULL } },
    { GWFileSystemOnFreeBSD | GWFileSystemOnOpenBSD,
      "newfs_msdos",
      { "-F", "32", "-L", "@L", "@D", NULL } },
  };
  size_t i;

  for (i = 0; i < sizeof(formatters) / sizeof(formatters[0]); i++) {
    if ((formatters[i].systems & systems) != 0) {
      return &formatters[i];
    }
  }
  return NULL;
}

/* Finds "program" in the system's own directories and writes its path into
 * "path".  The helper runs as root, so a program is never looked up through
 * the caller's search path; GWVolumes looks in the same places so that it
 * offers renaming only where it will work. */
static inline int GWFileSystemProgramPath(const char *program, char *path, size_t size)
{
  static const char *const directories[] = { "/sbin", "/usr/sbin", "/usr/local/sbin",
                                             "/bin",  "/usr/bin",  "/usr/local/bin" };
  size_t i;

  for (i = 0; i < sizeof(directories) / sizeof(directories[0]); i++) {
    int n = snprintf(path, size, "%s/%s", directories[i], program);
    if (n > 0 && (size_t)n < size && access(path, X_OK) == 0) {
      return 1;
    }
  }
  return 0;
}

/* Whether "path" is a disk device a file system can be on: a block device
 * on Linux, a character device on FreeBSD (it has no block devices).  Only
 * names under /dev are taken, so the helper cannot be pointed at anything
 * else. */
static inline int GWIsDiskDevice(const char *path)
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

#endif
