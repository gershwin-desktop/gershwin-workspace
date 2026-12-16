/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which windows belong to which application, the scan's back-off, the
 * process table and process exit (S-PLAT-502 to S-PLAT-507). */

#import "GWApplicationWindows.h"
#import "GWWindowServer.h"
#import "Testing.h"
#include <unistd.h>

static GWClientWindow *Window(NSString *windowClass, NSString *instance, int pid, NSString *title)
{
  return [[[GWClientWindow alloc] initWithID:1
                                       title:title
                                       class:windowClass
                                    instance:instance
                                         pid:pid
                                      hidden:NO
                                skipsTaskbar:NO
                                      mapped:YES] autorelease];
}

static void RunFor(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (!done() && [limit timeIntervalSinceNow] > 0) {
    @autoreleasepool {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
  }
}

static NSTask *Sleeper(NSString *seconds)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];

  [task setLaunchPath:@"/bin/sleep"];
  [task setArguments:@[ seconds ]];
  [task launch];
  return task;
}

int main(void)
{
  @autoreleasepool {
    START_SET("window ownership (S-PLAT-502, S-PLAT-503)")
    {
      GWApplicationMatcher *editor =
          [[[GWApplicationMatcher alloc] initWithBundleName:@"Text Edit"
                                              windowClasses:@[ @"gedit" ]] autorelease];
      GWApplicationMatcher *terminal =
          [[[GWApplicationMatcher alloc] initWithBundleName:@"Terminal"
                                              windowClasses:nil] autorelease];
      GWApplicationMatcher *gedit =
          [[[GWApplicationMatcher alloc] initWithBundleName:@"gedit"
                                              windowClasses:nil] autorelease];
      NSArray *all = @[ editor, terminal ];
      NSSet *pids = [NSSet setWithObjects:@100, @101, nil];

      PASS([GWNormalizedApplicationName(@"Text_Edit-App ") isEqual:@"texteditapp"],
           "names compare without case, spaces, hyphens and underscores");
      PASS([editor ownsWindow:Window(@"Other", @"other", 101, @"") processes:pids others:all],
           "a window of a process the application started is its own");
      PASS(![editor ownsWindow:Window(@"TextEdit", @"textedit", 999, @"")
                     processes:pids
                        others:all],
           "a known process decides, whatever the class says");
      PASS([editor ownsWindow:Window(@"TEXT-EDIT", @"x", 0, @"") processes:pids others:all],
           "without a process, the class names the application");
      PASS([editor ownsWindow:Window(@"Gedit", @"gedit", 0, @"") processes:[NSSet set] others:all],
           "or a class the bundle declares for a wrapper");
      PASS((![editor ownsWindow:Window(@"Gedit", @"gedit", 0, @"")
                      processes:[NSSet set]
                         others:@[ editor, gedit ]]),
           "but never a class that names another known bundle");
      PASS(![editor ownsWindow:Window(@"Workspace", @"workspace", 0, @"Text Edit")
                     processes:[NSSet set]
                        others:all],
           "a title alone never identifies a window (a viewer of a volume named so)");
      PASS([GWApplicationMatcher uniqueMatcherForWindow:Window(@"Terminal", @"terminal", 0, @"")
                                          amongMatchers:all] == terminal,
           "adoption takes the one bundle whose class fits (S-PLAT-504)");
      PASS(([GWApplicationMatcher uniqueMatcherForWindow:Window(@"gedit", @"gedit", 0, @"")
                                           amongMatchers:@[ editor, gedit ]] == nil),
           "and none when several fit");
      PASS([GWApplicationMatcher uniqueMatcherForWindow:Window(@"xterm", @"xterm", 0, @"")
                                          amongMatchers:all] == nil,
           "or none does");
    }
    END_SET("window ownership (S-PLAT-502, S-PLAT-503)")

    START_SET("scan back-off (S-PLAT-505)")
    {
      GWScanSchedule *schedule = [[[GWScanSchedule alloc] initWithFirstDelay:0.5] autorelease];
      NSMutableArray *delays = [NSMutableArray array];
      NSTimeInterval delay;
      while ((delay = [schedule nextDelay]) >= 0 && [delays count] < 100) {
        [delays addObject:@(delay)];
      }
      PASS([[delays objectAtIndex:0] doubleValue] == 0.5 &&
               [[delays objectAtIndex:1] doubleValue] == 1.0 &&
               [[delays objectAtIndex:4] doubleValue] == 8.0,
           "the delay doubles");
      PASS([[delays lastObject] doubleValue] == 10.0, "to a cap of ten seconds");
      PASS([delays count] == 20, "and the scan gives up after twenty attempts");
    }
    END_SET("scan back-off (S-PLAT-505)")

    START_SET("process table (S-PLAT-507)")
    {
      GWProcessTree *fixture = [[[GWProcessTree alloc] initWithParents:@{
        @10 : @1,
        @11 : @10,
        @12 : @11,
        @13 : @1,
        @14 : @14
      }] autorelease];
      GWProcessTree *live = [GWProcessTree currentTree];
      NSTask *child = Sleeper(@"5");

      PASS([[fixture processesStartedBy:10] isEqual:([NSSet setWithObjects:@10, @11, @12, nil])],
           "a process and every process below it");
      PASS([[fixture processesStartedBy:14] isEqual:[NSSet setWithObject:@14]],
           "a cycle in a table read mid-change ends");
      PASS([fixture parentOfPid:99] == 0, "a missing process is no record, not an error");
#if defined(__linux__) || defined(__FreeBSD__) || defined(__OpenBSD__)
      PASS([live parentOfPid:getpid()] == getppid(), "the live table knows this process's parent");
      PASS([[[GWProcessTree currentTree] processesStartedBy:getpid()]
               containsObject:@([child processIdentifier])],
           "and the processes it started");
#endif
      [child terminate];
      [child waitUntilExit];
    }
    END_SET("process table (S-PLAT-507)")

    START_SET("running process (S-PLAT-506)")
    {
      /* NSTask reaps every child of the process, so one that exits never
       * lingers as a zombie that kill(pid, 0) would still find. */
      NSTask *task = Sleeper(@"0.1");
      int pid = [task processIdentifier];

      PASS([GWProcessTree processIsRunning:getpid()], "this process is running");
      PASS([GWProcessTree processIsRunning:pid], "a started child is running");
      PASS(![GWProcessTree processIsRunning:0], "no process 0 is reported");
      RunFor(5.0, ^BOOL {
        return ![GWProcessTree processIsRunning:pid];
      });
      PASS(![GWProcessTree processIsRunning:pid], "a child that exited has ended");
      [task waitUntilExit];
    }
    END_SET("running process (S-PLAT-506)")

    START_SET("process exit (S-PLAT-506)")
    {
      __block int fired = 0;
      __block BOOL onMain = NO;
      NSTask *task = Sleeper(@"0.2");
      GWProcessWatch *watch = [GWProcessWatch watchProcess:[task processIdentifier]
                                                   handler:^(int pid) {
                                                     fired++;
                                                     onMain = [NSThread isMainThread];
                                                   }];
#if defined(__linux__)
      PASS([[watch mechanism] isEqual:@"pidfd"] || [[watch mechanism] isEqual:@"poll"],
           "Linux waits on a process descriptor where the kernel has one");
#endif
      RunFor(3, ^BOOL {
        return fired > 0;
      });
      RunFor(0.3, ^BOOL {
        return NO;
      });
      PASS(fired == 1 && onMain, "the handler runs once, on the main thread");
      [task waitUntilExit];

      fired = 0;
      task = Sleeper(@"0.2");
      watch = [GWProcessWatch watchProcess:[task processIdentifier]
                                   handler:^(int pid) {
                                     fired++;
                                   }];
      [watch cancel];
      RunFor(0.8, ^BOOL {
        return NO;
      });
      PASS(fired == 0, "never after being cancelled");
      [task waitUntilExit];

      fired = 0;
      {
        __block int first = 0;
        task = Sleeper(@"0.2");
        [GWProcessWatch watchProcess:[task processIdentifier]
                             handler:^(int pid) {
                               first++;
                             }];
        [GWProcessWatch watchProcess:[task processIdentifier]
                             handler:^(int pid) {
                               fired++;
                             }];
        RunFor(3, ^BOOL {
          return fired > 0;
        });
        PASS(fired == 1 && first == 0, "a second watch of one process replaces the first");
        [task waitUntilExit];
      }
    }
    END_SET("process exit (S-PLAT-506)")
  }
  return 0;
}
