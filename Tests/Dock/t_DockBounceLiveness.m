/* t_DockBounceLiveness.m - how often a bouncing Dock icon asks whether its
 * application is still alive, and which processes count as that application.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "Dock.h"
#import "GWProcessMonitor.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  /* --- the bounce animates at 30 frames per second, the process check
   *     does not run on every frame --- */
  PASS(DockBounceShouldCheckLiveness(100.0, 0.0),
       "the first frame of a bounce checks the process");
  PASS(DockBounceShouldCheckLiveness(100.0 + 1.0 / 30.0, 100.0) == NO,
       "the next frame does not scan the process table again");
  PASS(DockBounceShouldCheckLiveness(100.4, 100.0) == NO,
       "frames within half a second reuse the last answer");
  PASS(DockBounceShouldCheckLiveness(100.5, 100.0),
       "half a second later the process is checked again");

  /* --- process names match the application exactly --- */
  PASS(GWProcessNameMatches(@"TextEdit", @"TextEdit", 15),
       "a process named like the application matches");
  PASS(GWProcessNameMatches(@"textedit", @"TextEdit", 15),
       "case does not matter");
  PASS(GWProcessNameMatches(@"sh", @"Finish", 15) == NO,
       "a shell does not keep an application whose name contains sh bouncing");
  PASS(GWProcessNameMatches(@"chrome", @"Google Chrome", 15) == NO,
       "a part of the name is not the application");
  PASS(GWProcessNameMatches(@"", @"Terminal", 15) == NO,
       "a process without a name matches nothing");
  PASS(GWProcessNameMatches(@"SystemPreferen", @"SystemPreferences", 15) == NO,
       "a name shorter than the kernel limit is complete, not truncated");
  PASS(GWProcessNameMatches(@"SystemPreferenc", @"SystemPreferences", 15),
       "a name at the kernel limit matches the start of a longer application name");
  PASS(GWProcessNameMatches(@"SystemPreferenc", @"SystemXPreferences", 15) == NO,
       "a truncated name still has to be the start of the application name");

#if defined(__linux__)
  /* --- the process table scan by name finds this test and nothing for a
   * name no process has --- */
  {
    GWProcessMonitor *monitor = [GWProcessMonitor sharedMonitor];

    PASS([monitor processNamedAlive: @"t_DockBounceLiveness"],
         "a running process is found by its name");
    PASS([monitor processNamedAlive: @"no-such-process-name"] == NO,
         "a name no process has is not alive");
  }
#endif

  [arp release];
  return 0;
}
