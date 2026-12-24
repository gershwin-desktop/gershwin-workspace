/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pictures of discs, shares and the eject symbol (S-DESK-050,
 * S-DOCK-040): which one a volume or the Dock's last tile wears. */

#import "GWVolumePictures.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-050 the picture of a volume")
  /* A mounted volume is a disk or a disc wherever its files are; only the
   * Network place wears the globe (S-NET-110). */
  PASS(GWVolumePictureName(@"fuse.sshfs", @"user@host:/share") == nil,
       "a share through FUSE wears the hard disk");
  PASS(GWVolumePictureName(@"nfs4", @"host:/export") == nil, "so does a kernel mount of a share");
  PASS(GWVolumePictureName(@"fuse.rclone", @"gdrive:") == nil, "and cloud storage");
  PASS_EQUAL(GWVolumePictureName(@"iso9660", @"host:/image.iso"), @"CD",
             "a disc file system is a disc also on a server");
  PASS_EQUAL(GWVolumePictureName(@"fuse.fuseiso", @"fuseiso"), @"CD",
             "a disc image mounted through FUSE wears the disc");
  PASS_EQUAL(GWVolumePictureName(@"iso9660", @"/dev/sr0"), @"CD", "a disc in a drive does");
  PASS_EQUAL(GWVolumePictureName(@"iso9660", @"/dev/loop3"), @"CD",
             "a loop mounted disc image does by its file system");
  PASS_EQUAL(GWVolumePictureName(@"udf", @"/dev/sdb1"), @"CD", "a UDF disc does");
  PASS_EQUAL(GWVolumePictureName(@"cd9660", @"/dev/cd0"), @"CD", "a disc of a BSD drive does");
  PASS_EQUAL(GWVolumePictureName(@"unknown", @"/dev/scd1"), @"CD",
             "a drive is a drive whatever it holds");
  PASS(GWVolumePictureName(@"ext4", @"/dev/sdb1") == nil, "a disk keeps the theme's picture");
  PASS(GWVolumePictureName(@"ext4", @"/dev/loop0") == nil, "so does an image of a disk");
  PASS(GWVolumePictureName(@"vfat", @"/dev/sdc1") == nil, "and a stick");
  PASS(GWVolumePictureName(@"tmpfs", @"tmpfs") == nil, "and anything else");
  PASS(GWVolumePictureName(@"ext4", @"/dev/cdrom-backup") == nil,
       "a device name that only starts like a drive is none");
  PASS(GWVolumePictureName(nil, nil) == nil, "nothing known is the theme's");
  END_SET("S-DESK-050 the picture of a volume")

  START_SET("S-DESK-016 a plain volume wears the theme's hard disk")
  /* A disk, an image of one or a stick are the same kind of thing, and none
   * has a picture of its own. */
  GWVolumeClassifier *rules = [[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                    user:@"ada"
                                                        labelDirectories:@[]];
  GWMountEntry *loop = [[GWMountEntry alloc] initWithMountPoint:@"/media/ada/Img"
                                                         device:@"/dev/loop0"
                                                 fileSystemType:@"ext4"
                                                        options:@""];
  GWMountEntry *disc = [[GWMountEntry alloc] initWithMountPoint:@"/media/ada/Disc"
                                                         device:@"fuseiso"
                                                 fileSystemType:@"fuse.fuseiso"
                                                        options:@""];
  NSImage *disk = GWThemeHardDiskPicture();
  NSImage *plain = GWVolumePicture([rules volumeFromEntry:loop]);
  PASS(disk != nil && [disk size].width > 0, "the theme has a hard disk");
  PASS(plain != nil && NSEqualSizes([plain size], [disk size]),
       "a loop mounted ext4 image wears it");
  PASS(NSEqualSizes([GWVolumePicture([rules volumeFromEntry:disc]) size],
                    [GWOwnPicture(@"CD") size]) &&
           !NSEqualSizes([GWOwnPicture(@"CD") size], [disk size]),
       "a disc keeps its own");
  PASS(GWVolumePictureForPath(@"/no/such/mount/point") == nil, "a folder is no volume");
  END_SET("S-DESK-016 a plain volume wears the theme's hard disk")

  START_SET("S-NET-110 the Network place")
  PASS(GWPathIsNetworkPlace([GWNetworkFolder defaultPath]), "the Network folder is the place");
  PASS(!GWPathIsNetworkPlace(@"/tmp") && !GWPathIsNetworkPlace(@""), "no other folder is");
  END_SET("S-NET-110 the Network place")

  START_SET("S-DOCK-040 the Trash tile")
  PASS_EQUAL(GWDockTrashPictureName(YES, NO), @"common_RecyclerEmpty", "an empty Trash");
  PASS_EQUAL(GWDockTrashPictureName(NO, NO), @"common_RecyclerFull", "a full Trash");
  PASS_EQUAL(GWDockTrashPictureName(YES, YES), @"Eject", "disks over the Dock make it Eject");
  PASS_EQUAL(GWDockTrashPictureName(NO, YES), @"Eject", "also with something in the Trash");
  END_SET("S-DOCK-040 the Trash tile")

  START_SET("S-DESK-050 the picture files")
  for (NSString *name in @[ @"CD", @"Network", @"Eject" ]) {
    NSImage *image = GWPictureInDirectory(name, @"../../Workspace/Resources");
    PASS(image != nil && [[image representations] count] > 0 && [image size].width > 0,
         "%s loads as an image", [name UTF8String]);
  }
  PASS(GWPictureInDirectory(@"Nothing", @"../../Workspace/Resources") == nil,
       "a missing picture is nil");
  END_SET("S-DESK-050 the picture files")

  [pool release];
  return 0;
}
