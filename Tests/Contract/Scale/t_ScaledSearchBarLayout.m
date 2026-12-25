/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledSearchBarLayout.m - the search bar layout of
 * Viewers/t_SearchBarLayout.m with the scale factor this suite sets
 * (S-SRCH-017): no overlaps and one centre line at 1.5 as well. */

#import "SearchBarLayout.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  SBRun("Scale: search bar layout");
  [pool release];
  return 0;
}
