/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* dladdr names the library of a frame; glibc declares it only on request. */
#if !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif

#import "GWStallWatch.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

/* Windows has no signal to make the main thread record its stack. */
#if !defined(_WIN32) && defined(__has_include)
#if __has_include(<unwind.h>)
#define GW_STALL_STACKS 1
#endif
#endif

#if GW_STALL_STACKS
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <unistd.h>
#include <unwind.h>
#endif

NSString *const GWStallWatchDefaultsKey = @"GWStallWatch";

/* The marks are counted a few times within the threshold, so a stall is
 * seen at most a quarter of it late. */
static const int ChecksPerThreshold = 4;

/* A long stall is sampled again two thresholds after each stack, so the
 * log tells one call that does not return from a run of slow ones. */
static const int MostStacks = 3;

#if GW_STALL_STACKS

enum { MaxFrames = 64 };

/* A main thread that does not run its handler this soon has signals
 * blocked; the stall is reported without its stack. */
static const int StackWaitMilliseconds = 500;

/* What the main thread's handler fills in; one watch asks at a time. */
static void *StackFrames[MaxFrames];
static volatile int StackFrameCount;
static volatile int StackDoneFD = -1;
static pthread_mutex_t StackLock = PTHREAD_MUTEX_INITIALIZER;

struct StackWalk {
  void **frames;
  int count;
  int skip;
};

static _Unwind_Reason_Code CollectFrame(struct _Unwind_Context *context, void *arg)
{
  struct StackWalk *walk = arg;
  /* The handler's own frame is no part of what the main thread was doing. */
  if (walk->skip > 0) {
    walk->skip--;
    return _URC_NO_REASON;
  }
  if (walk->count >= MaxFrames) {
    return _URC_END_OF_STACK;
  }
  void *pc = (void *)_Unwind_GetIP(context);
  if (pc != NULL) {
    walk->frames[walk->count++] = pc;
  }
  return _URC_NO_REASON;
}

/* The unwinder reads only the stack and the tables loaded with each
 * library, and write is async-signal-safe. */
static void TakeStack(int number)
{
  int saved = errno;
  struct StackWalk walk = { StackFrames, 0, 1 };
  _Unwind_Backtrace(CollectFrame, &walk);
  StackFrameCount = walk.count;
  if (StackDoneFD >= 0) {
    ssize_t written = write(StackDoneFD, "s", 1);
    (void)written;
  }
  errno = saved;
}

/* The method whose code starts closest below an address, as the symbol
 * tables of the application name no method. */
static NSString *MethodAt(void *pc, const void *base, uintptr_t *start)
{
  NSString *name = nil;
  unsigned int classCount = 0;
  Class *classes = objc_copyClassList(&classCount);
  for (unsigned int c = 0; c < classCount; c++) {
    for (int meta = 0; meta < 2; meta++) {
      Class cls = meta ? object_getClass((id)classes[c]) : classes[c];
      unsigned int methodCount = 0;
      Method *methods = class_copyMethodList(cls, &methodCount);
      for (unsigned int m = 0; m < methodCount; m++) {
        uintptr_t imp = (uintptr_t)method_getImplementation(methods[m]);
        Dl_info info;
        if (imp > *start && imp <= (uintptr_t)pc && dladdr((void *)imp, &info) != 0 &&
            info.dli_fbase == base) {
          *start = imp;
          name =
              [NSString stringWithFormat:@"%c[%s %s]", meta ? '+' : '-', class_getName(classes[c]),
                                         sel_getName(method_getName(methods[m]))];
        }
      }
      free((void *)methods);
    }
  }
  free((void *)classes);
  return name;
}

/* One line a frame: the library, the offset in it that a symbolizer reads,
 * and the nearest function or method with the distance from its start. */
static NSArray *DescribeFrames(void **frames, int count)
{
  NSMutableArray *lines = [NSMutableArray array];
  for (int i = 0; i < count; i++) {
    Dl_info info;
    if (dladdr(frames[i], &info) == 0) {
      [lines addObject:[NSString stringWithFormat:@"%2d ? %p", i, frames[i]]];
      continue;
    }
    uintptr_t start = info.dli_sname != NULL ? (uintptr_t)info.dli_saddr : 0;
    NSString *name = MethodAt(frames[i], info.dli_fbase, &start);
    if (name == nil && info.dli_sname != NULL) {
      name = [NSString stringWithUTF8String:info.dli_sname];
    }
    NSString *library = [[NSString stringWithUTF8String:info.dli_fname ?: "?"] lastPathComponent];
    NSString *line = [NSString
        stringWithFormat:@"%2d %@ +0x%lx", i, library,
                         (unsigned long)((uintptr_t)frames[i] - (uintptr_t)info.dli_fbase)];
    if (name != nil) {
      line = [line stringByAppendingFormat:@" %@ + %lu", name,
                                           (unsigned long)((uintptr_t)frames[i] - start)];
    }
    [lines addObject:line];
  }
  return lines;
}

