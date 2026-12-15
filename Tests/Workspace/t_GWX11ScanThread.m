/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWX11ScanThread.m - the app monitor's persistent scan thread must really
 * receive the scans the main thread hands it with performSelector:onThread:.
 * A worker run loop with no input source returns from runMode:beforeDate: at
 * once: the thread spins a whole core and the hand-offs are never delivered,
 * so an app's window is never noticed. No display is needed: only the
 * thread and its run loop are exercised. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Workspace/GWProcessOwnership.m"
#include "../../Workspace/X11AppSupport.m"

@interface GWX11AppManager (ScanThreadProbe)
- (NSThread *)probeScanThread;
@end
@implementation GWX11AppManager (ScanThreadProbe)
- (NSThread *)probeScanThread
{
  return scanThread;
}
@end

@interface ScanCounter : NSObject
{
  int hits;
}
- (int)hits;
- (void)hit:(id)ignored;
@end
@implementation ScanCounter
- (int)hits { return hits; }
- (void)hit:(id)ignored { hits++; }
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GWX11AppManager *manager = [GWX11AppManager sharedManager];
  ScanCounter *counter = [ScanCounter new];
  NSThread *thread;
  int i;
  NSDate *deadline;

  START_SET("X11 app monitor scan thread")
  [manager ensureScanThreadRunning];
  thread = [manager probeScanThread];
  PASS(thread != nil, "the monitor starts one scan thread on demand");
  [NSThread sleepForTimeInterval: 0.3];

  for (i = 0; i < 5; i++)
    {
      [counter performSelector: @selector(hit:)
                      onThread: thread
                    withObject: nil
                 waitUntilDone: NO];
    }
  /* Give the worker two of its one-second run loop timeouts at most. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 2.5];
  while ([counter hits] < 5 && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  PASS([counter hits] == 5,
       "every scan handed to the persistent thread is delivered");
  [thread retain];
  [manager stopScanThread];
  /* The worker notices the stop within its one-second run loop timeout.
   * Returning from main while it still runs races the process teardown. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 3.0];
  while ([thread isFinished] == NO && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  PASS([thread isFinished], "a stopped scan thread ends on its own");
  [thread release];

  /* The last X11 app quits and the next one is registered at once: the
   * worker that was told to stop still stops, though a new one starts
   * before it looked. */
  [manager ensureScanThreadRunning];
  thread = [[manager probeScanThread] retain];
  [NSThread sleepForTimeInterval: 0.3];
  [manager stopScanThread];
  [manager ensureScanThreadRunning];
  PASS([manager probeScanThread] != thread, "a restart gets a worker of its own");
  deadline = [NSDate dateWithTimeIntervalSinceNow: 3.0];
  while ([thread isFinished] == NO && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  PASS([thread isFinished], "the worker stopped before a restart ends all the same");
  [thread release];
  thread = [[manager probeScanThread] retain];
  [manager stopScanThread];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 3.0];
  while ([thread isFinished] == NO && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  PASS([thread isFinished], "and so does the new one when it is stopped");
  [thread release];
  END_SET("X11 app monitor scan thread")

  [counter release];
  [arp release];
  return 0;
}
