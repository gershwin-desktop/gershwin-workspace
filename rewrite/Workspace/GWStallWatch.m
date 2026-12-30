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
#if defined(__NetBSD__) && (defined(__x86_64__) || defined(__aarch64__))
/* The unwinder stops at the system calls of NetBSD's C library, which
 * carry no unwind tables, and a stalled main thread is most often in one.
 * The words of its stack are kept as well and those that are return
 * addresses are listed after what the unwinder found. */
#include <stdint.h>
#include <string.h>
#include <ucontext.h>
#define GW_STALL_STACK_SCAN 1
#endif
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

#if GW_STALL_STACK_SCAN
enum { MaxScanWords = 4096 };
static uintptr_t ScanWords[MaxScanWords];
static volatile int ScanWordCount;
/* Where the main thread's stack ends; nothing is read without it. */
static uintptr_t StackEnd;
#endif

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
#if GW_STALL_STACK_SCAN
static void TakeStack(int number, siginfo_t *information, void *context)
#else
static void TakeStack(int number)
#endif
{
  int saved = errno;
  struct StackWalk walk = { StackFrames, 0, 1 };
  _Unwind_Backtrace(CollectFrame, &walk);
  StackFrameCount = walk.count;
#if GW_STALL_STACK_SCAN
  int words = 0;
  if (context != NULL && StackEnd != 0) {
    uintptr_t at = (uintptr_t)_UC_MACHINE_SP((ucontext_t *)context);
    at &= ~(uintptr_t)(sizeof(uintptr_t) - 1);
    for (; at < StackEnd && words < MaxScanWords; at += sizeof(uintptr_t)) {
      ScanWords[words++] = *(const uintptr_t *)at;
    }
  }
  ScanWordCount = words;
#endif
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

#if GW_STALL_STACK_SCAN
/* Whether the code before an address is a call, which makes the address
 * one that a call returns to. */
static BOOL FollowsCall(uintptr_t address, const void *base)
{
  if (address < (uintptr_t)base + 8) {
    return NO;
  }
#if defined(__x86_64__)
  const unsigned char *b = (const unsigned char *)address;
  if (b[-5] == 0xE8) {
    return YES;
  }
  /* An indirect call: FF with /2, in its lengths with and without a
   * displacement. */
  static const int lengths[] = { 2, 3, 6, 7 };
  for (unsigned i = 0; i < sizeof(lengths) / sizeof(lengths[0]); i++) {
    if (b[-lengths[i]] == 0xFF && (b[-lengths[i] + 1] & 0x38) == 0x10) {
      return YES;
    }
  }
  return NO;
#else
  uint32_t code;
  if ((address & 3) != 0) {
    return NO;
  }
  memcpy(&code, (const void *)(address - 4), sizeof(code));
  /* BL, or BLR. */
  return (code & 0xFC000000u) == 0x94000000u || (code & 0xFFFFFC1Fu) == 0xD63F0000u;
#endif
}

/* The return addresses among the words taken from the stack that the
 * unwinder did not give: the callers it could not reach, in their order,
 * and now and then a call that returned long ago. */
static NSArray *DescribeScannedWords(void **frames, int count)
{
  void *found[MaxFrames];
  int foundCount = 0;
  int words = ScanWordCount;
  for (int w = 0; w < words && foundCount < MaxFrames; w++) {
    uintptr_t word = ScanWords[w];
    Dl_info info;
    BOOL known = NO;
    for (int i = 0; i < count && !known; i++) {
      known = frames[i] == (void *)word;
    }
    for (int i = 0; i < foundCount && !known; i++) {
      known = found[i] == (void *)word;
    }
    if (known || word < 4096 || dladdr((void *)word, &info) == 0 || info.dli_fbase == NULL ||
        !FollowsCall(word, info.dli_fbase)) {
      continue;
    }
    found[foundCount++] = (void *)word;
  }
  if (foundCount == 0) {
    return @[];
  }
  NSMutableArray *lines =
      [NSMutableArray arrayWithObject:@"   return addresses further up the stack:"];
  [lines addObjectsFromArray:DescribeFrames(found, foundCount)];
  return lines;
}
#endif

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
#if GW_STALL_STACK_SCAN
      stack = [stack arrayByAddingObjectsFromArray:DescribeScannedWords(StackFrames,
                                                                        StackFrameCount)];
#endif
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
  sigemptyset(&handler.sa_mask);
#if GW_STALL_STACK_SCAN
  handler.sa_sigaction = TakeStack;
  handler.sa_flags = SA_RESTART | SA_SIGINFO;
  pthread_attr_t attributes;
  if (pthread_getattr_np(_main, &attributes) == 0) {
    void *lowest = NULL;
    size_t size = 0;
    if (pthread_attr_getstack(&attributes, &lowest, &size) == 0 && lowest != NULL) {
      StackEnd = (uintptr_t)lowest + size;
    }
    pthread_attr_destroy(&attributes);
  }
#else
  handler.sa_handler = TakeStack;
  handler.sa_flags = SA_RESTART;
#endif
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
