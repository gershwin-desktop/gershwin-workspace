/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Opening a file mounts it as a disk image when its extension names a
 * format one of the mount helpers reads, whatever the extension's case;
 * any other file is left to the applications. */

#import <AppKit/AppKit.h>
#import "VolumeManager.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  VolumeManager *manager;
  NSArray *images = [NSArray arrayWithObjects:@"a.dmg", @"a.iso", @"a.ISO", @"a.bin", @"a.nrg",
                                              @"a.img", @"a.mdf", @"a.squashfs", @"a.sqsh",
                                              @"a.sfs", nil];
  NSArray *others = [NSArray arrayWithObjects:@"a.txt", @"a.zip", @"a.tar.gz", @"a", @"a.dmg.txt",
                                              nil];
  BOOL all = YES;

  [NSApplication sharedApplication];
  manager = [VolumeManager sharedManager];

  for (NSString *name in images) {
    all = all && [manager isDiskImageFile:[@"/images" stringByAppendingPathComponent:name]];
  }
  PASS(all, "every disk image format is mounted");

  all = YES;
  for (NSString *name in others) {
    all = all && ([manager isDiskImageFile:[@"/images" stringByAppendingPathComponent:name]] == NO);
  }
  PASS(all, "other files are not");

  PASS([manager mountImageFile:@"/images/notes.txt"
                  onMainThread:nil
                      selector:@selector(description)] == NO,
       "mounting a file that is no disk image starts nothing");

  [arp release];
  return 0;
}
