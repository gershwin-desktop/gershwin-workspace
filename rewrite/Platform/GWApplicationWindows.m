/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWApplicationWindows.h"

#import "GWWindowServer.h"
#import <AppKit/NSApplication.h> /* the modal run loop modes */

#include <errno.h>
#include <signal.h>
#include <unistd.h>

#if defined(__linux__)
#include <poll.h>
#include <sys/syscall.h>
#elif defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
#include <sys/event.h>
#include <sys/time.h>
#include <sys/types.h>
#define GW_HAVE_KQUEUE 1
#elif defined(_WIN32)
#include <windows.h>
#endif

NSString *GWNormalizedApplicationName(NSString *name)
{
  NSMutableString *result = [NSMutableString string];
  NSString *lower = [name lowercaseString];
  NSUInteger i;

  for (i = 0; i < [lower length]; i++) {
    unichar c = [lower characterAtIndex:i];
    if (c != ' ' && c != '-' && c != '_') {
      [result appendFormat:@"%C", c];
    }
  }
  return result;
}

@implementation GWApplicationMatcher {
  NSSet *_names; /* normalized bundle name and declared classes */
}

- (instancetype)initWithBundleName:(NSString *)name windowClasses:(NSArray *)classes
{
  NSMutableSet *names = [NSMutableSet set];

  self = [super init];
  if (self != nil) {
    _bundleName = [name copy];
    if ([name length] > 0) {
      [names addObject:GWNormalizedApplicationName(name)];
    }
    for (NSString *declared in classes) {
      if ([declared length] > 0) {
        [names addObject:GWNormalizedApplicationName(declared)];
      }
    }
    _names = names;
  }
  return self;
}

- (BOOL)matchesClassOfWindow:(GWClientWindow *)window
{
  NSString *instance = GWNormalizedApplicationName([window windowInstance]);
  NSString *windowClass = GWNormalizedApplicationName([window windowClass]);

  return ([instance length] > 0 && [_names containsObject:instance]) ||
         ([windowClass length] > 0 && [_names containsObject:windowClass]);
}

- (BOOL)ownsWindow:(GWClientWindow *)window processes:(NSSet *)pids others:(NSArray *)others
{
  if ([pids count] > 0 && [window pid] > 0) {
    return [pids containsObject:@([window pid])];
  }
  if (![self matchesClassOfWindow:window]) {
    return NO;
  }
  NSString *mine = GWNormalizedApplicationName(_bundleName);
  NSString *instance = GWNormalizedApplicationName([window windowInstance]);
  NSString *windowClass = GWNormalizedApplicationName([window windowClass]);

  if ([instance isEqual:mine] || [windowClass isEqual:mine]) {
    return YES;
  }
  /* Matched only through a declared class: a class that names another
   * known bundle is that bundle's. */
  for (GWApplicationMatcher *other in others) {
    NSString *theirs = GWNormalizedApplicationName([other bundleName]);
    if (other != self && ([instance isEqual:theirs] || [windowClass isEqual:theirs])) {
      return NO;
    }
  }
  return YES;
}

+ (GWApplicationMatcher *)uniqueMatcherForWindow:(GWClientWindow *)window
                                   amongMatchers:(NSArray *)matchers
{
  GWApplicationMatcher *found = nil;

  for (GWApplicationMatcher *matcher in matchers) {
    if ([matcher matchesClassOfWindow:window]) {
      if (found != nil) {
        return nil;
      }
      found = matcher;
    }
  }
  return found;
}

@end

const NSTimeInterval GWScanDelayCap = 10.0;
const NSUInteger GWScanAttemptLimit = 20;

@implementation GWScanSchedule {
  NSTimeInterval _delay;
}

- (instancetype)initWithFirstDelay:(NSTimeInterval)delay
{
  self = [super init];
  if (self != nil) {
    _delay = delay > 0 ? delay : 0.25;
  }
  return self;
}

- (NSTimeInterval)nextDelay
{
  NSTimeInterval delay = _delay;

  /* An application that never shows a window would otherwise be scanned
   * for the whole session. */
  if (_attempts >= GWScanAttemptLimit) {
    return -1;
  }
  _attempts++;
  _delay = MIN(_delay * 2, GWScanDelayCap);
  return MIN(delay, GWScanDelayCap);
}

@end

#pragma mark Process watch (S-PLAT-506)

static NSMutableDictionary *activeWatches; /* pid -> watch, main thread only */

@implementation GWProcessWatch {
  void (^_handler)(int);
  BOOL _cancelled;
  BOOL _fired;
  int _wakeup[2]; /* closing the write end stops the waiting thread */
  NSTimer *_timer;
#if defined(_WIN32)
  HANDLE _process;
#endif
}

