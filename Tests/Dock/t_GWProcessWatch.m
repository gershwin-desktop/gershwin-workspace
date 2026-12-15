/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWProcessWatch - a watch of a process's exit reports it once, and never
 * once it is cancelled, even when the exit was already on its way. */

#import "GWProcessMonitor.h"

#import "Testing.h"
#import <Foundation/Foundation.h>
#include <signal.h>

static NSTask *sleeper(void)
{
  NSTask *task = [[NSTask new] autorelease];

  [task setLaunchPath:@"/bin/sleep"];
  [task setArguments:[NSArray arrayWithObject:@"30"]];
  [task launch];
  return task;
}

static void runFor(NSTimeInterval seconds, int *until)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while ([end timeIntervalSinceNow] > 0 && (until == NULL || *until == 0)) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GWProcessMonitor *monitor = [GWProcessMonitor sharedMonitor];
  __block int heard = 0;
  __block pid_t heardPID = 0;
  GWProcessWatch *watch, *later;
  NSTask *task;

  PASS([monitor watchPID:0
                 handler:^(pid_t pid){
                 }] == nil,
       "no pid, no watch");

  task = sleeper();
  watch = [monitor watchPID:[task processIdentifier]
                    handler:^(pid_t pid) {
                      heard++;
                      heardPID = pid;
                    }];
  PASS([watch state] == GWProcessWatchWatching, "a new watch watches");
  kill([task processIdentifier], SIGKILL);
  runFor(3.0, &heard);
  PASS(heard == 1 && heardPID == [task processIdentifier], "the exit is reported with its pid");
  PASS([watch state] == GWProcessWatchExited, "and the watch has seen it");
  runFor(0.3, NULL);
  PASS(heard == 1, "only once");

  heard = 0;
  task = sleeper();
  watch = [monitor watchPID:[task processIdentifier]
                    handler:^(pid_t pid) {
                      heard++;
                    }];
  [watch cancel];
  PASS([watch state] == GWProcessWatchCancelled, "a cancelled watch is cancelled");
  kill([task processIdentifier], SIGKILL);
  runFor(1.0, &heard);
  PASS(heard == 0, "a cancelled watch hears of no exit");

  /* The exit is found on the monitor's thread and handed to the main thread;
   * the owner moves on before it arrives. */
  heard = 0;
  task = sleeper();
  watch = [monitor watchPID:[task processIdentifier]
                    handler:^(pid_t pid) {
                      heard++;
                    }];
  kill([task processIdentifier], SIGKILL);
  /* Longer than the monitor's pause between two looks. */
  [NSThread sleepForTimeInterval:1.5];
  [watch cancel];
  runFor(1.0, &heard);
  PASS(heard == 0, "an exit already on its way is not reported to a cancelled watch");

  /* Two registrations for the same process: the later one is told, and
   * giving up the earlier one does not take the later one's away. */
  heard = 0;
  task = sleeper();
  watch = [monitor watchPID:[task processIdentifier]
                    handler:^(pid_t pid) {
                      heard += 10;
                    }];
  later = [monitor watchPID:[task processIdentifier]
                    handler:^(pid_t pid) {
                      heard++;
                    }];
  [watch cancel];
  kill([task processIdentifier], SIGKILL);
  runFor(3.0, &heard);
  PASS(heard == 1, "the later watch of a process is told of its exit");
  PASS([later state] == GWProcessWatchExited, "and has seen it");

  [arp release];
  return 0;
}
