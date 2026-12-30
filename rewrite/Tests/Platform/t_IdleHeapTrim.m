/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Freed memory goes back to the system when the application is idle, not
 * after every close (S-PLAT-650, Q-A-0221, Q-B-0081): requests are one
 * trim, made at the idle point of the run loop and not before, and the
 * call itself is glibc's only.  The call walks the whole heap, so it is
 * made on a thread of its own, never on the main thread (S-PLAT-651). */

#import "GWIdleHeapTrim.h"
#import "Testing.h"

#if defined(__GLIBC__)
#include <dlfcn.h>

/* Every trim of the process comes here first, so the test sees the thread
 * it is made on. */
static int trimsOnMain;
static int trimsElsewhere;

int malloc_trim(size_t pad)
{
  static int (*real)(size_t);
  if (real == NULL) {
    real = (int (*)(size_t))dlsym(RTLD_NEXT, "malloc_trim");
  }
  if ([NSThread isMainThread]) {
    __atomic_add_fetch(&trimsOnMain, 1, __ATOMIC_SEQ_CST);
  }
  else {
    __atomic_add_fetch(&trimsElsewhere, 1, __ATOMIC_SEQ_CST);
  }
  return real != NULL ? real(pad) : 0;
}
#endif

static void Spin(NSTimeInterval seconds)
{
  /* A timer keeps the loop running; the idle point comes between its turns. */
  [NSTimer scheduledTimerWithTimeInterval:seconds / 4
                                   target:[NSNull null]
                                 selector:@selector(self)
                                 userInfo:nil
                                  repeats:YES];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  @autoreleasepool {
    START_SET("idle trim")
    __block int trims = 0;
    GWIdleHeapTrim *trimmer = [[[GWIdleHeapTrim alloc] init] autorelease];
    trimmer.trimAction = ^{
      trims++;
    };
    [trimmer requestTrim];
    [trimmer requestTrim];
    [trimmer requestTrim];
    PASS(trims == 0, "a request does not trim at once");
    Spin(0.3);
    PASS(trims == 1, "three requests before the idle point are one trim (%d)", trims);
    Spin(0.3);
    PASS(trims == 1, "no request, no trim: nothing polls (%d)", trims);
    [trimmer requestTrim];
    Spin(0.3);
    PASS(trims == 2, "a later request trims again (%d)", trims);
    [trimmer requestTrim];
    trimmer = nil;
    END_SET("idle trim")

    START_SET("the system call")
    /* Make freed memory the call can give back, then trim for real. */
    NSMutableArray *blocks = [NSMutableArray array];
    for (int i = 0; i < 2000; i++) {
      [blocks addObject:[NSMutableData dataWithLength:20000]];
    }
    [blocks removeAllObjects];
#if defined(__GLIBC__)
    PASS(GWHeapTrimNow() == YES, "glibc has the call");
#else
    PASS(GWHeapTrimNow() == NO, "no other C library has the call, and the trim says so");
#endif
    PASS([GWIdleHeapTrim sharedTrimmer] == [GWIdleHeapTrim sharedTrimmer], "one shared trimmer");
    END_SET("the system call")

#if defined(__GLIBC__)
    START_SET("S-PLAT-651 the trim is made off the main thread")
    trimsOnMain = 0;
    trimsElsewhere = 0;
    [[GWIdleHeapTrim sharedTrimmer] requestTrim];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while (__atomic_load_n(&trimsOnMain, __ATOMIC_SEQ_CST) +
                   __atomic_load_n(&trimsElsewhere, __ATOMIC_SEQ_CST) ==
               0 &&
           [limit timeIntervalSinceNow] > 0) {
      Spin(0.1);
    }
    PASS(trimsElsewhere == 1, "the idle trim is made (%d off the main thread)", trimsElsewhere);
    PASS(trimsOnMain == 0, "and not on the main thread (%d on it)", trimsOnMain);
    END_SET("S-PLAT-651 the trim is made off the main thread")
#endif
  }
  return 0;
}
