/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Ejecting a disk image runs on the main thread. The FUSE process serving
 * it unmounts it when asked to end, so the eject is done as soon as the
 * mount table no longer lists it, not after seconds of waiting. */

#import <AppKit/AppKit.h>
#import "VolumeManager.h"
#import "Testing.h"

#include <unistd.h>

@interface VolumeManager (Recording)
- (void)recordMount:(NSString *)mountPoint pid:(int)taskPid forImage:(NSString *)imagePath;
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  VolumeManager *manager;
  NSString *volume = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-image-%d", getpid()]];
  NSTask *server = [NSTask launchedTaskWithLaunchPath:@"/bin/sleep"
                                            arguments:[NSArray arrayWithObject:@"30"]];
  NSDate *start;
  NSDate *limit;
  NSTimeInterval took;
  BOOL done;

  [NSApplication sharedApplication];
  manager = [VolumeManager sharedManager];
  [fm createDirectoryAtPath:volume withIntermediateDirectories:YES attributes:nil error:NULL];
  [manager recordMount:volume pid:[server processIdentifier] forImage:@"/images/test.iso"];

  start = [NSDate date];
  done = [manager unmountPath:volume];
  took = -[start timeIntervalSinceNow];

  PASS(done, "the disk image is unmounted");
  PASS(took < 1.0, "without waiting for seconds");
  limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([server isRunning] && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(![server isRunning], "the process serving it has ended");
  PASS(![fm fileExistsAtPath:volume], "its empty mount point is removed");
  PASS(![VolumeManager isDiskImageMount:volume], "and it is no longer a disk image");

  if ([server isRunning]) {
    [server terminate];
  }
  [fm removeItemAtPath:volume error:NULL];
  [arp release];
  return 0;
}
