/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about the volume label helper that runs as root:
 * Q-A-0323 (programs looked up only in system directories) and Q-A-0324
 * (only disk devices under /dev; Q-A-0326 on FreeBSD).  Q-A-0321 and Q-A-0322 (lengths, which
 * file systems) are in rewrite/Tests/Platform/t_VolumeLabels.m. */

#import "../../Platform/GWFileSystemTools.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <dirent.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

/* The path of some block device in /dev, or nil where there is none. */
static NSString *SomeBlockDevice(void)
{
  DIR *dir = opendir("/dev");
  struct dirent *entry;
  NSString *found = nil;
  while (dir != NULL && found == nil && (entry = readdir(dir)) != NULL) {
    char path[512];
    struct stat st;
    snprintf(path, sizeof(path), "/dev/%s", entry->d_name);
    if (stat(path, &st) == 0 && S_ISBLK(st.st_mode)) {
      found = [NSString stringWithUTF8String:path];
    }
  }
  if (dir != NULL) {
    closedir(dir);
  }
  return found;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0323 volume label helper looks up programs only in system directories")
  NSString *bin = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlabel-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:bin
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *fake = [bin stringByAppendingPathComponent:@"gw-no-such-labeller"];
  [[NSData data] writeToFile:fake atomically:NO];
  chmod([fake fileSystemRepresentation], 0755);
  char *saved = getenv("PATH");
  NSString *oldPath = saved != NULL ? [NSString stringWithUTF8String:saved] : nil;
  setenv("PATH", [bin fileSystemRepresentation], 1);
  char path[PATH_MAX];
  PASS(access([fake fileSystemRepresentation], X_OK) == 0,
       "the program is runnable through the caller's search path")
  PASS(!GWFileSystemProgramPath("gw-no-such-labeller", path, sizeof(path)),
       "but the helper does not find it there")
  PASS(GWFileSystemProgramPath("sh", path, sizeof(path)) && strncmp(path, "/", 1) == 0 &&
           strstr(path, "gwlabel-") == NULL,
       "a program of the system directories is found, by its full path")
  if (oldPath != nil) {
    setenv("PATH", [oldPath fileSystemRepresentation], 1);
  }
  [[NSFileManager defaultManager] removeItemAtPath:bin error:NULL];
  END_SET("Q-A-0323 volume label helper looks up programs only in system directories")

  START_SET("Q-A-0324 volume label helper accepts only disk devices under /dev")
  PASS(!GWIsDiskDevice(NULL), "no name is no device")
  PASS(!GWIsDiskDevice("/etc/passwd"), "a file outside /dev is refused")
  PASS(!GWIsDiskDevice("/dev"), "the device folder itself is refused")
  PASS(!GWIsDiskDevice("/dev/gw-no-such-device"), "a name that does not exist is refused")
#if defined(__linux__)
  PASS(!GWIsDiskDevice("/dev/null"), "a character device is not a disk on Linux")
  NSString *block = SomeBlockDevice();
  if (block == nil) {
    SKIP("this system shows no block device in /dev")
  }
  PASS(GWIsDiskDevice([block fileSystemRepresentation]), "a block device is a disk")
#elif defined(__FreeBSD__)
  /* Q-A-0326: FreeBSD has no block devices. */
  PASS(GWIsDiskDevice("/dev/null"), "a character device node under /dev is a disk device")
#endif
  END_SET("Q-A-0324 volume label helper accepts only disk devices under /dev")

  [pool release];
  return 0;
}
