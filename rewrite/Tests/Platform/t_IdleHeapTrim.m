/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Freed memory goes back to the system when the application is idle, not
 * after every close (S-PLAT-650, Q-A-0221, Q-B-0081): requests are one
 * trim, made at the idle point of the run loop and not before, and the
 * call itself is glibc's only. */

#import "GWIdleHeapTrim.h"
#import "Testing.h"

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
    PASS(GWHeapTrimNow() == YES, "glibc has the call");
    PASS([GWIdleHeapTrim sharedTrimmer] == [GWIdleHeapTrim sharedTrimmer], "one shared trimmer");
    END_SET("the system call")
  }
  return 0;
}
