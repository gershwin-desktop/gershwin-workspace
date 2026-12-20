/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerWindowRules.h"

BOOL GWViewerOpensSpatial(NSInteger storedShowToolbar, BOOL defaultSpatial)
{
  return storedShowToolbar < 0 ? defaultSpatial : storedShowToolbar == 0;
}

BOOL GWViewerPathIsOnGoneMount(NSString *path, NSArray *mounts)
{
  for (NSString *mount in mounts) {
    /* The root never goes; and a name that merely starts alike is not inside. */
    if ([mount isEqualToString:@"/"]) {
      continue;
    }
    if ([path isEqualToString:mount] || [path hasPrefix:[mount stringByAppendingString:@"/"]]) {
      return YES;
    }
  }
  return NO;
}