/* Asks the main thread for its stack and waits a moment for it. */
static NSArray *MainThreadStack(pthread_t main)
{
  int fds[2];
  NSArray *stack = @[];
  if (pipe(fds) != 0) {
    return stack;
  }
  fcntl(fds[1], F_SETFL, O_NONBLOCK);
  pthread_mutex_lock(&StackLock);
  StackFrameCount = 0;
  StackDoneFD = fds[1];
  if (pthread_kill(main, SIGPROF) == 0) {
    struct pollfd done = { fds[0], POLLIN, 0 };
    if (poll(&done, 1, StackWaitMilliseconds) == 1) {
      stack = DescribeFrames(StackFrames, StackFrameCount);
    }
  }
  StackDoneFD = -1;
  pthread_mutex_unlock(&StackLock);
  close(fds[0]);
  close(fds[1]);
  return stack;
}

#endif

@implementation GWStallWatch {
  NSTimeInterval _threshold;
  GWStallReport _report;
  NSTimer *_beat;
  NSThread *_watcher;
  NSCondition *_wake;
  BOOL _running;
  /* Main thread turns, counted by the timer and read by the watcher. */
  volatile unsigned long _turns;
#if GW_STALL_STACKS
  pthread_t _main;
#endif
}

- (instancetype)initWithThreshold:(NSTimeInterval)threshold report:(GWStallReport)report
{
  self = [super init];
  if (self != nil) {
    _threshold = threshold;
    _report = [report copy];
    _wake = [[NSCondition alloc] init];
  }
  return self;
}

- (BOOL)start
{
  if (_beat != nil) {
    return NO;
  }
#if GW_STALL_STACKS
  _main = pthread_self();
  struct sigaction handler;
  handler.sa_handler = TakeStack;
  sigemptyset(&handler.sa_mask);
  handler.sa_flags = SA_RESTART;
  sigaction(SIGPROF, &handler, NULL);
  /* The unwinder loads what it needs on its first walk, which must not
   * happen inside the handler. */
  struct StackWalk warm = { StackFrames, 0, 0 };
  _Unwind_Backtrace(CollectFrame, &warm);
#endif
  _beat = [NSTimer timerWithTimeInterval:_threshold / ChecksPerThreshold
                                  target:self
                                selector:@selector(beat:)
                                userInfo:nil
                                 repeats:YES];
  /* The modes the application's own loops run in: a menu, a drag or a
   * modal panel keeps the main thread turning. */
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_beat forMode:mode];
  }
  [_wake lock];
  _running = YES;
  [_wake unlock];
  _watcher = [[NSThread alloc] initWithTarget:self selector:@selector(watch:) object:nil];
  [_watcher start];
  return YES;
}

- (void)stop
{
  if (_beat == nil) {
    return;
  }
  [_beat invalidate];
  _beat = nil;
  [_wake lock];
  _running = NO;
  [_wake broadcast];
  /* The watcher reports nothing once stop has returned. */
  while (_watcher != nil) {
    [_wake wait];
  }
  [_wake unlock];
}

- (void)beat:(NSTimer *)timer
{
  __atomic_add_fetch(&_turns, 1, __ATOMIC_RELAXED);
}

- (void)watch:(id)unused
{
  @autoreleasepool {
    unsigned long seen = __atomic_load_n(&_turns, __ATOMIC_RELAXED);
    NSDate *since = [NSDate date];
    int reported = 0;
    [_wake lock];
    while (_running) {
      [_wake waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:_threshold / ChecksPerThreshold]];
      if (!_running) {
        break;
      }
      @autoreleasepool {
        unsigned long now = __atomic_load_n(&_turns, __ATOMIC_RELAXED);
        NSTimeInterval stalled = -[since timeIntervalSinceNow];
        if (now != seen) {
          if (reported > 0) {
            _report(stalled, nil);
          }
          seen = now;
          since = [NSDate date];
          reported = 0;
        }
        else if (reported < MostStacks && stalled >= _threshold * (1 + 2 * reported)) {
#if GW_STALL_STACKS
          _report(stalled, MainThreadStack(_main));
#else
          _report(stalled, @[]);
#endif
          reported++;
        }
      }
    }
    _watcher = nil;
    [_wake broadcast];
    [_wake unlock];
  }
}

+ (GWStallReport)logReport
{
  return ^(NSTimeInterval stalled, NSArray *stack) {
    if (stack == nil) {
      NSLog(@"Stall watch: the main thread was stalled for %.1f s", stalled);
      return;
    }
    NSLog(@"Stall watch: the main thread has not turned its run loop for %.1f s; its stack:\n%@",
          stalled, [stack componentsJoinedByString:@"\n"]);
  };
}

@end
