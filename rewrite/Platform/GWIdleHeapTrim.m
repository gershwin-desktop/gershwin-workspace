/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWIdleHeapTrim.h"

/* malloc_trim is glibc's; musl and the BSD libraries have none, and there
 * the request is a no-op (U-B-OS). */
#if defined(__GLIBC__)
#include <malloc.h>
#endif

BOOL GWHeapTrimNow(void)
{
#if defined(__GLIBC__)
  /* 0 keeps no padding at the top of the heap; also releases free pages
   * in the middle of it. */
  malloc_trim(0);
  return YES;
#else
  return NO;
#endif
}

BOOL GWLimitHeapArenas(void)
{
#if defined(__GLIBC__)
  return mallopt(M_ARENA_MAX, 2) == 1;
#else
  return NO;
#endif
}

static NSString *const GWIdleHeapTrimNotification = @"GWIdleHeapTrimNotification";

/* 1 while a thread trims; a trim asked for meanwhile is that one. */
static int TrimRunning;

@implementation GWIdleHeapTrim

+ (GWIdleHeapTrim *)sharedTrimmer
{
  static GWIdleHeapTrim *shared = nil;
  if (shared == nil) {
    shared = [[GWIdleHeapTrim alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _trimAction = [^{
      [GWIdleHeapTrim trimInBackground];
    } copy];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(idle:)
                                                 name:GWIdleHeapTrimNotification
                                               object:self];
  }
  return self;
}

- (void)dealloc
{
  /* A trim still waiting must not reach a freed trimmer. */
  [[NSNotificationQueue defaultQueue]
      dequeueNotificationsMatching:[NSNotification notificationWithName:GWIdleHeapTrimNotification
                                                                 object:self]
                      coalesceMask:NSNotificationCoalescingOnName |
                                   NSNotificationCoalescingOnSender];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

/* The trim walks every heap of the process, the threads' too: 0.2 seconds
 * with a large tree watched for the Git extension.  Made on the main
 * thread, it held up a click that came meanwhile (S-PLAT-651); on a thread
 * of its own it holds up only an allocation of the heap it is trimming. */
+ (void)trimInBackground
{
#if defined(__GLIBC__)
  if (__atomic_exchange_n(&TrimRunning, 1, __ATOMIC_SEQ_CST) == 0) {
    [NSThread detachNewThreadSelector:@selector(trimOnThread:) toTarget:self withObject:nil];
  }
#endif
}

+ (void)trimOnThread:(id)unused
{
  @autoreleasepool {
    GWHeapTrimNow();
  }
  __atomic_store_n(&TrimRunning, 0, __ATOMIC_SEQ_CST);
}

- (void)requestTrim
{
  /* Coalesced: any number of requests before the idle point are one. */
  [[NSNotificationQueue defaultQueue]
      enqueueNotification:[NSNotification notificationWithName:GWIdleHeapTrimNotification
                                                        object:self]
             postingStyle:NSPostWhenIdle
             coalesceMask:NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender
                 forModes:nil];
}

- (void)idle:(NSNotification *)note
{
  void (^action)(void) = _trimAction;
  if (action != nil) {
    action();
  }
}

@end
