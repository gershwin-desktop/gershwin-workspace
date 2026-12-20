/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Hide and quit of applications that do not announce themselves
 * (S-PLAT-305, Q-B-0235, Q-B-0164). */

#include "GWDockAppControl.m"
#import <GWPlatform/GWPlatform.h>
#import "Testing.h"

static GWClientWindow *Win(unsigned long wid, int pid)
{
  return [[[GWClientWindow alloc] initWithID:wid
                                       title:@""
                                       class:@""
                                    instance:@""
                                         pid:pid
                                      hidden:NO
                                skipsTaskbar:NO
                                      mapped:YES] autorelease];
}

int main(void)
{
  CREATE_AUTORELEASE_POOL(pool);
  NSArray *all = @[ Win(1, 10), Win(2, 11), Win(3, 12), Win(4, 10) ];

  START_SET("S-PLAT-305 windows of an application")
  NSArray *ids = GWDockWindowIDsOfProcesses(all, [NSSet setWithObjects:@10, @11, nil]);
  PASS(([ids isEqual:@[ @1, @2, @4 ]]), "every window of the process and the ones it started");
  PASS([GWDockWindowIDsOfProcesses(all, [NSSet set]) count] == 0, "no process, no window");
  END_SET("S-PLAT-305 windows of an application")

  START_SET("Q-B-0164 quit deadline")
  PASS(GWDockQuitGraceInterval == 5.0, "five seconds to close the windows");
  END_SET("Q-B-0164 quit deadline")

  DESTROY(pool);
  return 0;
}
