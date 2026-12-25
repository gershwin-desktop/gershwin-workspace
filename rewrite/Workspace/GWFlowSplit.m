/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFlowSplit.h"

const double GWFlowDefaultShare = 0.55;
const CGFloat GWFlowMinimumHeight = 90;
const CGFloat GWFlowListMinimumHeight = 100;

CGFloat GWFlowPaneHeight(CGFloat area, double share)
{
  /* Rounded down, as the earlier Workspace measured it. */
  CGFloat height = floor(area * share);
  height = MAX(height, GWFlowMinimumHeight);
  height = MIN(height, area - GWFlowListMinimumHeight);
  return MAX(height, 0);
}