+ (GWProcessWatch *)watchProcess:(int)pid handler:(void (^)(int))handler
{
  GWProcessWatch *watch;

  if (activeWatches == nil) {
    activeWatches = [[NSMutableDictionary alloc] init];
  }
  [[activeWatches objectForKey:@(pid)] cancel];
  watch = [[GWProcessWatch alloc] initWithPid:pid handler:handler];
  [activeWatches setObject:watch forKey:@(pid)];
  [watch start];
  return watch;
}

- (instancetype)initWithPid:(int)pid handler:(void (^)(int))handler
{
  self = [super init];
  if (self != nil) {
    _pid = pid;
    _handler = [handler copy];
    _wakeup[0] = _wakeup[1] = -1;
  }
  return self;
}

- (int)kernelHandle
{
#if defined(__linux__) && defined(SYS_pidfd_open)
  int fd = (int)syscall(SYS_pidfd_open, _pid, 0);
  if (fd >= 0) {
    _mechanism = @"pidfd";
  }
  return fd;
#elif defined(GW_HAVE_KQUEUE)
  int kq = kqueue();
  struct kevent change;

  if (kq < 0) {
    return -1;
  }
  EV_SET(&change, _pid, EVFILT_PROC, EV_ADD | EV_ONESHOT, NOTE_EXIT, 0, NULL);
  if (kevent(kq, &change, 1, NULL, 0, NULL) < 0) {
    close(kq);
    return -1;
  }
  _mechanism = @"kqueue";
  return kq;
#else
  return -1;
#endif
}

- (void)start
{
  int handle = -1;

#if !defined(_WIN32)
  if (pipe(_wakeup) == 0) {
    handle = [self kernelHandle];
  }
  if (handle >= 0) {
    [NSThread detachNewThreadSelector:@selector(waitOnHandle:) toTarget:self withObject:@(handle)];
    return;
  }
  if (_wakeup[0] >= 0) {
    close(_wakeup[0]);
    close(_wakeup[1]);
    _wakeup[0] = _wakeup[1] = -1;
  }
#else
  _process = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)_pid);
#endif
  _mechanism = @"poll";
  _timer = [NSTimer timerWithTimeInterval:1.0
                                   target:self
                                 selector:@selector(poll:)
                                 userInfo:nil
                                  repeats:YES];
  [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
  [self poll:nil];
}

- (BOOL)processIsGone
{
#if defined(_WIN32)
  return _process == NULL || WaitForSingleObject(_process, 0) == WAIT_OBJECT_0;
#else
  return kill(_pid, 0) != 0 && errno == ESRCH;
#endif
}

- (void)poll:(NSTimer *)timer
{
  if ([self processIsGone]) {
    [self fire];
  }
}

- (void)waitOnHandle:(NSNumber *)handleNumber
{
  int handle = [handleNumber intValue];
  int wakeup = _wakeup[0];
  BOOL exited = NO;

  @autoreleasepool {
#if defined(__linux__)
    struct pollfd fds[2] = { { handle, POLLIN, 0 }, { wakeup, POLLIN, 0 } };
    while (poll(fds, 2, -1) < 0 && errno == EINTR) {
    }
    exited = (fds[0].revents & POLLIN) != 0;
#elif defined(GW_HAVE_KQUEUE)
    struct kevent change, event;
    int n;

    EV_SET(&change, wakeup, EVFILT_READ, EV_ADD, 0, 0, NULL);
    kevent(handle, &change, 1, NULL, 0, NULL);
    do {
      n = kevent(handle, NULL, 0, &event, 1, NULL);
    } while (n < 0 && errno == EINTR);
    exited = (n == 1 && event.filter == EVFILT_PROC);
#endif
    close(handle);
    close(wakeup);
    if (exited) {
      [self performSelectorOnMainThread:@selector(fire)
                             withObject:nil
                          waitUntilDone:NO
                                  modes:@[
                                    NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                    NSEventTrackingRunLoopMode
                                  ]];
    }
  }
}

- (void)fire
{
  if (_cancelled || _fired) {
    return;
  }
  _fired = YES;
  [self stop];
  if ([activeWatches objectForKey:@(_pid)] == self) {
    [activeWatches removeObjectForKey:@(_pid)];
  }
  _handler(_pid);
}

- (void)stop
{
  [_timer invalidate];
  _timer = nil;
  if (_wakeup[1] >= 0) {
    close(_wakeup[1]);
    _wakeup[1] = -1;
  }
#if defined(_WIN32)
  if (_process != NULL) {
    CloseHandle(_process);
    _process = NULL;
  }
#endif
}

- (void)cancel
{
  _cancelled = YES;
  [self stop];
  if ([activeWatches objectForKey:@(_pid)] == self) {
    [activeWatches removeObjectForKey:@(_pid)];
  }
}

@end
