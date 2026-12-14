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

  PASS([BlockDeviceInfo isBlockDeviceMountPoint: NSTemporaryDirectory()] == NO
       && [BlockDeviceInfo wholeDevicePathForMountPoint: NSTemporaryDirectory()] == nil,
       "a folder that is not a mount point has no device");
  if ([fm fileExistsAtPath: @"/proc/self"])
    {
      PASS([BlockDeviceInfo isBlockDeviceMountPoint: @"/proc"] == NO,
           "a kernel filesystem is not on a block device");
    }

  {
    NSString *error = nil;

    PASS([[[BlockDeviceInfo new] autorelease] unmountPartitions: &error] && error == nil,
         "a device with nothing mounted has nothing to unmount");
  }

  /* The device of a mount on a disk, as the kernel's table lists it. */
  {
    NSString *table = [NSString stringWithContentsOfFile: @"/proc/mounts"
                                                encoding: NSUTF8StringEncoding
                                                   error: NULL];
    NSString *line;

    for (line in [table componentsSeparatedByString: @"\n"])
      {
        NSArray *fields = [line componentsSeparatedByString: @" "];

        if ([fields count] > 1 && [[fields objectAtIndex: 0] hasPrefix: @"/dev/"]
            && [[fields objectAtIndex: 1] rangeOfString: @"\\"].location == NSNotFound)
          {
            PASS_EQUAL([BlockDeviceInfo devicePathForMountPoint: [fields objectAtIndex: 1]],
                       [fields objectAtIndex: 0],
                       "a mount on a disk is traced to its device");
            break;
          }
      }
  }

  PASS_EQUAL(BlockDeviceSizeDescription(999), @"999 bytes", "small sizes are counted in bytes");
  PASS_EQUAL(BlockDeviceSizeDescription(4700000000ULL), @"4.7 GB",
             "sizes use the decimal units drives are labeled with");
  PASS_EQUAL(BlockDeviceSizeDescription(2000000000000ULL), @"2.0 TB", "up to terabytes");

  [arp release];
  return 0;
}
