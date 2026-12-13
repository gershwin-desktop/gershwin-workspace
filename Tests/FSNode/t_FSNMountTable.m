/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNMountTable - a disk image mounted through FUSE is a disk image, not
 * a network share.  Every FUSE mount was taken for a network share, so an
 * ISO that fuseiso had mounted before Workspace started came up on the
 * desktop with the network globe instead of the disc icon. */

#import "FSNMountTable.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *mounts = @"/dev/sda1 / ext4 rw,relatime 0 0\n"
                     @"fuseiso /Volumes/disc fuse.fuseiso rw,nosuid,nodev 0 0\n"
                     @"user@host:/ /Volumes/SFTP\\040Server fuse.sshfs rw 0 0\n"
                     @"darling-dmg /Volumes/Installer fuse.darling-dmg ro 0 0\n"
                     @"/dev/fuse /Volumes/Plain fuse rw 0 0\n"
                     @"proc /proc proc rw 0 0\n";

  {
    NSArray *entries = FSNMountEntriesInTable(mounts);
    NSDictionary *sftp = [entries objectAtIndex:2];

    PASS([entries count] == 6, "every line of the table is an entry");
    PASS_EQUAL([sftp objectForKey:@"mountPoint"], @"/Volumes/SFTP Server",
               "an entry's mount point has its escaped space back");
    PASS_EQUAL([sftp objectForKey:@"source"], @"user@host:/", "and its source");
    PASS_EQUAL([sftp objectForKey:@"fsType"], @"fuse.sshfs", "and its type");
    PASS([FSNMountEntriesInTable(nil) count] == 0, "no table has no entries");
  }

  PASS_EQUAL(FSNFUSESubtypeOfMountPoint(@"/Volumes/disc", mounts), @"fuseiso",
             "a fuseiso mount names its helper");
  PASS_EQUAL(FSNFUSESubtypeOfMountPoint(@"/Volumes/SFTP Server", mounts), @"sshfs",
             "an escaped space in the mount point is read as a space");
  PASS_EQUAL(FSNFUSESubtypeOfMountPoint(@"/Volumes/Plain", mounts), @"",
             "a FUSE mount without a subtype is still FUSE");
  PASS(FSNFUSESubtypeOfMountPoint(@"/", mounts) == nil, "a disk is not FUSE");
  PASS(FSNFUSESubtypeOfMountPoint(@"/Volumes/none", mounts) == nil,
       "a path that is not mounted is not FUSE");

  PASS(FSNIsDiskImageFUSESubtype(@"fuseiso"), "fuseiso mounts disk images");
  PASS(FSNIsDiskImageFUSESubtype(@"darling-dmg"), "darling-dmg mounts disk images");
  PASS(FSNIsDiskImageFUSESubtype(@"apfs-fuse"), "apfs-fuse mounts disk images");
  PASS(FSNIsDiskImageFUSESubtype(@"sshfs") == NO, "sshfs is a network share");
  PASS(FSNIsDiskImageFUSESubtype(@"squashfuse"), "squashfuse mounts disk images");
  PASS(FSNIsDiskImageFUSESubtype(nil) == NO, "no subtype is no disk image");

  PASS(FSNIsNetworkFUSEMount(@"/Volumes/SFTP Server", mounts), "an sshfs mount is a network share");
  PASS(FSNIsNetworkFUSEMount(@"/Volumes/disc", mounts) == NO,
       "a fuseiso mount is no network share");
  PASS(FSNIsNetworkFUSEMount(@"/Volumes/Plain", mounts) == NO,
       "a FUSE mount that names no program is not taken for a network share");
  PASS(FSNIsNetworkFUSEMount(@"/", mounts) == NO, "a disk is no network share");

  /* NextBSD's diskarbitrationd mounts USB sticks and other disks under
   * /Volumes, where Workspace took every mount for a disc image and gave
   * a FAT stick the disc icon. */
  PASS_EQUAL(FSNMountSourceOfMountPoint(@"/Volumes/disc", mounts), @"fuseiso",
             "a mount point's source comes from the table");
  PASS(FSNMountSourceOfMountPoint(@"/Volumes/none", mounts) == nil,
       "a path that is not mounted has no source");
  PASS(FSNIsDiskDeviceSource(@"/dev/da0s1"), "a USB stick partition is a disk");
  PASS(FSNIsDiskDeviceSource(@"/dev/sdb1"), "a Linux disk partition is a disk");
  PASS(FSNIsDiskDeviceSource(@"/dev/mmcsd0s1"), "an SD card is a disk");
#if defined(__linux__)
  PASS(FSNIsDiskDeviceSource(@"/dev/loop3") == NO, "a loop device holds an image");
  PASS(FSNIsDiskDeviceSource(@"/dev/md0"), "Linux software RAID is a disk");
#else
  PASS(FSNIsDiskDeviceSource(@"/dev/md0") == NO, "a memory disk holds an image");
  PASS(FSNIsDiskDeviceSource(@"/dev/md12.uzip") == NO, "so does a compressed one");
  PASS(FSNIsDiskDeviceSource(@"/dev/vnd0a") == NO, "a vnode disk holds an image");
#endif
  PASS(FSNIsDiskDeviceSource(@"/dev/fuse") == NO, "FUSE is no disk");
  PASS(FSNIsDiskDeviceSource(@"fuseiso") == NO, "a source outside /dev is no disk");
  PASS(FSNIsDiskDeviceSource(nil) == NO, "no source is no disk");

  [arp release];
  return 0;
}
