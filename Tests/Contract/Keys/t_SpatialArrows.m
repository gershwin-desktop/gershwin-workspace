/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SpatialArrows.m - the arrow keys of a spatial window move through the
 * grid the icons are laid out in, whatever its width: Right stops at the end
 * of a row and Down steps to the icon below.  Measured on the old
 * application, where the grid is 3 columns in a window of the default size
 * and does not follow a later resize; the check reads the columns from the
 * icon frames, so it holds for any grid.  Cards: S-CORE-066. */

#import "KeyProbe.h"

/* Names of the items in layout order (rows from the top, then left to
 * right) and the number of items in the first row. */
static NSArray *GridNames(NSNumber *w, NSUInteger *columns)
{
  NSArray *items = WTPPlain([client.app itemsInWindow:w]);
  NSArray *sorted = [items sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
    NSRect ra = NSRectFromString([a objectForKey:WTPItemFrame]);
    NSRect rb = NSRectFromString([b objectForKey:WTPItemFrame]);

    if (fabs(NSMinY(ra) - NSMinY(rb)) > 5) {
      return NSMinY(ra) > NSMinY(rb) ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSMinX(ra) < NSMinX(rb) ? NSOrderedAscending : NSOrderedDescending;
  }];
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i, n = 0;
  NSRect first = NSRectFromString([[sorted objectAtIndex:0] objectForKey:WTPItemFrame]);

  for (i = 0; i < [sorted count]; i++) {
    NSRect r = NSRectFromString([[sorted objectAtIndex:i] objectForKey:WTPItemFrame]);

    [names addObject:[[sorted objectAtIndex:i] objectForKey:WTPItemName]];
    if (fabs(NSMinY(r) - NSMinY(first)) <= 5) {
      n++;
    }
  }
  *columns = n;
  return names;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: spatial window arrows")
  NSString *root, *d;
  NSNumber *w;
  int i, k;
  CGFloat widths[] = { 0, 300, 700 };

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  root = VTempRoot(@"spatialarrows");
  d = VMkdir(root, @"d");
  for (i = 1; i <= 40; i++) {
    VTouch(d, [NSString stringWithFormat:@"f%02d.txt", i]);
  }
  w = VOpenSpatial(client, d);
  PASS(w != nil && VFlag(client, w, WTPWindowSpatial), "the folder opens in a spatial window")

  for (k = 0; k < 3; k++) {
    NSUInteger cols;
    NSArray *names;
    NSString *label;

    if (widths[k] > 0) {
      NSRect f = VFrame(client, w);

      f.size.width = widths[k];
      f.origin.x = 10;
      [client.app setFrame:NSStringFromRect(f) ofWindow:w];
      [client waitUntilIdle:20.0];
      [NSThread sleepForTimeInterval:0.5];
    }
    names = GridNames(w, &cols);
    label = [NSString stringWithFormat:@"width %d, %lu columns", (int)NSWidth(VFrame(client, w)),
                                       (unsigned long)cols];
    PASS(cols >= 1 && [names count] == 40, "the icons lie in rows (%s)", [label UTF8String])
    VFocus(client, w);
    Do(w, @"{escape}");
    Do(w, @"{right}");
    PASS([SelOf(w) isEqual:[names objectAtIndex:0]],
         "the first arrow selects the top left icon (%s)", [label UTF8String])
    for (i = 0; i < (int)cols + 2; i++) {
      Do(w, @"{right}");
    }
    PASS([SelOf(w) isEqual:[names objectAtIndex:cols - 1]],
         "Right stops at the end of the row (%s: %s)", [label UTF8String], [SelOf(w) UTF8String])
    Do(w, @"{left}");
    PASS(cols < 2 || [SelOf(w) isEqual:[names objectAtIndex:cols - 2]],
         "Left steps back along the row (%s)", [label UTF8String])
    for (i = 0; i < (int)cols; i++) {
      Do(w, @"{left}");
    }
    PASS([SelOf(w) isEqual:[names objectAtIndex:0]], "Left stops at the start of the row (%s)",
         [label UTF8String])
    Do(w, @"{down}");
    PASS([SelOf(w) isEqual:[names objectAtIndex:cols]], "Down steps to the icon below (%s: %s)",
         [label UTF8String], [SelOf(w) UTF8String])
    Do(w, @"{down}");
    PASS([SelOf(w) isEqual:[names objectAtIndex:2 * cols]],
         "Down again steps one more row (%s: %s)", [label UTF8String], [SelOf(w) UTF8String])
    Do(w, @"{up}");
    Do(w, @"{up}");
    PASS([SelOf(w) isEqual:[names objectAtIndex:0]], "Up steps back to the top row (%s)",
         [label UTF8String])
  }
  VCloseAllUnder(client, root);
  VRemove(root);
  END_SET("Keys: spatial window arrows")

  [pool release];
  return 0;
}
