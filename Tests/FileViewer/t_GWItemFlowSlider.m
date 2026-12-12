/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The slider under the Item Flow carousel: its knob stands where the front
 * item is among all of them, and moving the knob picks the item it stands
 * on. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWViewerGeometry.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect track = NSMakeRect(20, 5, 400, 12);
  NSRect knob, first, last;
  NSUInteger i;
  BOOL back = YES;

  START_SET("the knob");
  PASS(NSIsEmptyRect(GWItemFlowSliderKnob(track, 0, 0)), "no items, no knob");
  PASS(NSIsEmptyRect(GWItemFlowSliderKnob(track, 1, 0)), "one item, no knob: nothing to move to");
  first = GWItemFlowSliderKnob(track, 10, 0);
  last = GWItemFlowSliderKnob(track, 10, 9);
  PASS(NSMinX(first) == NSMinX(track), "the first item puts it at the left end");
  PASS(NSMaxX(last) == NSMaxX(track), "the last item at the right end");
  PASS(NSWidth(first) == 40, "ten items give it a tenth of the track");
  PASS(NSWidth(GWItemFlowSliderKnob(track, 1000, 5)) >= 24,
       "many items still leave it wide enough to grab");
  PASS(NSMinY(first) == NSMinY(track) && NSHeight(first) == NSHeight(track),
       "it fills the track's height");
  knob = GWItemFlowSliderKnob(track, 10, 4);
  PASS(NSMinX(knob) > NSMinX(first) && NSMaxX(knob) < NSMaxX(last), "the others put it between");
  END_SET("the knob");

  START_SET("moving the knob");
  for (i = 0; i < 10; i++) {
    knob = GWItemFlowSliderKnob(track, 10, i);
    back = back && (GWItemFlowSliderIndexAt(track, 10, NSMinX(knob)) == i);
  }
  PASS(back, "where the knob stands for an item gives that item back");
  PASS(GWItemFlowSliderIndexAt(track, 10, -500) == 0, "past the left end is the first item");
  PASS(GWItemFlowSliderIndexAt(track, 10, 5000) == 9, "past the right end the last");
  PASS(GWItemFlowSliderIndexAt(track, 0, 100) == 0 && GWItemFlowSliderIndexAt(track, 1, 100) == 0,
       "with one item or none it stays at the first");
  END_SET("moving the knob");

  [arp release];
  return 0;
}
