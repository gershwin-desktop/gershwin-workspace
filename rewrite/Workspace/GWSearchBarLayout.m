/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSearchBarLayout.h"

/* Rounds a length in points to whole device pixels, so text and bezels
 * are not blurred across two pixel rows at a scale such as 1.5. */
static CGFloat OnPixels(CGFloat points, CGFloat scale)
{
  return round(points * scale) / scale;
}

/* Items of no width are left out; ranks below hiddenFrom have given way. */
static BOOL Hidden(const GWSearchBarItem *item, int hiddenFrom)
{
  return item->width <= 0 || (item->givesWay > 0 && item->givesWay < hiddenFrom);
}

static CGFloat GroupWidth(const GWSearchBarItem *items, NSUInteger count, BOOL right,
                          int hiddenFrom, CGFloat scale)
{
  CGFloat total = 0;
  BOOL first = YES;
  for (NSUInteger i = 0; i < count; i++) {
    if (items[i].right != right || Hidden(&items[i], hiddenFrom)) {
      continue;
    }
    total += (first ? 0 : GWSearchBarGap) + ceil(items[i].width * scale) / scale;
    first = NO;
  }
  return total;
}

void GWSearchBarLayOutLine(CGFloat width, CGFloat scale, const GWSearchBarItem *items,
                           NSUInteger count, NSRect *frames)
{
  if (scale <= 0) {
    scale = 1;
  }
  int highest = 0;
  for (NSUInteger i = 0; i < count; i++) {
    highest = MAX(highest, items[i].givesWay);
  }
  /* Ranks below hiddenFrom are hidden.  Each rank is dropped only when the
   * line cannot hold it, so a widget is shown again at the same width it
   * was hidden at: resizing never toggles it back and forth. */
  CGFloat left = GroupWidth(items, count, NO, 1, scale);
  /* Where the right group may start at the earliest. */
  CGFloat earliest = GWSearchBarMargin + left + (left > 0 ? GWSearchBarGroupGap : 0);
  int hiddenFrom = 1;
  while (hiddenFrom <= highest &&
         earliest + GroupWidth(items, count, YES, hiddenFrom, scale) + GWSearchBarMargin > width) {
    hiddenFrom++;
  }
  CGFloat right = GroupWidth(items, count, YES, hiddenFrom, scale);
  CGFloat x = GWSearchBarMargin;
  CGFloat rightStart = MAX(width - GWSearchBarMargin - right, earliest);
  BOOL inRight = NO;
  for (NSUInteger i = 0; i < count; i++) {
    const GWSearchBarItem *item = &items[i];
    if (Hidden(item, hiddenFrom)) {
      frames[i] = NSZeroRect;
      continue;
    }
    if (item->right && !inRight) {
      inRight = YES;
      x = rightStart;
    }
    CGFloat w = ceil(item->width * scale) / scale;
    CGFloat h = ceil(item->height * scale) / scale;
    frames[i] =
        NSMakeRect(OnPixels(x, scale), OnPixels((GWSearchBarLineHeight - h) / 2, scale), w, h);
    x = NSMaxX(frames[i]) + GWSearchBarGap;
  }
}
