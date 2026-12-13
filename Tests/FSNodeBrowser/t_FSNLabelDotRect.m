/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNLabelDotRect - a label's dot sits inside the lower right corner of
 * the icon it marks, in flipped views (the columns) as in unflipped ones,
 * and is sized to the icon. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect icon = NSMakeRect(10, 100, 16, 16);
  NSRect dot;

  /* Flipped: y grows downward, the bottom edge is the larger y. */
  dot = FSNLabelDotRect(icon, YES);
  PASS(NSContainsRect(icon, dot), "in a flipped view the dot lies on the icon");
  PASS(NSMaxX(dot) == NSMaxX(icon) - 1 && NSMaxY(dot) == NSMaxY(icon) - 1,
       "at its lower right corner");

  dot = FSNLabelDotRect(icon, NO);
  PASS(NSContainsRect(icon, dot), "in an unflipped view the dot lies on the icon");
  PASS(NSMaxX(dot) == NSMaxX(icon) - 1 && NSMinY(dot) == NSMinY(icon) + 1,
       "at its lower right corner");
  PASS(NSWidth(dot) == 8 && NSHeight(dot) == 8, "half as large as a small icon");

  dot = FSNLabelDotRect(NSMakeRect(0, 0, 64, 64), NO);
  PASS(NSWidth(dot) == 10 && NSHeight(dot) == 10 && NSMaxX(dot) == 62,
       "no larger than ten points on a large icon, two in from its edge");

  [arp release];
  return 0;
}
