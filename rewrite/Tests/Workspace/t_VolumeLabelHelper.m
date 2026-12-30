/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What gwvolumelabel refuses before it runs any program (S-PLAT-611).  The
 * helper's own source is built in with its main renamed; every case here
 * ends in a refusal, so no label is ever written. */

#import "Testing.h"
#import <Foundation/Foundation.h>
#include <fcntl.h>
#if defined(__linux__)
#include <mntent.h>
#endif
#include <sys/stat.h>
#include <unistd.h>

/* The helper's main gets another name here.  GNUstep itself renames main
 * on systems where it cannot read the arguments any other way (NetBSD),
 * and that name is put back for the main of this test. */
#pragma push_macro("main")
#undef main
#define main gwvolumelabel_main
#include "GWVolumeLabelHelper.c"
#pragma pop_macro("main")

/* Runs the helper with arguments; answers its status and what it printed
 * on standard error. */
static int RunHelper(const char *device, const char *label, NSString **message, int count)
{
  char *argv[3] = { "gwvolumelabel", (char *)device, (char *)label };
  NSString *log = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_VolumeLabelHelper-%d.err",
                                                                (int)getpid()]];
  int saved = dup(2);
  int file = open([log fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0600);
  int status;

  fflush(stderr);
  dup2(file, 2);
  status = gwvolumelabel_main(count, argv);
  fflush(stderr);
  dup2(saved, 2);
  close(saved);
  close(file);
  *message = [[NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:NULL]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  unlink([log fileSystemRepresentation]);
  return status;
}

/* A mounted disk device whose file system the helper knows, not the
 * startup disk, or NULL (the table is read the Linux way only). */
static const char *MountedDevice(const GWFileSystemTool **tool)
{
#if defined(__linux__)
  static char device[256];
  FILE *table = setmntent("/proc/self/mounts", "r");
  struct mntent *entry;
  struct stat st;

  while (table != NULL && (entry = getmntent(table)) != NULL) {
    *tool = GWFileSystemToolFor(entry->mnt_type, GWFileSystemThisSystem());
    if (*tool != NULL && strcmp(entry->mnt_dir, "/") != 0 &&
        strncmp(entry->mnt_fsname, "/dev/", 5) == 0 && lstat(entry->mnt_fsname, &st) == 0 &&
        S_ISBLK(st.st_mode)) {
      snprintf(device, sizeof(device), "%s", entry->mnt_fsname);
      endmntent(table);
      return device;
    }
  }
  if (table != NULL) {
    endmntent(table);
  }
#else
  (void)tool;
#endif
  return NULL;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *message = nil;

  START_SET("S-PLAT-611 the helper refuses what is not a disk device")
  PASS(RunHelper("/dev/sda", "x", &message, 2) == 1 &&
           [message rangeOfString:@"usage"].location != NSNotFound,
       "it takes exactly a device and a label");
  PASS(RunHelper("/etc/passwd", "Name", &message, 3) == 1 &&
           [message isEqual:@"The device is not a disk."],
       "a file outside the device directory is not a disk");
  PASS(RunHelper("/dev/../etc/passwd", "Name", &message, 3) == 1 &&
           [message isEqual:@"The device is not a disk."],
       "a path that climbs out of the device directory is not a disk");
  PASS(RunHelper("/dev/null", "Name", &message, 3) == 1 &&
           [message isEqual:@"The device is not a disk."],
       "a device that is not a disk is refused");
  END_SET("S-PLAT-611 the helper refuses what is not a disk device")

  START_SET("S-PLAT-611 the helper refuses unusable labels")
  const GWFileSystemTool *tool = NULL;
  const char *device = MountedDevice(&tool);
  if (device == NULL) {
    SKIP("no mounted disk with a known file system is visible here")
  } else {
    char tooLong[300];

    memset(tooLong, 'a', sizeof(tooLong) - 1);
    tooLong[tool->labelMax + 1] = '\0';
    PASS(RunHelper(device, "", &message, 3) == 1 &&
             [message isEqual:@"This name cannot be used for this disk."],
         "an empty label is refused");
    PASS(RunHelper(device, "-L", &message, 3) == 1 &&
             [message isEqual:@"This name cannot be used for this disk."],
         "a label that starts with a hyphen is refused, since it would read as an option");
    PASS(RunHelper(device, "a\nb", &message, 3) == 1 &&
             [message isEqual:@"This name cannot be used for this disk."],
         "a label with a control character is refused");
    PASS(RunHelper(device, "a\x7f", &message, 3) == 1 &&
             [message isEqual:@"This name cannot be used for this disk."],
         "so is the delete character");
    PASS(RunHelper(device, tooLong, &message, 3) == 1 &&
             [message isEqual:@"This name cannot be used for this disk."],
         "a label over the file system's limit is refused");
  }
  END_SET("S-PLAT-611 the helper refuses unusable labels")

  [pool release];
  return 0;
}
