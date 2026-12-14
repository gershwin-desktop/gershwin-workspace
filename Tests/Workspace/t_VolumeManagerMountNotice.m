/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_VolumeManagerMountNotice - a disk image mounted on a worker thread is
 * announced on the main thread.  Its change notice reached observers on
 * the worker, among them a proxy to another process, which refused it
 * ("Forwarding message ... in wrong thread"). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#include <sys/wait.h>

#include "VolumeManager.m"

/* VolumeManager asks Workspace for the desktop; this test has none. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"
@implementation Workspace
+ (Workspace *)gworkspace
{
  return nil;
}
@end
#pragma clang diagnostic pop

static int notices;
static int noticesOffMain;

@interface NoticeRecorder : NSObject
@end

@implementation NoticeRecorder
- (void)fileSystemDidChange:(NSNotification *)notification
{
  if ([[[notification object] objectForKey: @"operation"] isEqual: @"MountOperation"])
    {
      notices++;
      if (![NSThread isMainThread])
        {
          noticesOffMain++;
        }
    }
}
@end

@interface Announcer : NSObject
+ (void)announce:(NSString *)mountPoint;
@end

@implementation Announcer
+ (void)announce:(NSString *)mountPoint
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [[VolumeManager sharedManager] announceDiskImageMountedAt: mountPoint];
  [arp release];
}
@end

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NoticeRecorder *recorder = [[NoticeRecorder new] autorelease];
  NSDate *limit;

  [NSApplication sharedApplication];
  [[NSNotificationCenter defaultCenter]
    addObserver: recorder
       selector: @selector(fileSystemDidChange:)
           name: @"GWFileSystemDidChangeNotification"
         object: nil];

  [NSThread detachNewThreadSelector: @selector(announce:)
                           toTarget: [Announcer class]
                         withObject: NSTemporaryDirectory()];
  limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (notices == 0 && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
  PASS(notices == 1, "the mount is announced once");
  PASS(noticesOffMain == 0, "and on the main thread");

  /* A mount whose FUSE process has gone is refused at once, without
   * waiting for the folder to fill. */
  {
    pid_t gone = fork();
    NSString *error = nil;
    NSDate *start;

    if (gone == 0)
      {
        _exit(0);
      }
    waitpid(gone, NULL, 0);
    start = [NSDate date];
    PASS([[VolumeManager sharedManager] verifyMountPoint: NSTemporaryDirectory()
                                                     pid: gone
                                                   error: &error] == NO
         && [error rangeOfString: @"is not running"].location != NSNotFound
         && [[NSDate date] timeIntervalSinceDate: start] < 1.0,
         "a mount whose process has ended is refused at once");
  }

  [arp release];
  return 0;
}
