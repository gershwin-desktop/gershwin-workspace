/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Questions of menus and drags about a volume that does not answer: the
 * main thread waits only briefly and the late answer counts the next time. */

#import "GWAskWithin.h"
#import "Testing.h"

static BOOL Gone, GoneOnMain;

/* Stands for a window or a model a worker's blocks hold on to. */
@interface Held : NSObject
@end

@implementation Held
- (void)dealloc
{
  GoneOnMain = [NSThread isMainThread];
  Gone = YES;
  [super dealloc];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-VIEW-047 a slow volume holds no menu")
  {
    __block BOOL onMain = NO;
    PASS([GWAskWithin(@"quick", 1.0, @"fallback",
                      ^id {
                        return @"yes";
                      }) isEqual:@"yes"],
         "a quick answer is the answer");

    id (^slow)(void) = ^id {
      onMain = [NSThread isMainThread];
      [NSThread sleepForTimeInterval:0.5];
      return @"late";
    };
    NSDate *start = [NSDate date];
    PASS([GWAskWithin(@"slow", 0.05, @"fallback", slow) isEqual:@"fallback"],
         "a slow one gives the fallback");
    PASS(-[start timeIntervalSinceNow] < 0.1, "after no more than 100 ms");
    start = [NSDate date];
    GWAskWithin(@"slow", 0.05, @"fallback", slow);
    PASS(-[start timeIntervalSinceNow] < 0.01, "an unanswered question is not waited for again");
    [NSThread sleepForTimeInterval:0.8];
    PASS([GWAskWithin(@"slow", 0.05, @"fallback", slow) isEqual:@"late"],
         "the late answer counts the next time");
    PASS(!onMain, "asked off the main thread");
  }
  END_SET("S-VIEW-047 a slow volume holds no menu")

  START_SET("S-CORE-047 a worker never deallocates what the application holds")
  {
    for (int i = 0; i < 20; i++) {
      Held *held = [Held new];
      Gone = GoneOnMain = NO;
      GWDetach(
          ^{
            [held self];
          },
          nil);
      [held release];
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
      while (!Gone && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
      }
      if (!GoneOnMain) {
        break;
      }
    }
    PASS(Gone && GoneOnMain, "the last release is on the main thread");
  }
  END_SET("S-CORE-047 a worker never deallocates what the application holds")

  START_SET("S-CORE-047 questions asked one after the other share a thread")
  {
    NSMutableSet *threads = [NSMutableSet set];
    for (int i = 0; i < 20; i++) {
      __block BOOL finished = NO;
      GWDetach(
          ^{
            @synchronized(threads) {
              [threads addObject:[NSThread currentThread]];
            }
          },
          ^{
            finished = YES;
          });
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
      while (!finished && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
      }
    }
    PASS([threads count] <= 2, "twenty questions take at most two threads (%u)",
         (unsigned)[threads count]);

    /* One that never comes back holds up none of the others. */
    NSCondition *hang = [NSCondition new];
    __block BOOL released = NO;
    GWDetach(
        ^{
          [hang lock];
          while (!released) {
            [hang wait];
          }
          [hang unlock];
        },
        nil);
    __block BOOL answered = NO;
    GWDetach(
        ^{
        },
        ^{
          answered = YES;
        });
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!answered && [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
    PASS(answered, "a question that hangs holds up no other");
    [hang lock];
    released = YES;
    [hang broadcast];
    [hang unlock];
    [hang release];
  }
  END_SET("S-CORE-047 questions asked one after the other share a thread")
  [pool release];
  return 0;
}
