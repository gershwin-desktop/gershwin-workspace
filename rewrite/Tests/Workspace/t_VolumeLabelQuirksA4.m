/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-A-0322: renaming is offered only for file systems whose label can be
 * read back without privileges.  Q-A-0326 (the rewrite's counterpart in
 * the device checks): character device nodes are disks on the BSDs. */

#import "GWVolumeLabelTool.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0322 renaming only where the label reads back")
  /* None of these keeps a label that an unprivileged program can read back
   * on any of the three systems, or has no labelling program. */
  const char *never[] = { "tmpfs", "nfs4", "cifs", "zfs", "xfs", "iso9660", "fuse.sshfs", "" };
  for (size_t i = 0; i < sizeof(never) / sizeof(never[0]); i++) {
    PASS(GWVolumeLabelToolForFilesystem(never[i]) == NULL, "no tool for \"%s\"", never[i]);
  }
  PASS(GWVolumeLabelToolForFilesystem(NULL) == NULL, "no type, no tool");
#if defined(__linux__)
  PASS(GWVolumeLabelToolForFilesystem("ext4") != NULL &&
           GWVolumeLabelToolForFilesystem("vfat") != NULL &&
           GWVolumeLabelToolForFilesystem("exfat") != NULL,
       "Linux offers the file systems that /dev/disk/by-label shows");
#elif defined(__FreeBSD__)
  PASS(GWVolumeLabelToolForFilesystem("msdosfs") != NULL &&
           GWVolumeLabelToolForFilesystem("ext4") == NULL,
       "FreeBSD offers the file systems its GEOM labels show");
#else
  PASS(GWVolumeLabelToolForFilesystem("ext4") == NULL &&
           GWVolumeLabelToolForFilesystem("msdos") == NULL &&
           GWVolumeLabelToolForFilesystem("vfat") == NULL,
       "this system has no label it can read back, so it offers no renaming");
#endif
  END_SET("Q-A-0322 renaming only where the label reads back")

#if defined(__FreeBSD__)
  START_SET("Q-A-0326 a disk is a character device on FreeBSD")
  PASS(GWVolumeLabelIsDiskDevice("/dev/null"),
       "a character device node under /dev is accepted as a disk device")
  END_SET("Q-A-0326 a disk is a character device on FreeBSD")
#endif

  [pool release];
  return 0;
}
