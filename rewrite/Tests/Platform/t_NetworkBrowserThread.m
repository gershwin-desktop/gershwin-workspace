/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Discovery on a thread of its own with its own run loop (S-NET-001,
 * Q-C-0217, Q-C-0235): the thread is not the main one and stays up with no
 * work, what it found is handed to the main thread also while a modal
 * panel runs, and Stop ends the thread.  The first round is far away, so
 * nothing is sent. */

#import "GWNetwork.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <unistd.h>

static BOOL HandlerRanOnMain;
static BOOL HandlerRan;

static void Spin(NSString *mode, NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runMode:mode
                           beforeDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *cache = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwbrowser-%d.plist", (int)getpid()]];

  START_SET("S-NET-001 Q-C-0217 Q-C-0235 discovery has a thread and a run loop of its own")
  GWNetworkBrowser *browser = [[[GWNetworkBrowser alloc] initWithHandler:^(NSArray *hosts) {
    HandlerRanOnMain = [NSThread isMainThread];
    HandlerRan = YES;
  }] autorelease];
  browser.cachePath = cache;
  [browser startAfterDelay:600];
  /* Time to start; the delay keeps the first round away. */
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:3];
  NSThread *thread = nil;
  id port = nil;
  while ([until timeIntervalSinceNow] > 0 && port == nil) {
    Spin(NSDefaultRunLoopMode, 0.05);
    thread = [browser valueForKey:@"thread"];
    port = [browser valueForKey:@"port"];
  }
  PASS(thread != nil && ![thread isMainThread] && [[thread name] isEqual:@"GWNetworkBrowser"],
       "discovery runs on a thread of its own");
  PASS(port != nil, "its run loop holds a port source of its own");
  Spin(NSDefaultRunLoopMode, 0.5);
  PASS([thread isExecuting] && ![thread isFinished],
       "the run loop does not return with nothing scheduled");

  /* A result is published on the discovery thread and arrives on the main
   * thread when only the modal panel mode is being run. */
  [browser performSelector:NSSelectorFromString(@"publish")
                  onThread:thread
                withObject:nil
             waitUntilDone:NO];
  /* A mode with nothing to wait for returns at once; a timer is what the
   * modal loop's own event source stands for here. */
  NSTimer *timer = [NSTimer timerWithTimeInterval:0.05
                                           target:[NSNull null]
                                         selector:@selector(description)
                                         userInfo:nil
                                          repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:@"NSModalPanelRunLoopMode"];
  until = [NSDate dateWithTimeIntervalSinceNow:3];
  while (!HandlerRan && [until timeIntervalSinceNow] > 0) {
    Spin(@"NSModalPanelRunLoopMode", 0.05);
  }
  PASS(HandlerRan && HandlerRanOnMain,
       "what the user sees is handed to the main thread, also while a modal panel runs");

  [timer invalidate];
  [browser stop];
  until = [NSDate dateWithTimeIntervalSinceNow:3];
  while (![thread isFinished] && [until timeIntervalSinceNow] > 0) {
    Spin(NSDefaultRunLoopMode, 0.05);
  }
  PASS([thread isFinished], "Stop ends the discovery thread");
  END_SET("S-NET-001 Q-C-0217 Q-C-0235 discovery has a thread and a run loop of its own")

  [[NSFileManager defaultManager] removeItemAtPath:cache error:NULL];
  [pool release];
  return 0;
}
