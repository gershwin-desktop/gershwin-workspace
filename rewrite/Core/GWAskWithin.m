/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAskWithin.h"

const NSTimeInterval GWAskLimit = 0.05;

@interface GWJob : NSObject {
@public
  void (^_work)(void);
  void (^_done)(void);
}
@end

/* Threads that ran a job wait a while for the next one: menus and drags
 * ask on every event, and making a thread for each answer costs more than
 * the answer (much more under a debugger, which stops for every thread). */
static const NSTimeInterval GWIdleThreadLife = 5.0;

static NSCondition *PoolCondition;
static NSMutableArray *Waiting; /* jobs no thread has taken yet */
static NSUInteger IdleThreads;

@implementation GWJob

+ (void)initialize
{
  if (self == [GWJob class]) {
    PoolCondition = [[NSCondition alloc] init];
    Waiting = [[NSMutableArray alloc] init];
  }
}

/* A job that hangs keeps only its own thread: another job finds an idle
 * thread or gets a new one. */
+ (void)serve
{
  for (;;) {
    GWJob *job = nil;
    [PoolCondition lock];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:GWIdleThreadLife];
    while ([Waiting count] == 0) {
      IdleThreads++;
      BOOL signalled = [PoolCondition waitUntilDate:until];
      IdleThreads--;
      if (!signalled && [Waiting count] == 0) {
        [PoolCondition unlock];
        return;
      }
    }
    job = [Waiting objectAtIndex:0];
    [Waiting removeObjectAtIndex:0];
    [PoolCondition unlock];
    [job run];
  }
}

- (void)run
{
  @autoreleasepool {
    _work();
    [self performSelectorOnMainThread:@selector(finish)
                           withObject:nil
                        waitUntilDone:NO
                                modes:[GWUserModes() arrayByAddingObjectsFromArray:@[
                                  NSRunLoopCommonModes, NSConnectionReplyMode
                                ]]];
  }
}

- (void)finish
{
  if (_done != nil) {
    _done();
  }
  _work = nil;
  _done = nil;
}

@end

NSArray *GWUserModes(void)
{
  /* By their names: AppKit declares the last two, and this is Foundation. */
  return @[ NSDefaultRunLoopMode, @"NSEventTrackingRunLoopMode", @"NSModalPanelRunLoopMode" ];
}

void GWPerformInUserModes(id target, SEL selector, id object, NSTimeInterval delay)
{
  [target performSelector:selector withObject:object afterDelay:delay inModes:GWUserModes()];
}

NSTimer *GWTimerInUserModes(NSTimeInterval interval, id target, SEL selector, BOOL repeats)
{
  NSTimer *timer = [NSTimer timerWithTimeInterval:interval
                                           target:target
                                         selector:selector
                                         userInfo:nil
                                          repeats:repeats];
  for (NSString *mode in GWUserModes()) {
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:mode];
  }
  return timer;
}

void GWDetach(void (^work)(void), void (^done)(void))
{
  GWJob *job = [[GWJob alloc] init];
  job->_work = [work copy];
  job->_done = [done copy];
  [PoolCondition lock];
  [Waiting addObject:job];
  /* The class, not the job, is the thread's target: the thread must not
   * hold what the job captured. */
  BOOL spawn = [Waiting count] > IdleThreads;
  [PoolCondition signal];
  [PoolCondition unlock];
  if (spawn) {
    [NSThread detachNewThreadSelector:@selector(serve) toTarget:[GWJob class] withObject:nil];
  }
}

@interface GWAsk : NSObject {
@public
  NSCondition *_condition;
  id _answer;
}
@end

@implementation GWAsk
@end

id GWAskWithin(NSString *key, NSTimeInterval limit, id fallback, id (^question)(void))
{
  static NSMutableDictionary *out;  /* key -> GWAsk still unanswered */
  static NSMutableDictionary *last; /* key -> the newest answer */
  if (out == nil) {
    out = [[NSMutableDictionary alloc] init];
    last = [[NSMutableDictionary alloc] init];
  }
  GWAsk *ask = [out objectForKey:key];
  NSDate *until = nil;
  if (ask == nil) {
    ask = [[GWAsk alloc] init];
    ask->_condition = [[NSCondition alloc] init];
    [out setObject:ask forKey:key];
    until = [NSDate dateWithTimeIntervalSinceNow:limit];
    GWAsk *asked = ask;
    GWDetach(
        ^{
          id result = question();
          [asked->_condition lock];
          asked->_answer = result;
          [asked->_condition signal];
          [asked->_condition unlock];
        },
        nil);
  }
  [ask->_condition lock];
  while (ask->_answer == nil && until != nil && [ask->_condition waitUntilDate:until]) {
  }
  id answer = ask->_answer;
  [ask->_condition unlock];
  if (answer != nil) {
    [last setObject:answer forKey:key];
    [out removeObjectForKey:key];
  }
  return [last objectForKey:key] ?: fallback;
}
