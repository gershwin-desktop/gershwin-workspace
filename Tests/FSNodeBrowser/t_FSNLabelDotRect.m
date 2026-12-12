/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNLabelDotRect - a label's dot sits inside the lower right corner of
 * the icon it marks, in flipped views (the columns) as in unflipped ones. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect icon = NSMakeRect(10, 100, 16, 16);
  NSRect dot;

  /* Flipped: y grows downward, the bottom edge is the larger y. */
  dot = FSNLabelDotRect(icon, 8, 1, YES);
  PASS(NSContainsRect(icon, dot), "in a flipped view the dot lies on the icon");
  PASS(NSMaxX(dot) == NSMaxX(icon) - 1 && NSMaxY(dot) == NSMaxY(icon) - 1,
       "at its lower right corner");

  dot = FSNLabelDotRect(icon, 8, 1, NO);
  PASS(NSContainsRect(icon, dot), "in an unflipped view the dot lies on the icon");
  PASS(NSMaxX(dot) == NSMaxX(icon) - 1 && NSMinY(dot) == NSMinY(icon) + 1,
       "at its lower right corner");
  PASS(NSWidth(dot) == 8 && NSHeight(dot) == 8, "and has the size asked for");

  [arp release];
  return 0;
}
