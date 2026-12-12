/* t_NetworkMountOnMainThread.m - a network volume mounted on the worker
 * of Connect to Server is recorded and announced on the main thread: the
 * volume lists, FSNodeRep and the viewers used to be changed from the
 * worker while the main thread used them.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>
#import "NetworkVolumeManager.h"
#import "Testing.h"

@interface Mounter : NSObject {
@public
  BOOL done;
  BOOL announcedOnMainThread;
  BOOL announced;
}
@end

@implementation Mounter
- (void)mount:(id)unused
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [[NetworkVolumeManager sharedManager] publishMountAtPath:@"/tmp/gw-test-volume"
                                                identifier:@"test-service"
                                                       pid:0
                                                 configDir:nil];
  done = YES;
  [arp release];
}

- (void)fileSystemDidChange:(NSNotification *)n
{
  announced = YES;
  announcedOnMainThread = [NSThread isMainThread];
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Mounter *mounter = [[Mounter new] autorelease];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];

  [NSApplication sharedApplication];
  [[NSNotificationCenter defaultCenter] addObserver:mounter
                                           selector:@selector(fileSystemDidChange:)
                                               name:@"GWFileSystemDidChangeNotification"
                                             object:nil];
  [NSThread detachNewThreadSelector:@selector(mount:) toTarget:mounter withObject:nil];
  while (mounter->done == NO && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }

  PASS(mounter->done, "the worker's mount finishes");
  PASS(mounter->announced && mounter->announcedOnMainThread,
       "the viewers hear of the volume on the main thread");
  PASS([[[NetworkVolumeManager sharedManager] allMountedPaths]
           containsObject:@"/tmp/gw-test-volume"],
       "the volume is in the list of mounted volumes");

  [arp release];
  return 0;
}
