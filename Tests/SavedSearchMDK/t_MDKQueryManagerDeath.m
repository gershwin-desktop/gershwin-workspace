/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_MDKQueryManagerDeath.m - when the connection to gmds died during a
 * query, the query stayed in the manager's queue: its client never heard
 * that it ended, and every query queued behind it waited for good.  A fake
 * gmds, vended from a thread of this process, takes the queries and never
 * answers; the test then cuts the manager's connection to it. */

#import "MDKQuery.h"
#import "MDKQueryManager.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <stdlib.h>

@interface FakeGMDS : NSObject {
@public
  NSUInteger performed;
}
@end

@implementation FakeGMDS
- (oneway void)registerClient:(id)remote
{
}
- (oneway void)unregisterClient:(id)remote
{
}
- (oneway void)performQuery:(NSDictionary *)queryInfo
{
  performed++;
}
@end

@interface Collector : NSObject {
@public
  NSUInteger ended;
}
@end

@implementation Collector
- (void)queryDidStartGathering:(MDKQuery *)query
{
}
- (void)queryDidEndGathering:(MDKQuery *)query
{
  ended++;
}
- (void)appendRawResults:(NSArray *)lines
{
}
@end

static FakeGMDS *fake;

@interface Server : NSObject
@end

@implementation Server
+ (void)serve:(id)unused
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *c = [[NSConnection alloc] initWithReceivePort:[NSPort port] sendPort:nil];

  [c setRootObject:fake];
  if ([c registerName:@"gmds"] == NO) {
    NSLog(@"the fake gmds could not take its name");
    exit(EXIT_FAILURE);
  }
  [[NSRunLoop currentRunLoop] run];
  [pool release];
}
@end

static void spinUntil(BOOL (^done)(void), NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];

  while (done() == NO && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

static MDKQuery *startedQuery(Collector *collector)
{
  MDKQuery *q = [MDKQuery queryFromString:@"GSMDItemTextContent == \"*word*\"c"
                            inDirectories:[NSArray arrayWithObject:@"/tmp"]];

  [q setReportRawResults:YES];
  [q setDelegate:collector];
  [q startGathering];
  return q;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"gw-mdkdeath-defaults"];
  Collector *first = [[Collector new] autorelease];
  Collector *second = [[Collector new] autorelease];
  MDKQueryManager *manager;
  id gmds;

  /* MDKQuery writes its attribute defaults on first use. */
  setenv("GNUSTEP_USER_DEFAULTS_DIR", [tmp fileSystemRepresentation], 1);
  [[NSFileManager defaultManager] createDirectoryAtPath:tmp
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  fake = [FakeGMDS new];
  [NSThread detachNewThreadSelector:@selector(serve:) toTarget:[Server class] withObject:nil];
  spinUntil(
      ^BOOL {
        return [[NSPortNameServer systemDefaultPortNameServer] portForName:@"gmds"] != nil;
      },
      5.0);

  startedQuery(first);
  startedQuery(second);
  spinUntil(
      ^BOOL {
        return fake->performed == 1;
      },
      5.0);
  PASS(fake->performed == 1, "the first query is sent to gmds, the second waits");

  manager = [MDKQueryManager queryManager];
  gmds = [manager valueForKey:@"gmds"];
  [[gmds connectionForProxy] invalidate];
  spinUntil(
      ^BOOL {
        return first->ended == 1 && fake->performed == 2;
      },
      10.0);
  PASS(first->ended == 1, "the query gmds was answering ends when gmds goes away");
  PASS(second->ended == 0, "the waiting query has not ended");
  PASS(fake->performed == 2, "the waiting query is sent to the gmds reached again");

  [pool release];
  return 0;
}
