/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWOpenFileQueue.m - files opened with an application that runs but has
 * not registered its connection yet wait for it and arrive in order, none
 * overtakes the file the application was started with, and they are given
 * up when the process ends or does not connect in time. */

#import "GWOpenFileQueue.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface FakeApps : NSObject <GWOpenFileQueueDelegate> {
@public
  NSMutableSet *connected;
  NSMutableSet *dead;
  NSMutableSet *failing; /* paths whose delivery fails */
  NSMutableArray *delivered;
  NSMutableArray *givenUp; /* {key, paths, reason} */
  NSMutableArray *queued;  /* key:path, as each file joined the waiting ones */
  GWOpenFileQueue *queue;
  BOOL terminateOnFailure;
  int probes;
}
@end

@implementation FakeApps
- (id)init
{
  if ((self = [super init])) {
    connected = [NSMutableSet new];
    dead = [NSMutableSet new];
    failing = [NSMutableSet new];
    delivered = [NSMutableArray new];
    givenUp = [NSMutableArray new];
    queued = [NSMutableArray new];
  }
  return self;
}
- (void)dealloc
{
  [connected release];
  [dead release];
  [failing release];
  [delivered release];
  [givenUp release];
  [queued release];
  [super dealloc];
}
- (id)openFileQueue:(GWOpenFileQueue *)q applicationForKey:(NSString *)key
{
  probes++;
  return [connected containsObject:key] ? key : nil;
}
- (BOOL)openFileQueue:(GWOpenFileQueue *)q isProcessAliveForKey:(NSString *)key
{
  return [dead containsObject:key] == NO;
}
- (BOOL)openFileQueue:(GWOpenFileQueue *)q
          deliverPath:(NSString *)path
                 kind:(GWOpenRequestKind)kind
        toApplication:(id)application
               forKey:(NSString *)key
{
  /* A delivery runs the run loop (it is a DO call); the timer must not
   * deliver again from inside it. */
  [q pump];
  if ([failing containsObject:path]) {
    if (terminateOnFailure)
      [q applicationTerminatedForKey:key];
    return NO;
  }
  [delivered addObject:[NSString stringWithFormat:@"%@:%@:%d", key, path, (int)kind]];
  return YES;
}
- (void)openFileQueue:(GWOpenFileQueue *)q didQueuePath:(NSString *)path forKey:(NSString *)key
{
  /* The file must already be among the waiting ones when this is said. */
  if ([[q pendingPathsForKey:key] containsObject:path]) {
    [queued addObject:[NSString stringWithFormat:@"%@:%@", key, path]];
  }
}
- (void)openFileQueue:(GWOpenFileQueue *)q
     didGiveUpOnPaths:(NSArray *)paths
               forKey:(NSString *)key
               reason:(GWOpenGiveUpReason)reason
{
  [givenUp addObject:[NSArray arrayWithObjects:key, paths, [NSNumber numberWithInt:reason], nil]];
}
@end

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static GWOpenFileQueue *NewQueue(FakeApps *apps)
{
  GWOpenFileQueue *q = [[GWOpenFileQueue alloc] initWithDelegate:apps];

  [q setRetryInterval:0.05];
  [q setTimeout:1.0];
  [q setLaunchGrace:0.4];
  apps->queue = q;
  return q;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("files wait for the connection and arrive in order")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  PASS([q mustQueueForKey:@"Slow"] == NO, "nothing waits at first");
  [q enqueuePath:@"/a" kind:GWOpenRequestFile forKey:@"Slow"];
  PASS([q mustQueueForKey:@"Slow"], "a file waits, so the next one must queue");
  [q enqueuePath:@"/b" kind:GWOpenRequestFileWithoutUI forKey:@"Slow"];
  RunFor(0.2);
  PASS([apps->delivered count] == 0, "nothing goes out before the application connects");
  [q enqueuePath:@"/c" kind:GWOpenRequestFile forKey:@"Slow"];
  PASS_EQUAL([q pendingPathsForKey:@"Slow"], ([NSArray arrayWithObjects:@"/a", @"/b", @"/c", nil]),
             "a file that comes while others wait joins them at the end");
  [apps->connected addObject:@"Slow"];
  RunFor(0.3);
  PASS_EQUAL(apps->delivered,
             ([NSArray arrayWithObjects:@"Slow:/a:0", @"Slow:/b:1", @"Slow:/c:0", nil]),
             "once connected, the timer delivers all of them in order, each as asked");
  PASS([q mustQueueForKey:@"Slow"] == NO, "nothing waits afterwards");
  PASS([q isIdle], "the timer stops when nothing waits");
  PASS([apps->givenUp count] == 0, "nothing is given up");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("files wait for the connection and arrive in order")

  START_SET("no file overtakes the one the application was started with")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [q noteLaunchForKey:@"Slow"];
  PASS([q mustQueueForKey:@"Slow"], "a file for an application still launching must queue");
  [q enqueuePath:@"/2" kind:GWOpenRequestFile forKey:@"Slow"];
  [apps->connected addObject:@"Slow"];
  RunFor(0.15);
  PASS([apps->delivered count] == 0,
       "a connection alone is not enough while the launch file may still be opening");
  PASS(apps->probes == 0, "an application still launching is not asked for its connection");
  [q applicationDidFinishLaunchingForKey:@"Slow"];
  RunFor(0.15);
  PASS_EQUAL(apps->delivered, [NSArray arrayWithObject:@"Slow:/2:0"],
             "the file goes out once the application finished launching");
  PASS([q mustQueueForKey:@"Slow"] == NO, "after the launch nothing has to wait");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("no file overtakes the one the application was started with")

  START_SET("an application that never reports its launch still gets the files")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [q noteLaunchForKey:@"Quiet"];
  [q enqueuePath:@"/x" kind:GWOpenRequestFile forKey:@"Quiet"];
  [apps->connected addObject:@"Quiet"];
  RunFor(0.2);
  PASS([apps->delivered count] == 0, "the files wait out the grace after the launch");
  RunFor(0.5);
  PASS_EQUAL(apps->delivered, [NSArray arrayWithObject:@"Quiet:/x:0"],
             "after the grace the files go out");
  PASS([apps->givenUp count] == 0, "nothing is given up");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("an application that never reports its launch still gets the files")

  START_SET("every waiting file brings the application forward at once")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  /* A program that never connects (an X11 program in a bundle) looks like
   * a GNUstep application that is starting; it must come forward on every
   * file, not only once the file goes out or is given up. */
  [q noteLaunchForKey:@"X11"];
  [q enqueuePath:@"/one" kind:GWOpenRequestFile forKey:@"X11"];
  PASS_EQUAL(apps->queued, [NSArray arrayWithObject:@"X11:/one"],
             "a file that waits for the launch brings it forward at once");
  RunFor(0.6);
  [q enqueuePath:@"/two" kind:GWOpenRequestFile forKey:@"X11"];
  PASS_EQUAL(apps->queued, ([NSArray arrayWithObjects:@"X11:/one", @"X11:/two", nil]),
             "so does the next file, after the grace, while the first still waits");
  RunFor(0.8);
  PASS([apps->givenUp count] == 1, "the waiting files are given up after the timeout");
  [q enqueuePath:@"/three" kind:GWOpenRequestFile forKey:@"X11"];
  PASS_EQUAL([apps->queued lastObject], @"X11:/three",
             "and a file after the timeout brings it forward too");
  PASS([apps->delivered count] == 0, "nothing goes out to a program that never connects");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("every waiting file brings the application forward at once")

  START_SET("the files are given up when the process ends")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [q enqueuePath:@"/a" kind:GWOpenRequestFile forKey:@"Dying"];
  [q enqueuePath:@"/b" kind:GWOpenRequestTempFile forKey:@"Dying"];
  [apps->dead addObject:@"Dying"];
  RunFor(0.2);
  PASS([apps->givenUp count] == 1, "the delegate hears once");
  PASS_EQUAL([[apps->givenUp lastObject] objectAtIndex:1],
             ([NSArray arrayWithObjects:@"/a", @"/b", nil]), "with every waiting file");
  PASS([[[apps->givenUp lastObject] objectAtIndex:2] intValue] == GWOpenGiveUpExited,
       "because the process ended");
  PASS([q mustQueueForKey:@"Dying"] == NO && [q isIdle], "nothing waits any more");

  [q noteLaunchForKey:@"Gone"];
  [q enqueuePath:@"/c" kind:GWOpenRequestFile forKey:@"Gone"];
  [q applicationTerminatedForKey:@"Gone"];
  PASS([apps->givenUp count] == 2 &&
           [[[apps->givenUp lastObject] objectAtIndex:1] isEqual:[NSArray arrayWithObject:@"/c"]],
       "a reported termination gives up at once");
  PASS([q mustQueueForKey:@"Gone"] == NO, "and forgets the launch");
  [q applicationTerminatedForKey:@"Nothing"];
  PASS([apps->givenUp count] == 2, "a termination with nothing waiting says nothing");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("the files are given up when the process ends")

  START_SET("the files are given up when the application does not connect in time")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [q enqueuePath:@"/late" kind:GWOpenRequestFile forKey:@"Never"];
  RunFor(0.6);
  PASS([apps->givenUp count] == 0, "not before the timeout");
  RunFor(0.7);
  PASS([apps->givenUp count] == 1 &&
           [[[apps->givenUp lastObject] objectAtIndex:2] intValue] == GWOpenGiveUpTimedOut,
       "after the timeout, as timed out");
  PASS([q isIdle], "and the timer stops");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("the files are given up when the application does not connect in time")

  START_SET("a failed delivery gives up the rest, once")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [apps->failing addObject:@"/2"];
  [q enqueuePath:@"/1" kind:GWOpenRequestFile forKey:@"Flaky"];
  [q enqueuePath:@"/2" kind:GWOpenRequestFile forKey:@"Flaky"];
  [q enqueuePath:@"/3" kind:GWOpenRequestFile forKey:@"Flaky"];
  [apps->connected addObject:@"Flaky"];
  [q pump];
  PASS_EQUAL(apps->delivered, [NSArray arrayWithObject:@"Flaky:/1:0"],
             "the files before the failure went out");
  PASS([apps->givenUp count] == 1 &&
           [[[apps->givenUp lastObject] objectAtIndex:1] isEqual:[NSArray arrayWithObject:@"/3"]] &&
           [[[apps->givenUp lastObject] objectAtIndex:2] intValue] == GWOpenGiveUpDeliveryFailed,
       "the files after it are given up");

  /* The delegate may report the termination while the delivery fails. */
  apps->terminateOnFailure = YES;
  [q enqueuePath:@"/2" kind:GWOpenRequestFile forKey:@"Flaky"];
  [q enqueuePath:@"/4" kind:GWOpenRequestFile forKey:@"Flaky"];
  [q pump];
  PASS([apps->givenUp count] == 2 &&
           [[[apps->givenUp lastObject] objectAtIndex:1] isEqual:[NSArray arrayWithObject:@"/4"]],
       "a termination during the delivery gives up the rest only once");
  PASS([q isIdle], "nothing waits");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("a failed delivery gives up the rest, once")

  START_SET("applications wait independently")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);

  [q enqueuePath:@"/s" kind:GWOpenRequestFile forKey:@"Slow"];
  [q enqueuePath:@"/f" kind:GWOpenRequestFile forKey:@"Fast"];
  [apps->connected addObject:@"Fast"];
  RunFor(0.15);
  PASS_EQUAL(apps->delivered, [NSArray arrayWithObject:@"Fast:/f:0"],
             "a connected application does not wait for another one");
  PASS([q mustQueueForKey:@"Slow"], "the other still waits");
  [q invalidate];
  PASS([q isIdle], "invalidate drops the timer");
  [q release];
  [apps release];
  END_SET("applications wait independently")

  START_SET("the tries run in the modes asked for")
  FakeApps *apps = [FakeApps new];
  GWOpenFileQueue *q = NewQueue(apps);
  NSString *mode = @"GWOpenFileQueueTestMode";
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.3];

  [q setRunLoopModes:[NSArray arrayWithObjects:NSDefaultRunLoopMode, mode, nil]];
  [q enqueuePath:@"/m" kind:GWOpenRequestFile forKey:@"Modal"];
  [apps->connected addObject:@"Modal"];
  while ([until timeIntervalSinceNow] > 0 && [apps->delivered count] == 0) {
    [[NSRunLoop currentRunLoop] runMode:mode beforeDate:until];
  }
  PASS_EQUAL(
      apps->delivered, [NSArray arrayWithObject:@"Modal:/m:0"],
      "a file goes out while the run loop runs in another of the modes, as in a modal panel");
  [q invalidate];
  [q release];
  [apps release];
  END_SET("the tries run in the modes asked for")

  START_SET("which applications will connect")
  NSString *base = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_oq_%d", (int)getpid()]];
  NSString *gs = [base stringByAppendingPathComponent:@"Slow.app"];
  NSString *x11 = [base stringByAppendingPathComponent:@"Firefox.app"];
  NSString *plain = [base stringByAppendingPathComponent:@"Tool.AppImage"];
  NSDictionary *info = [NSDictionary dictionaryWithObject:@"Slow" forKey:@"NSExecutable"];

  [fm createDirectoryAtPath:[gs stringByAppendingPathComponent:@"Resources"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [fm createDirectoryAtPath:[x11 stringByAppendingPathComponent:@"Resources"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [info writeToFile:[gs stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
         atomically:YES];
  [info writeToFile:[x11 stringByAppendingPathComponent:@"Resources/Info.plist"] atomically:YES];
  [@"#!/bin/sh\n" writeToFile:plain atomically:YES encoding:NSUTF8StringEncoding error:NULL];

  PASS(GWOpenFileQueueApplicationWillConnect(gs), "a GNUstep application bundle will connect");
  PASS(GWOpenFileQueueApplicationWillConnect(x11) == NO,
       "an X11 program in a bundle without a GNUstep Info will not");
  PASS(GWOpenFileQueueApplicationWillConnect(plain) == NO, "a plain executable will not");
  PASS(GWOpenFileQueueApplicationWillConnect(nil) == NO, "no path will not");
  [fm removeItemAtPath:base error:NULL];
  PASS([GWOpenFileQueueReasonDescription(GWOpenGiveUpTimedOut) length] > 0,
       "every reason has words for the log");
  END_SET("which applications will connect")

  [pool release];
  return 0;
}
