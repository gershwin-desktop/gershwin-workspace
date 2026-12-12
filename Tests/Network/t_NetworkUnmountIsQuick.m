/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Ejecting a network volume runs on the main thread, so it must not sleep
 * for seconds on end: it ends the process serving the volume and is done
 * as soon as that process is. */

#import <AppKit/AppKit.h>
#import "NetworkVolumeManager.h"
#import "Testing.h"

#include <signal.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NetworkVolumeManager *manager;
  NSString *volume = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-unmount-%d", getpid()]];
  NSTask *server = [NSTask launchedTaskWithLaunchPath:@"/bin/sleep"
                                            arguments:[NSArray arrayWithObject:@"30"]];
  NSDate *start;
  NSTimeInterval took;
  BOOL done;

  [NSApplication sharedApplication];
  manager = [NetworkVolumeManager sharedManager];
  [fm createDirectoryAtPath:volume withIntermediateDirectories:YES attributes:nil error:NULL];
  [manager publishMountAtPath:volume
                   identifier:@"quick"
                          pid:[server processIdentifier]
                    configDir:nil];

  start = [NSDate date];
  done = [manager unmountPath:volume];
  took = -[start timeIntervalSinceNow];

  PASS(done, "the volume is unmounted");
  PASS(took < 1.0, "without waiting for seconds");
  PASS(kill([server processIdentifier], 0) != 0 || ![server isRunning],
       "the process serving it has ended");
  PASS(![fm fileExistsAtPath:volume], "its empty mount point is removed");
  PASS(![[manager allMountedPaths] containsObject:volume], "and it is no longer listed");

  if ([server isRunning]) {
    [server terminate];
  }
  [fm removeItemAtPath:volume error:NULL];
  [arp release];
  return 0;
}
