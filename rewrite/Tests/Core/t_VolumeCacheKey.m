/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0165: the per-volume cache is named by the volume, not by the device number that a
 * removable medium gets anew on every insert. */

#import "CoreTestSupport.h"
#import "GWFolderViewState.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("Q-C-0165 volume cache key");
    NSString *a = [GWFolderViewState cacheFileForVolumeAtMountPoint:@"/media/u/STICK"
                                                     fileSystemType:@"vfat"];
    NSString *b = [GWFolderViewState cacheFileForVolumeAtMountPoint:@"/media/u/STICK"
                                                     fileSystemType:@"vfat"];
    PASS([a isEqualToString:b], "same volume identity gives the same cache file");
    PASS(![a isEqualToString:[GWFolderViewState cacheFileForVolumeAtMountPoint:@"/media/u/OTHER"
                                                                fileSystemType:@"vfat"]],
         "another mount point gives another file");
    PASS(![a isEqualToString:[GWFolderViewState cacheFileForVolumeAtMountPoint:@"/media/u/STICK"
                                                                fileSystemType:@"ext4"]],
         "another file system gives another file");
    PASS([[a lastPathComponent] hasSuffix:@".DS_Store"], "the cache is a store file");
    PASS([[GWFolderViewState cacheFileForPath:NSTemporaryDirectory()]
             isEqualToString:[GWFolderViewState cacheFileForPath:NSTemporaryDirectory()]],
         "a path resolves to a stable file");
    END_SET("Q-C-0165 volume cache key");
  }
  return 0;
}
