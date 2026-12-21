/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRewindRules.h"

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
  f.title = NSMakeRect(Margin, content.height - Margin - TitleHeight, content.width - 2 * Margin,
                       TitleHeight);
  CGFloat listBottom = Margin + ButtonHeight + Gap;
  CGFloat listHeight = content.height - Margin - TitleHeight - 8 - listBottom;
  f.snapshots = NSMakeRect(Margin, listBottom, SnapshotListWidth, listHeight);
  CGFloat itemsX = Margin + SnapshotListWidth + Gap;
  f.items = NSMakeRect(itemsX, listBottom, content.width - Margin - itemsX, listHeight);
  f.schedule = NSMakeRect(Margin, Margin, MinimumButtonWidth + 20, ButtonHeight);
  f.restore = NSMakeRect(content.width - Margin - MinimumButtonWidth, Margin, MinimumButtonWidth,
                         ButtonHeight);
  f.show = NSMakeRect(NSMinX(f.restore) - Gap - (MinimumButtonWidth + 20), Margin,
                      MinimumButtonWidth + 20, ButtonHeight);
  CGFloat spinnerX = NSMaxX(f.schedule) + Gap;
  f.spinner =
      NSMakeRect(spinnerX, Margin + (ButtonHeight - SpinnerSide) / 2, SpinnerSide, SpinnerSide);
  CGFloat statusX = spinnerX + SpinnerSide + 8;
  f.status = NSMakeRect(statusX, Margin + 4, NSMinX(f.show) - Gap - statusX, ButtonHeight - 8);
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
