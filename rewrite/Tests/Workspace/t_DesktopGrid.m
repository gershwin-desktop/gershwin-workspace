/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop's grid runs the other way from a folder's: icons appear from
 * the top right edge, filling a column from the top before the next column
 * to its left (Q-A-0165). */

/* The grid is a class of the desktop layout's file; the layout stands on
 * the icon layout and the background drawing, which are views and are
 * stood in for here with the smallest bodies that link. */
#include "GWDesktopLayout.h"
#import "Testing.h"

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"
@implementation GWIconLayout
@dynamic collection, delegate;
+ (Class)gridClass
{
  return [GWIconGrid class];
}
@end
NSImage *GWDrawablePicture(NSImage *picture)
{
  return picture;
}
NSImage *GWBackgroundRendering(NSImage *picture, NSSize pictureSize, NSColor *color,
                               NSSize monitorSize, GWBackgroundStyle style)
{
  return nil;
}
void GWDrawBackgroundRendering(NSImage *rendering, NSRect monitor)
{
}

#include "GWDesktopLayout.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0165 desktop grid is column-major from the top right")
  GWDesktopGrid *grid = [[[GWDesktopGrid alloc] init] autorelease];
  grid.cellWidth = 140;
  grid.cellHeight = 100;
  grid.iconSize = 48;
  grid.area = NSMakeRect(0, 0, 1000, 300);
  NSPoint first = [grid placeOfCell:0];
  NSPoint second = [grid placeOfCell:1];
  NSPoint fourth = [grid placeOfCell:3];
  PASS(first.x > 900 && first.x < 1000, "the first icon is at the right edge");
  PASS(second.x == first.x && second.y > first.y, "the next one is below it in the same column");
  PASS(fourth.x < first.x && fourth.y == first.y,
       "after a full column the next column starts to the left, at the top");
  PASS([grid cellNearestPoint:fourth] == 3, "a place maps back to its own cell");
  END_SET("Q-A-0165 desktop grid is column-major from the top right")

  [pool release];
  return 0;
}
