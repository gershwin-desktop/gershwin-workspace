/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How the Item Flow pane and the list below it share the item area of a
 * window (S-VIEW-380). */

#import "Testing.h"

#include "../../Workspace/GWFlowSplit.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-VIEW-380 the flow pane takes its share of the item area")
  /* The earlier Workspace: 55 % of the area, the list keeping 100 points. */
  PASS(GWFlowPaneHeight(468, GWFlowDefaultShare) == 257, "a tall window: 257 of 468")
  PASS(GWFlowPaneHeight(390, GWFlowDefaultShare) == 214, "390: 214, rounded down")
  PASS(GWFlowPaneHeight(340, GWFlowDefaultShare) == 187, "340: 187")
  PASS(GWFlowPaneHeight(230, GWFlowDefaultShare) == 126, "230: 126")
  PASS(GWFlowPaneHeight(220, GWFlowDefaultShare) == 120,
       "220: 120, as the list keeps its 100 points")
  PASS(GWFlowPaneHeight(190, GWFlowDefaultShare) == 90,
       "the smallest window: the list keeps 100, the pane gets the rest")
  PASS(GWFlowPaneHeight(600, 0.01) == GWFlowMinimumHeight,
       "a tiny share still leaves the pane its minimum height")
  PASS(GWFlowPaneHeight(600, 0.99) == 600 - GWFlowListMinimumHeight,
       "a huge share still leaves the list its minimum height")
  PASS(GWFlowPaneHeight(150, GWFlowDefaultShare) == 50,
       "below both minimums the list keeps its height and the pane shrinks")
  PASS(GWFlowPaneHeight(60, GWFlowDefaultShare) == 0, "and never goes below nothing")
  PASS(GWFlowPaneHeight(500, 0.4) == 200, "another share gives another height")
  END_SET("S-VIEW-380 the flow pane takes its share of the item area")

  [pool release];
  return 0;
}
