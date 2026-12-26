/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTaskLaunch.h"

/* One launch, carried to the launching thread and back. */
@interface GWTaskLaunchRequest : NSObject
@property (nonatomic, strong) NSTask *task;
@property (nonatomic, copy) NSString *reason;
@property (nonatomic) BOOL launched;
@end

@implementation GWTaskLaunchRequest

- (void)launch
{
  @try {
    [_task launch];
    _launched = YES;
  }
  @catch (NSException *exception) {
    _reason = [exception reason] ?: [exception name];
  }
}

@end

/* The thread runs nothing but its run loop. */
@interface GWTaskLaunchThread : NSThread
@end

@interface GWTaskLauncher : NSObject
@end

static NSThread *LaunchingThread;
static NSCondition *Started;
static BOOL Running;

@implementation GWTaskLaunchThread

- (void)main
{
  NSRunLoop *loop = [NSRunLoop currentRunLoop];
  /* Without an input source the run loop would return at once. */
  [loop addPort:[NSPort port] forMode:NSDefaultRunLoopMode];
  [Started lock];
  Running = YES;
  [Started broadcast];
  [Started unlock];
  for (;;) {
    @autoreleasepool {
      [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    }
  }
}

@end

@implementation GWTaskLauncher

/* The runtime runs this once, before the first launch, whichever thread
 * asks first; the thread is waited for so that every launch finds its run
 * loop.  The thread is of another class: one that messaged this class
 * would wait for this method to end. */
+ (void)initialize
{
  if (self != [GWTaskLauncher class]) {
    return;
  }
  Started = [NSCondition new];
  LaunchingThread = [GWTaskLaunchThread new];
  [LaunchingThread setName:@"GWTaskLauncher"];
  [LaunchingThread start];
  [Started lock];
  while (!Running) {
    [Started wait];
  }
  [Started unlock];
}

+ (NSThread *)thread
{
  return LaunchingThread;
}

@end

BOOL GWLaunchTask(NSTask *task, NSString **reason)
{
  GWTaskLaunchRequest *request = [GWTaskLaunchRequest new];
  request.task = task;
  [request performSelector:@selector(launch)
                  onThread:[GWTaskLauncher thread]
                withObject:nil
             waitUntilDone:YES];
  if (!request.launched && reason != NULL) {
    *reason = request.reason;
  }
  return request.launched;
}
