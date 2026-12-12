/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNPlateCorners - the selection plates of a name on two lines join
 * square only where they meet: the corners of the shorter line, whichever
 * it is, and of the longer one only where it hardly reaches past. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* Plates 18 high, the first above the second; a rounded end is 9 wide. */
  NSRect wideTop = NSMakeRect(0, 18, 100, 18);
  NSRect narrowTop = NSMakeRect(30, 18, 40, 18);
  NSRect wideBottom = NSMakeRect(0, 0, 100, 18);
  NSRect narrowBottom = NSMakeRect(30, 0, 40, 18);
  NSRect almostTop = NSMakeRect(4, 18, 92, 18);
  NSUInteger corners;

  [NSApplication sharedApplication];

  /* The second line is the shorter. */
  corners = FSNPlateSquareCorners(wideTop, narrowBottom, YES);
  PASS(corners == 0, "the longer first line keeps its round corners");
  corners = FSNPlateSquareCorners(narrowBottom, wideTop, NO);
  PASS(corners == (FSNPlateTopLeft | FSNPlateTopRight),
       "the shorter second line is square where it meets the first");

  /* The first line is the shorter. */
  corners = FSNPlateSquareCorners(narrowTop, wideBottom, YES);
  PASS(corners == (FSNPlateBottomLeft | FSNPlateBottomRight),
       "the shorter first line is square where it meets the second");
  corners = FSNPlateSquareCorners(wideBottom, narrowTop, NO);
  PASS(corners == 0, "the longer second line keeps its round corners");

  /* Lines almost as long: a round corner would leave a notch. */
  corners = FSNPlateSquareCorners(wideBottom, almostTop, NO);
  PASS(corners == (FSNPlateTopLeft | FSNPlateTopRight),
       "a line reaching only a little past the other is square there too");

  /* A plate off to one side, as a line shortened against the icon's edge. */
  corners = FSNPlateSquareCorners(NSMakeRect(50, 0, 80, 18), wideTop, NO);
  PASS(corners == FSNPlateTopLeft, "only the corner lying on the other plate is square");

  PASS(FSNPlatePath(narrowTop, 0) != nil, "a plate has a path");

  [arp release];
  return 0;
}
