/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* SIGTERM and SIGINT end the application through the run loop, not from
 * inside the signal handler (S-SHELL-330, Q-B-0058): the handler only
 * writes to a pipe, and the action (the normal quit) runs on the main
 * thread's run loop with the number of the signal. */

#import "GWTerminationSignal.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <signal.h>
#include <unistd.h>

static int Seen[8];
static int SeenCount;
static BOOL OnRunLoop;

static void WaitFor(NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

int main(void)
{
  @autoreleasepool {
    START_SET("termination signals")
    GWTerminationSignal *listener = [[GWTerminationSignal alloc] init];
    [listener startWithAction:^(int number) {
      Seen[SeenCount++] = number;
      OnRunLoop = [NSThread isMainThread];
    }];
    kill(getpid(), SIGTERM);
    PASS(SeenCount == 0, "the handler itself runs no action");
    WaitFor(0.3);
    PASS(SeenCount == 1 && Seen[0] == SIGTERM,
         "SIGTERM reaches the action through the run loop (%d)", SeenCount);
    PASS(OnRunLoop, "on the main thread");
    kill(getpid(), SIGINT);
    WaitFor(0.3);
    PASS(SeenCount == 2 && Seen[1] == SIGINT,
         "SIGINT too, after the first: the listener is armed again");
    kill(getpid(), SIGTERM);
    kill(getpid(), SIGTERM);
    WaitFor(0.3);
    PASS(SeenCount >= 3, "more signals are still heard (%d)", SeenCount);
    int before = SeenCount;
    [listener stop];
    struct sigaction current;
    sigaction(SIGTERM, NULL, &current);
    PASS(current.sa_handler == SIG_DFL, "stopping gives the signal back its default");
    PASS(before == SeenCount, "nothing more after stopping");
    END_SET("termination signals")
  }
  return 0;
}
