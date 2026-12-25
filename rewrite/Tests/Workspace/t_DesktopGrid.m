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
NSColor *GWBackgroundColorFromRecord(NSDictionary *record)
{
  return nil;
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

  START_SET("S-DESK-020 the grid is right-aligned with half a gap at the edge")
  GWDesktopGrid *wide = [[[GWDesktopGrid alloc] init] autorelease];
  wide.cellWidth = 100;
  PASS(wide.cellWidth == 128, "a column is never narrower than 128 points");
  wide.cellWidth = 200;
  PASS(wide.cellWidth == 200, "a wider column is kept");
  wide.cellHeight = 100;
  wide.iconSize = 48;
  wide.area = NSMakeRect(0, 0, 1000, 300);
  NSPoint c0 = [wide placeOfCell:0];
  NSPoint c3 = [wide placeOfCell:3];
  PASS(c0.x == 1000 - 100, "the rightmost column's centre is half a column from the right edge");
  PASS(c0.x - c3.x == 200, "columns are one cell width apart");
  PASS([wide cellNearestPoint:NSMakePoint(c3.x, c3.y)] == 3,
       "a place far from the right edge maps back to its cell");
  END_SET("S-DESK-020 the grid is right-aligned with half a gap at the edge")

  START_SET("S-DESK-024 the desktop's icon size")
  PASS(GWDesktopIconSize(0, nil, 48) == 48, "a new account: the app's size, 48");
  PASS(GWDesktopIconSize(0, nil, 96) == 96,
       "the app's size set in the Icons preferences is the desktop's too");
  NSDictionary *info64 = [NSDictionary dictionaryWithObject:@64 forKey:@"iconsize"];
  NSDictionary *info4 = [NSDictionary dictionaryWithObject:@4 forKey:@"iconsize"];
  NSDictionary *textOnly = [NSDictionary dictionaryWithObject:@12 forKey:@"labeltxtsize"];
  PASS(GWDesktopIconSize(0, info64, 96) == 64,
       "the desktopinfo default wins before the folder has a store");
  PASS(GWDesktopIconSize(0, info4, 96) == 96, "but not a size below 16");
  PASS(GWDesktopIconSize(0, textOnly, 32) == 32, "a desktopinfo without a size leaves the app's");
  PASS(GWDesktopIconSize(80, info64, 96) == 80,
       "the Desktop folder's own stored size wins over both");
  END_SET("S-DESK-024 the desktop's icon size")

  START_SET("S-DESK-024 a new icon size keeps the stored places in their cells")
  GWDesktopGrid *small = [[[GWDesktopGrid alloc] init] autorelease];
  small.cellWidth = 128;
  small.cellHeight = 90;
  small.iconSize = 48;
  small.area = NSMakeRect(0, 0, 800, 540);
  /* Six rows of 90 at 48 points; Clean Up stored a column of six. */
  NSMutableDictionary *stored = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < 6; i++) {
    [stored setObject:[NSValue valueWithPoint:[small placeOfCell:i]]
               forKey:[NSString stringWithFormat:@"f%lu", (unsigned long)i]];
  }
  /* Off the grid by a few points, it still belongs to cell 7. */
  NSPoint near = [small placeOfCell:7];
  [stored setObject:[NSValue valueWithPoint:NSMakePoint(near.x + 5, near.y - 7)] forKey:@"g"];
  /* Nearest to cell 0 as well: of the two, the nearer keeps it. */
  NSPoint zero = [small placeOfCell:0];
  [stored setObject:[NSValue valueWithPoint:NSMakePoint(zero.x + 3, zero.y + 3)] forKey:@"a"];
  NSDictionary *cells = GWDesktopCellsOfPlaces(stored, small);
  PASS([[cells objectForKey:@"f0"] unsignedIntegerValue] == 0 &&
           [[cells objectForKey:@"f5"] unsignedIntegerValue] == 5,
       "each stored place belongs to its cell in reading order");
  PASS([[cells objectForKey:@"g"] unsignedIntegerValue] == 7,
       "a place near a cell takes that cell");
  PASS([cells objectForKey:@"a"] == nil && [cells count] == 7,
       "of two places in one cell only the nearer is kept, the other takes a free cell");

  GWDesktopGrid *large = [[[GWDesktopGrid alloc] init] autorelease];
  large.cellWidth = 170;
  large.cellHeight = 170;
  large.iconSize = 128;
  large.area = small.area;
  NSDictionary *moved = GWDesktopPlacesOfCells(cells, large);
  PASS([moved count] == 7, "every kept place has a new one");
  NSPoint f2 = [[moved objectForKey:@"f2"] pointValue];
  NSPoint f3 = [[moved objectForKey:@"f3"] pointValue];
  PASS(NSEqualPoints(f2, [large placeOfCell:2]) && NSEqualPoints(f3, [large placeOfCell:3]),
       "at 128 points a place is the same cell of the larger grid");
  PASS(f3.x < f2.x && f3.y < f2.y,
       "a column of six that no longer fits goes on in the next column, in the same order");
  BOOL apart = YES;
  NSArray *values = [moved allValues];
  for (NSUInteger i = 0; i < [values count]; i++) {
    for (NSUInteger j = i + 1; j < [values count]; j++) {
      NSPoint p = [[values objectAtIndex:i] pointValue], q = [[values objectAtIndex:j] pointValue];
      if (fabs(p.x - q.x) < 170 && fabs(p.y - q.y) < 170) {
        apart = NO;
      }
    }
  }
  PASS(apart, "no two places are closer than a cell, so no icons overlap");
  NSDictionary *back = GWDesktopPlacesOfCells(GWDesktopCellsOfPlaces(moved, large), small);
  PASS(NSEqualPoints([[back objectForKey:@"f5"] pointValue], [small placeOfCell:5]),
       "back at 48 points the places are those Clean Up stored, so sizes never drift");
  END_SET("S-DESK-024 a new icon size keeps the stored places in their cells")

  [pool release];
  return 0;
}
