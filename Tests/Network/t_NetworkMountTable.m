/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_NetworkMountTable.m - the network volumes read /proc/mounts with a
 * parser of their own that split its lines at spaces, so they found
 * nothing on the BSDs, which have no /proc/mounts, and missed every mount
 * point with a space in its name: the table writes a space as \040, and
 * "SFTP Server" is the name an SFTP volume gets by default. They now read
 * the mount table GWVolumeID reads for the desktop and the sidebar
 * (getmntent on Linux, getmntinfo on the BSDs). */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "Network/NetworkVolumeManager.h"
#import "FileViewer/GWVolumeID.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *fixture = [[[NSString stringWithUTF8String: __FILE__]
    stringByDeletingLastPathComponent]
    stringByAppendingPathComponent: @"fixture_mounts_sshfs.txt"];
  NSArray *mounts = [GWVolumeID mountedFilesystemsFromTable: fixture];
  NSString *found;
  NSDictionary *entry;

  START_SET("network volumes in the mount table")

  found = [NetworkVolumeManager sshfsMountPointForHost: @"host.local"
                                              username: @"tester"
                                              inMounts: mounts];
  PASS_EQUAL(found, @"/Volumes/SFTP Server",
             "an sshfs mount point with a space in its name is found");

  found = [NetworkVolumeManager sshfsMountPointForHost: @"elsewhere.local"
                                              username: @"tester"
                                              inMounts: mounts];
  PASS(found == nil, "a host that is not mounted has no mount point");

  entry = [GWVolumeID mountEntryAtPath: @"/Volumes/SFTP Server" inMounts: mounts];
  PASS_EQUAL([entry objectForKey: @"source"], @"tester@host.local:/home/tester",
             "the entry of a mount point is found by its path");
  PASS([GWVolumeID mountEntryAtPath: @"/Volumes" inMounts: mounts] == nil,
       "a directory that is not a mount point has no entry");

  PASS([GWVolumeID isFUSEFilesystemType: @"fuse.sshfs" subtype: @"sshfs"]
         && [GWVolumeID isFUSEFilesystemType: @"fusefs.sshfs" subtype: @"sshfs"],
       "sshfs is recognized as Linux and FreeBSD name it");
  PASS([GWVolumeID isFUSEFilesystemType: @"fuse.fuseiso" subtype: @"sshfs"] == NO
         && [GWVolumeID isFUSEFilesystemType: @"ext4" subtype: nil] == NO
         && [GWVolumeID isFUSEFilesystemType: @"fuseblk" subtype: nil] == NO,
       "other file systems, and FUSE without a named subtype, are not taken for it");
  PASS([GWVolumeID isFUSEFilesystemType: @"fuse.fuseiso" subtype: nil],
       "any named FUSE file system matches when no subtype is asked for");

  END_SET("network volumes in the mount table")

  [pool release];
  return 0;
}
