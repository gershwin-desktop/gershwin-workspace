/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0048: a process that has ended but not been reaped (a zombie) must
 * not keep a launch alive.  Launchers and wrappers start the program and
 * exit; if their parent does not wait for them, they linger in the table. */

#import "GWApplicationWindows.h"
#import "Testing.h"
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0048 zombies do not count as running")
  {
    int pid = fork();
    int status = 0;

    if (pid == 0) {
      _exit(0);
    }
    PASS(pid > 0, "a child was started");
    /* Give it time to exit; it stays in the table until it is waited for. */
    usleep(300000);
    PASS(![GWProcessTree processIsRunning:pid],
         "a child that exited but has not been reaped is not running");
    waitpid(pid, &status, 0);
    PASS(![GWProcessTree processIsRunning:pid], "and neither is a reaped one");
  }
  END_SET("Q-B-0048 zombies do not count as running")

  START_SET("Q-B-0048 a live child counts")
  {
    int pid = fork();
    int status = 0;

    if (pid == 0) {
      sleep(5);
      _exit(0);
    }
    PASS([GWProcessTree processIsRunning:pid], "a live child is running");
    PASS([[[GWProcessTree currentTree] processesStartedBy:getpid()]
             containsObject:@(pid)],
         "and is among the processes this one started");
    kill(pid, SIGKILL);
    waitpid(pid, &status, 0);
  }
  END_SET("Q-B-0048 a live child counts")

  START_SET("Q-B-0161 processes are named for the name check")
  {
    NSDictionary *own = [GWProcessTree processNamesOfUser:(int)getuid()];
    NSString *mine = [own objectForKey:@(getpid())];

    PASS([mine length] > 0 && [mine length] <= 15,
         "this process has a name of at most 15 characters");
    PASS([[GWProcessTree processNamesOfUser:-1] count] >= [own count],
         "all users' processes include the user's own");
  }
  END_SET("Q-B-0161 processes are named for the name check")

  [pool release];
  return 0;
}
