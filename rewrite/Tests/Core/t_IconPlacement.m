/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where icons with saved positions go in the icon grid: the nearest cell
 * (Q-A-0166), snapping as a view switch (Q-A-0167) and arrangements that
 * ignore saved positions while None keeps them (Q-A-0168). */

#import "GWCollectionRules.h"
#import "Testing.h"

static NSValue *Pt(CGFloat x, CGFloat y)
{
  return [NSValue valueWithPoint:NSMakePoint(x, y)];
}

static BOOL At(NSArray *places, NSUInteger i, CGFloat x, CGFloat y)
{
  return NSEqualPoints([[places objectAtIndex:i] pointValue], NSMakePoint(x, y));
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWIconGrid *g = [[[GWIconGrid alloc] init] autorelease];
  g.cellWidth = 100;
  g.cellHeight = 100;
  g.margin = 0;
  g.iconOffset = NSMakePoint(50, 40);
  g.width = 300;
  NSArray *places;
  NSArray *stored;
  NSArray *copy;

  START_SET("Q-A-0166 saved position goes to the nearest cell")
  PASS([g cellNearestPoint:NSMakePoint(52, 41)] == 0, "a point at a cell centre");
  PASS([g cellNearestPoint:NSMakePoint(140, 41)] == 1, "a point past the cell border");
  PASS([g cellNearestPoint:NSMakePoint(60, 130)] == 3, "a point in the second row");
  PASS([g cellNearestPoint:NSMakePoint(900, 40)] == 2, "a point right of the grid is the last column");
  PASS([g cellNearestPoint:NSMakePoint(-80, -80)] == 0, "a point above and left is the first cell");

  /* Two different places in one cell: neither is moved, and the cell counts
   * as taken once for the icons that have no place. */
  places = [g placesForStoredPlaces:@[ Pt(40, 30), Pt(60, 50), [NSNull null] ]];
  PASS(At(places, 0, 40, 30) && At(places, 1, 60, 50),
       "two icons of one cell both keep their own place");
  PASS(At(places, 2, 150, 40), "an icon without a place skips the shared cell");
  END_SET("Q-A-0166 saved position goes to the nearest cell")

  START_SET("Q-A-0167 snap to grid is a view switch")
  stored = @[ Pt(53, 44), Pt(160, 30) ];
  copy = [[stored copy] autorelease];
  g.snapToGrid = YES;
  places = [g placesForStoredPlaces:stored];
  PASS(At(places, 0, 50, 40) && At(places, 1, 150, 40), "icons are drawn at the cell centres");
  PASS([stored isEqualToArray:copy], "the saved places themselves are untouched");
  g.snapToGrid = NO;
  places = [g placesForStoredPlaces:stored];
  PASS(At(places, 0, 53, 44) && At(places, 1, 160, 30),
       "switching it off shows the saved places again");
  g.snapToGrid = YES;
  g.arranged = YES;
  places = [g placesForStoredPlaces:stored];
  PASS(At(places, 0, 50, 40) && At(places, 1, 150, 40),
       "an arrangement wins over snapping and fills the cells in order");
  g.arranged = NO;
  g.snapToGrid = NO;
  END_SET("Q-A-0167 snap to grid is a view switch")

  START_SET("Q-A-0168 Arrange By ignores saved places, None keeps them")
  stored = @[ Pt(250, 140), Pt(53, 44), Pt(150, 40) ];
  g.arranged = YES;
  places = [g placesForStoredPlaces:stored];
  PASS(At(places, 0, 50, 40) && At(places, 1, 150, 40) && At(places, 2, 250, 40),
       "an arrangement lays every icon out in reading order");
  g.arranged = NO;
  places = [g placesForStoredPlaces:stored];
  PASS(At(places, 0, 250, 140) && At(places, 1, 53, 44) && At(places, 2, 150, 40),
       "with no arrangement the same places are kept where they were");
  END_SET("Q-A-0168 Arrange By ignores saved places, None keeps them")

  [pool release];
  return 0;
}
