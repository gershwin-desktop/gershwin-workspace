/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRewindRules.h"
#import "GWPanelMetrics.h"

static const CGFloat MinimumWindowWidth = 420;
static const CGFloat TitleHeight = 18;
static const CGFloat SnapshotListWidth = 220;
static const CGFloat SpinnerSide = 16;

NSSize GWRewindContentSize(void)
{
  return NSMakeSize(640, 420);
}

NSSize GWRewindMinimumContentSize(void)
{
  return NSMakeSize(MinimumWindowWidth, 300);
}

GWRewindFrames GWRewindLayoutFrames(NSSize content)
{
  GWRewindFrames f;
  f.title = NSMakeRect(GWPanelMargin, content.height - GWPanelMargin - TitleHeight,
                       content.width - 2 * GWPanelMargin, TitleHeight);
  CGFloat listBottom = GWPanelMargin + GWPanelButtonHeight + GWPanelGap;
  CGFloat listHeight = content.height - GWPanelMargin - TitleHeight - 8 - listBottom;
  f.snapshots = NSMakeRect(GWPanelMargin, listBottom, SnapshotListWidth, listHeight);
  CGFloat itemsX = GWPanelMargin + SnapshotListWidth + GWPanelGap;
  f.items = NSMakeRect(itemsX, listBottom, content.width - GWPanelMargin - itemsX, listHeight);
  f.schedule =
      NSMakeRect(GWPanelMargin, GWPanelMargin, GWPanelMinimumButtonWidth + 20, GWPanelButtonHeight);
  f.restore = NSMakeRect(content.width - GWPanelMargin - GWPanelMinimumButtonWidth, GWPanelMargin,
                         GWPanelMinimumButtonWidth, GWPanelButtonHeight);
  f.show = NSMakeRect(NSMinX(f.restore) - GWPanelGap - (GWPanelMinimumButtonWidth + 20),
                      GWPanelMargin, GWPanelMinimumButtonWidth + 20, GWPanelButtonHeight);
  CGFloat spinnerX = NSMaxX(f.schedule) + GWPanelGap;
  f.spinner = NSMakeRect(spinnerX, GWPanelMargin + (GWPanelButtonHeight - SpinnerSide) / 2,
                         SpinnerSide, SpinnerSide);
  CGFloat statusX = spinnerX + SpinnerSide + 8;
  f.status = NSMakeRect(statusX, GWPanelMargin + 4, NSMinX(f.show) - GWPanelGap - statusX,
                        GWPanelButtonHeight - 8);
  return f;
}

@implementation GWRewindRequests {
  NSUInteger _latest;
}

- (NSUInteger)begin
{
  return ++_latest;
}

- (BOOL)isCurrent:(NSUInteger)request
{
  return request == _latest;
}

@end
