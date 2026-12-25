/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFlowSplit.h"
#import <GWCore/GWFolderViewState.h>

const double GWFlowDefaultShare = 0.55;
const CGFloat GWFlowMinimumHeight = 90;
const CGFloat GWFlowListMinimumHeight = 100;
NSString *const GWFlowShareKey = @"ItemFlowShare";

CGFloat GWFlowPaneHeight(CGFloat area, double share)
{
  /* Rounded down, as the earlier Workspace measured it. */
  CGFloat height = floor(area * share);
  height = MAX(height, GWFlowMinimumHeight);
  height = MIN(height, area - GWFlowListMinimumHeight);
  return MAX(height, 0);
}

double GWFlowShareForHeight(CGFloat height, CGFloat area)
{
  if (area <= 0) {
    return GWFlowDefaultShare;
  }
  height = MAX(height, GWFlowMinimumHeight);
  height = MIN(height, area - GWFlowListMinimumHeight);
  return MAX(height, 0) / area;
}

double GWFlowStoredShare(GWFolderViewState *state)
{
  id value = [state remainderValueForKey:GWFlowShareKey];
  if (![value isKindOfClass:[NSNumber class]]) {
    return GWFlowDefaultShare;
  }
  /* A share outside the area was written by something else; it would
   * leave nothing to one side. */
  double share = [value doubleValue];
  return share > 0 && share < 1 ? share : GWFlowDefaultShare;
}

void GWFlowStoreShare(GWFolderViewState *state, double share)
{
  [state setRemainderValue:@(share) forKey:GWFlowShareKey];
}
