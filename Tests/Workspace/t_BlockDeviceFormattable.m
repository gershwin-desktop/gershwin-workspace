/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_BlockDeviceFormattable - Format Disk is offered only for a volume on a
 * block device that is mounted writable.  A disk image mounted through
 * FUSE, a network share or a kernel filesystem has no disk to format, and
 * the desktop menu offered it for a read-only ISO all the same. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "BlockDeviceInfo.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  PASS([BlockDeviceInfo isFormattableMountPoint: NSTemporaryDirectory()] == NO,
       "a folder that is not a mount point cannot be formatted");
  PASS([BlockDeviceInfo isFormattableMountPoint: nil] == NO, "nor can nothing");
  if ([fm fileExistsAtPath: @"/proc/self"])
    {
      PASS([BlockDeviceInfo isFormattableMountPoint: @"/proc"] == NO,
           "a kernel filesystem has no disk to format");
    }
  PASS([BlockDeviceInfo isFormattableMountPoint: @"/dev"] == NO,
       "/dev is no disk either");

  [arp release];
  return 0;
}
