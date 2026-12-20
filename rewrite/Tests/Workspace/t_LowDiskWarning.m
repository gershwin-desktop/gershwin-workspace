/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The warning about a nearly full startup disk (S-DESK-049): when it
 * comes and its wording. */

#include "GWLowDiskWarning.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-049 low disk space")
  unsigned long long size = 254ULL * 1024 * 1024 * 1024;
  unsigned long long free = 5881ULL * 1024 * 1024 + 1000;
  PASS_EQUAL(GWLowDiskText(size, free),
             @"The startup disk has less than 3% free space.\n\nOnly 2.3% (5881 MB) available.",
             "the text names the share and the megabytes left");
  PASS(GWLowDiskText(size, size / 10) == nil, "a disk with room left gets no warning");
  PASS(GWLowDiskText(0, 0) == nil, "nor does a disk that reports no size");

  END_SET("S-DESK-049 low disk space")

  [pool release];
  return 0;
}
