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

  START_SET("S-VIEW-370 the places of a big folder come as plain points")
  {
    /* A stored place, a second claim on it, none, an unusable one, and one in a cell taken by
     * none of them. */
    NSPoint in[] = { { 53, 44 }, { 53, 44 }, { -1, -1 }, { -5, 20 }, { 250, 140 }, { -1, -1 } };
    NSArray *boxed =
        @[ Pt(53, 44), Pt(53, 44), [NSNull null], Pt(-5, 20), Pt(250, 140), [NSNull null] ];
    NSPoint out[6];
    BOOL agree = YES;
    for (int mode = 0; mode < 3; mode++) {
      g.snapToGrid = mode == 1;
      g.arranged = mode == 2;
      [g getPlaces:out forStoredPoints:in count:6];
      places = [g placesForStoredPlaces:boxed];
      for (NSUInteger i = 0; i < 6; i++) {
        agree = agree && At(places, i, out[i].x, out[i].y);
      }
    }
    g.snapToGrid = NO;
    g.arranged = NO;
    PASS(agree, "they are the places the objects give, plain, snapped and arranged");
    [g getPlaces:out forStoredPoints:in count:6];
    PASS(NSEqualPoints(out[0], NSMakePoint(53, 44)) && NSEqualPoints(out[1], NSMakePoint(150, 40)),
         "of two claims on one place the first keeps it");
    [g getPlaces:out forStoredPoints:NULL count:6];
    agree = YES;
    for (NSUInteger i = 0; i < 6; i++) {
      agree = agree && NSEqualPoints(out[i], [g placeOfCell:i]);
    }
    PASS(agree, "with no stored places the items fill the cells in reading order");
  }
  END_SET("S-VIEW-370 the places of a big folder come as plain points")

  [pool release];
  return 0;
}
