/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0043, S-VIEW-339: the open animation plays only once the open is
 * committed; folders have the birth animation of their own windows. */

#include "GWOpenAnimation.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0043 open animation gate")
  PASS(GWOpenAnimationPlays(NO, YES), "a committed document open animates");
  PASS(!GWOpenAnimationPlays(NO, NO), "a cancelled, asked-about or failed open does not");
  PASS(!GWOpenAnimationPlays(YES, YES), "a folder has its window's own animation");
  PASS(!GWOpenAnimationPlays(YES, NO), "nor does a folder that failed");
  END_SET("Q-B-0043 open animation gate")

  [pool drain];
  return 0;
}
