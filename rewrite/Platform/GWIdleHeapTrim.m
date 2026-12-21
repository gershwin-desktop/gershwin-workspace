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

static NSString *const GWIdleHeapTrimNotification = @"GWIdleHeapTrimNotification";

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
      GWHeapTrimNow();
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
