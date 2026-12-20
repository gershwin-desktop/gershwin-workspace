/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The remaining time of a copy is worded in coarse steps (Q-A-0121). */

#include "GWOperationsProgress.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0121 remaining time in five-second steps")
  PASS_EQUAL(GWRemainingTimeText(1), @"About 5 seconds", "under five seconds reads five");
  PASS_EQUAL(GWRemainingTimeText(5), @"About 5 seconds", "exactly five");
  PASS_EQUAL(GWRemainingTimeText(6), @"About 10 seconds", "rounds up to the next step");
  PASS_EQUAL(GWRemainingTimeText(23.4), @"About 25 seconds", "a fraction rounds up too");
  PASS_EQUAL(GWRemainingTimeText(24), GWRemainingTimeText(21),
             "seconds within one step read the same");
  PASS_EQUAL(GWRemainingTimeText(55), @"About 55 seconds", "the last step before a minute");
  PASS_EQUAL(GWRemainingTimeText(0), @"About 5 seconds", "nothing left still reads five");
  END_SET("Q-A-0121 remaining time in five-second steps")

  [pool release];
  return 0;
}
