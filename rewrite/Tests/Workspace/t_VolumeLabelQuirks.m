/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about the volume label helper that runs as root:
 * Q-A-0321 (length counted in UTF-16 units), Q-A-0323 (programs looked up
 * only in system directories) and Q-A-0324 (only disk devices under /dev). */

#import "GWVolumeLabelTool.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <GWPlatform/GWVolumes.h>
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

  START_SET("Q-A-0321 volume label length counted in UTF-16 units")
  const GWVolumeLabelTool *exfat = GWVolumeLabelToolForFilesystem("exfat");
  const GWVolumeLabelTool *vfat = GWVolumeLabelToolForFilesystem("vfat");
#if defined(__linux__)
  PASS(exfat != NULL && exfat->countsUTF16, "exFAT stores its label in UTF-16")
  /* Five characters beyond the BMP are ten units; with one more they are 11. */
  PASS(GWVolumeLabelFits(exfat, "\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80"
                                "\xF0\x9F\x98\x80z"),
       "five emoji and a letter are 11 units and fit, though they are 21 bytes")
  PASS(!GWVolumeLabelFits(exfat, "\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80"
                                 "\xF0\x9F\x98\x80\xF0\x9F\x98\x80"),
       "six emoji are 12 units and do not")
  PASS(GWVolumeLabelFits(exfat, "\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9\xC3\xA9"
                                "\xC3\xA9\xC3\xA9\xC3\xA9"),
       "eleven accented letters are 11 units, though 22 bytes")
  PASS(vfat != NULL && !vfat->countsUTF16 && !GWVolumeLabelFits(vfat, "\xC3\xA9\xC3\xA9\xC3\xA9"
                                                                      "\xC3\xA9\xC3\xA9\xC3\xA9"),
       "FAT counts bytes of the code page: six accented letters are too many")
  /* The application's own pre-check must never allow more than the helper
   * will accept, or the user is let through to a refusal. */
  NSString *types[] = { @"vfat", @"exfat", @"ext4", @"ntfs", @"btrfs" };
  for (NSUInteger i = 0; i < sizeof(types) / sizeof(types[0]); i++) {
    const GWVolumeLabelTool *tool = GWVolumeLabelToolForFilesystem([types[i] UTF8String]);
    PASS(tool != NULL && GWLabelLengthLimit(types[i]) <= tool->maxLength,
         "the pre-check limit for %s is within the helper's (%lu against %lu)",
         [types[i] UTF8String], (unsigned long)GWLabelLengthLimit(types[i]),
         (unsigned long)(tool != NULL ? tool->maxLength : 0))
  }
#else
  SKIP("the label tools of this system differ")
#endif
  END_SET("Q-A-0321 volume label length counted in UTF-16 units")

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
  GWVolumeLabelTool tool = { "gwfs", "gw-no-such-labeller", { NULL }, 11, 0 };
  char path[PATH_MAX];
  PASS(access([fake fileSystemRepresentation], X_OK) == 0,
       "the program is runnable through the caller's search path")
  PASS(!GWVolumeLabelToolPath(&tool, path, sizeof(path)),
       "but the helper does not find it there")
  GWVolumeLabelTool real = { "ext4", "sh", { NULL }, 16, 0 };
#if defined(__linux__) || defined(__FreeBSD__)
  PASS(GWVolumeLabelToolPath(&real, path, sizeof(path)) && strncmp(path, "/", 1) == 0 &&
           strstr(path, "gwlabel-") == NULL,
       "a program of the system directories is found, by its full path")
#endif
  if (oldPath != nil) {
    setenv("PATH", [oldPath fileSystemRepresentation], 1);
  }
  [[NSFileManager defaultManager] removeItemAtPath:bin error:NULL];
  END_SET("Q-A-0323 volume label helper looks up programs only in system directories")

  START_SET("Q-A-0324 volume label helper accepts only disk devices under /dev")
  PASS(!GWVolumeLabelIsDiskDevice(NULL), "no name is no device")
  PASS(!GWVolumeLabelIsDiskDevice("/etc/passwd"), "a file outside /dev is refused")
  PASS(!GWVolumeLabelIsDiskDevice("/dev"), "the device folder itself is refused")
  PASS(!GWVolumeLabelIsDiskDevice("/dev/gw-no-such-device"), "a name that does not exist is refused")
#if defined(__linux__)
  PASS(!GWVolumeLabelIsDiskDevice("/dev/null"), "a character device is not a disk on Linux")
  NSString *block = SomeBlockDevice();
  if (block == nil) {
    SKIP("this system shows no block device in /dev")
  }
  PASS(GWVolumeLabelIsDiskDevice([block fileSystemRepresentation]), "a block device is a disk")
#endif
  END_SET("Q-A-0324 volume label helper accepts only disk devices under /dev")

  [pool release];
  return 0;
}
