/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSearchBarSegments - the scope and match controls in the search bar
 * are exactly as wide as their segments, so the theme has no slack to give
 * the last segment and every label sits in the middle of its segment. */

#import "GWSearchBar.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static void collectSegmentedControls(NSView *view, NSMutableArray *found)
{
  NSEnumerator *e = [[view subviews] objectEnumerator];
  NSView *subview;

  if ([view isKindOfClass:[NSSegmentedControl class]]) {
    [found addObject:view];
  }
  while ((subview = [e nextObject]) != nil) {
    collectSegmentedControls(subview, found);
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GWSearchBar *bar;
  NSMutableArray *controls = [NSMutableArray array];
  NSEnumerator *e;
  NSSegmentedControl *control;
  BOOL allFit = YES;

  [NSApplication sharedApplication];

  START_SET("search bar segments")
  bar = [[[GWSearchBar alloc] initWithFrame:NSMakeRect(0, 0, 800, 60) delegate:nil] autorelease];
  collectSegmentedControls(bar, controls);
  PASS([controls count] == 2, "the search bar has its scope and match controls");

  e = [controls objectEnumerator];
  while ((control = [e nextObject]) != nil) {
    CGFloat total = 0;
    NSInteger i;

    for (i = 0; i < [control segmentCount]; i++) {
      total += [control widthForSegment:i];
    }
    if (NSWidth([control frame]) != total) {
      allFit = NO;
      NSLog(@"control %@ is %g wide, its segments %g", [control labelForSegment:0],
            NSWidth([control frame]), total);
    }
  }
  PASS(allFit, "each control is exactly as wide as its segments");
  END_SET("search bar segments")

  [arp release];
  return 0;
}
