/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The stall watch (S-SHELL-350) reports a main thread that stops turning
 * its run loop, once, with the main thread's stack where one can be taken,
 * and again when the stall is over; a main thread that turns, also in a
 * modal loop, is never reported. */

#import "GWStallWatch.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSMutableArray *Reports;

@interface StallMaker : NSObject
+ (void)holdTheMainThreadFor:(NSTimeInterval)seconds;
@end

@implementation StallMaker
+ (void)holdTheMainThreadFor:(NSTimeInterval)seconds
{
  /* A sleep that a signal cuts short goes on until the time is up. */
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([end timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:[end timeIntervalSinceNow]];
  }
}
@end

static void Turn(NSString *mode, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

static NSArray *Taken(void)
{
  @synchronized(Reports) {
    NSArray *copy = [[Reports copy] autorelease];
    [Reports removeAllObjects];
    return copy;
  }
}

int main(void)
{
  @autoreleasepool {
    START_SET("stall watch")
    Reports = [NSMutableArray new];
    /* What a first pass of the run loop sets up is no part of the test. */
    Turn(NSDefaultRunLoopMode, 0.3);
    GWStallWatch *watch = [[GWStallWatch alloc]
        initWithThreshold:0.3
                   report:^(NSTimeInterval stalled, NSArray *stack) {
                     @synchronized(Reports) {
                       [Reports addObject:@[ @(stalled), stack ?: (id)[NSNull null] ]];
                     }
                   }];
    PASS([watch start], "the watch starts");
    PASS(![watch start], "and only once");

    Turn(NSDefaultRunLoopMode, 1.0);
    NSArray *quiet = Taken();
    PASS([quiet count] == 0, "a main thread that turns its run loop is not reported %s",
         [[quiet description] UTF8String]);
    Turn(NSModalPanelRunLoopMode, 1.0);
    PASS([Taken() count] == 0, "nor one that turns it in a modal loop");

    [StallMaker holdTheMainThreadFor:1.2];
    NSArray *during = Taken();
    PASS([during count] >= 1 && [during count] <= 3,
         "a stall is reported while it lasts, at most three times (%lu)",
         (unsigned long)[during count]);
    NSArray *first = [during firstObject];
    PASS([[first firstObject] doubleValue] >= 0.3 && [[first firstObject] doubleValue] < 0.9,
         "first once it is longer than the threshold (%.2f s)", [[first firstObject] doubleValue]);
    PASS([[first lastObject] isKindOfClass:[NSArray class]], "with the main thread's stack");
    PASS([during count] < 2 || [[[during objectAtIndex:1] firstObject] doubleValue] >= 0.9,
         "and again with a new stack two thresholds later");
#if !defined(_WIN32)
    PASS(
        [[[first lastObject] componentsJoinedByString:@"\n"] rangeOfString:@"holdTheMainThreadFor:"]
                .location != NSNotFound,
        "which names the method that holds it:\n%s",
        [[[first lastObject] componentsJoinedByString:@"\n"] UTF8String]);
#endif
    Turn(NSDefaultRunLoopMode, 0.5);
    NSArray *ended = Taken();
    PASS([ended count] == 1 && [[ended firstObject] lastObject] == [NSNull null],
         "the end of the stall is reported once the main thread turns again");
    PASS([[[ended firstObject] firstObject] doubleValue] >= 1.2 &&
             [[[ended firstObject] firstObject] doubleValue] < 2.5,
         "with how long it lasted (%.2f s)", [[[ended firstObject] firstObject] doubleValue]);

    [StallMaker holdTheMainThreadFor:2.4];
    PASS([Taken() count] == 3, "a long stall is sampled three times");
    Turn(NSDefaultRunLoopMode, 0.5);
    NSArray *after = Taken();
    PASS([after count] == 1 && [[[after firstObject] firstObject] doubleValue] >= 2.4,
         "and its end (%.2f s)", [[[after firstObject] firstObject] doubleValue]);

    [watch stop];
    [StallMaker holdTheMainThreadFor:0.6];
    Turn(NSDefaultRunLoopMode, 0.2);
    PASS([Taken() count] == 0, "a stopped watch reports nothing");
    PASS([watch start], "and starts again");
    [watch stop];
    PASS([GWStallWatch logReport] != nil, "the application's report writes to the log");
    END_SET("stall watch")
  }
  return 0;
}
