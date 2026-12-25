/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SearchBarLayout.m - the search bar of a folder window lays itself out
 * without overlaps on one centre line at any window width (S-SRCH-017);
 * see SearchBarLayout.h. */

#import "SearchBarLayout.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  SBRun("Viewers: search bar layout");
  [pool release];
  return 0;
}
