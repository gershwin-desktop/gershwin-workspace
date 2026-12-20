/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockAppControl.h"
#import <GWPlatform/GWPlatform.h>

const NSTimeInterval GWDockQuitGraceInterval = 5.0;

NSArray *GWDockWindowIDsOfProcesses(NSArray *windows, NSSet *pids)
{
  NSMutableArray *ids = [NSMutableArray array];
  for (GWClientWindow *window in windows) {
    if ([pids containsObject:@(window.pid)]) {
      [ids addObject:@(window.windowID)];
    }
  }
  return ids;
}
