/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A disk goes by its file system label. These cover what needs no disk:
 * which program writes the label of which file system, how long a label
 * may be, how the label directory's entry names are read, and finding a
 * device's label in a label directory built for the test. */

#import <Foundation/Foundation.h>
#include <unistd.h>

#import "Testing.h"

#include "GWVolumeNaming.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  GWVolumeNaming *naming;

  PASS(GWVolumeLabelToolForFilesystem(NULL) == NULL, "no file system type, no program");
  PASS(GWVolumeLabelToolForFilesystem("xfs") == NULL,
       "a file system without a program is not renamed");
  PASS(GWVolumeLabelToolForFilesystem("tmpfs") == NULL, "a file system in memory has no label");

#if defined(__linux__)
  {
    const GWVolumeLabelTool *ext4 = GWVolumeLabelToolForFilesystem("ext4");
    const GWVolumeLabelTool *vfat = GWVolumeLabelToolForFilesystem("vfat");
    const GWVolumeLabelTool *exfat = GWVolumeLabelToolForFilesystem("exfat");
    const GWVolumeLabelTool *btrfs = GWVolumeLabelToolForFilesystem("btrfs");

    PASS(ext4 != NULL && strcmp(ext4->program, "e2label") == 0, "ext4 is labeled by e2label");
    PASS(strcmp(GWVolumeLabelToolForFilesystem("ext2")->program, "e2label") == 0, "so is ext2");
    PASS(vfat != NULL && strcmp(vfat->program, "fatlabel") == 0, "vfat is labeled by fatlabel");
    PASS(exfat != NULL && strcmp(exfat->program, "exfatlabel") == 0,
         "exfat is labeled by exfatlabel");
    PASS(strcmp(GWVolumeLabelToolForFilesystem("ntfs3")->program, "ntfslabel") == 0,
         "the ntfs3 driver's disks are labeled by ntfslabel");
    PASS(btrfs != NULL && strcmp(btrfs->program, "btrfs") == 0 &&
             strcmp(btrfs->verbs[0], "filesystem") == 0 && strcmp(btrfs->verbs[1], "label") == 0 &&
             btrfs->verbs[2] == NULL,
         "btrfs is labeled by btrfs filesystem label");
    PASS(GWVolumeLabelToolForFilesystem("msdosfs") == NULL, "msdosfs is the BSDs' name for FAT");

    PASS(GWVolumeLabelFits(ext4, "sixteen bytes ok") == 1, "16 bytes fit an ext4 label");
    PASS(GWVolumeLabelFits(ext4, "seventeen bytes x") == 0, "17 bytes do not");
    PASS(GWVolumeLabelFits(
             ext4, "\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4x") == 0,
         "ext4 counts bytes, not characters");
    PASS(GWVolumeLabelFits(vfat, "ELEVEN CHAR") == 1, "11 bytes fit a FAT label");
    PASS(GWVolumeLabelFits(vfat, "TWELVE CHARS") == 0, "12 bytes do not");
    PASS(GWVolumeLabelFits(exfat, "\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4\xC3\xA4"
                                  "\xC3\xA4\xC3\xA4\xC3\xA4") == 1,
         "exfat counts UTF-16 units: 11 umlauts fit");
    PASS(GWVolumeLabelFits(exfat, "ten chars!\xF0\x9F\x98\x80") == 0,
         "a character beyond the BMP takes two units");
  }
#endif

  PASS(GWVolumeLabelIsDiskDevice(NULL) == 0, "no device");
  PASS(GWVolumeLabelIsDiskDevice("/tmp") == 0, "a folder is not a disk");
#if defined(__linux__)
  PASS(GWVolumeLabelIsDiskDevice("/dev/null") == 0, "a character device is not a disk on Linux");
#endif

  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"My\\x20Disk"], @"My Disk",
             "udev writes a space as \\x20");
  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"a\\x2fb"], @"a/b",
             "and a slash as \\x2f");
  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"\\xC3\\xA4"], @"ä",
             "escaped bytes are read as UTF-8");
  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"USB"], @"USB",
             "a name without escapes stays");
  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"bad\\xZZ"], @"bad\\xZZ",
             "a backslash without two hex digits stays");
  PASS_EQUAL([GWVolumeNaming labelFromDirectoryEntryName:@"x\\xff"], @"x\\xff",
             "bytes that are not UTF-8 leave the name as the system shows it");

  /* A label directory of the test's own: an entry leading to /dev/null
     names the label of that device. */
  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"by-label-%d", getpid()]];
  [fm removeItemAtPath:dir error:NULL];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  /* Made by hand: GNUstep's path methods take a backslash for a separator. */
  symlink("/dev/null", [[NSString stringWithFormat:@"%@/Fake\\x20Label", dir] UTF8String]);
  naming = [[GWVolumeNaming alloc] initWithLabelDirectories:[NSArray arrayWithObject:dir]];

  PASS_EQUAL([naming labelOfDevice:@"/dev/null"], @"Fake Label",
             "the entry leading to the device names its label");
  PASS([naming labelOfDevice:@"/dev/zero"] == nil, "a device without an entry has no label");
  PASS([naming labelOfDevice:@"/tmp"] == nil, "a folder is no device");
  PASS([naming labelOfDevice:nil] == nil, "no device, no label");
  PASS([naming nameOfVolumeAtPath:@"/no/such/mount/point"] == nil,
       "a path nothing is mounted on has no volume name");
  PASS([naming nameOfVolumeAtPath:@"/proc"] == nil,
       "a file system not on a device has no volume name");
  PASS([naming canRenameVolumeAtPath:@"/no/such/mount/point"] == NO,
       "a path nothing is mounted on cannot be renamed");
  PASS([naming canRenameVolumeAtPath:@"/proc"] == NO, "nor can a file system not on a disk");
  {
    NSString *message = nil;

    PASS([naming renameVolumeAtPath:@"/proc" toName:@"x" error:&message] == NO && message != nil,
         "renaming what cannot be renamed says why");
  }

  [naming release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
