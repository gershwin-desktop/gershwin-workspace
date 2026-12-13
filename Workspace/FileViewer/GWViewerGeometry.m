/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "GWViewerGeometry.h"

#include <string.h>

const int GWViewerBrowserInitialColumns = 3;

NSSize
GWViewerResizeIncrements(GWViewType type, int legacyIncrement)
{
  /* The column view's columns are FSNColumnViewOptions' 205 points (or
   * what Option-drag made them), not the configured width; stepping the
   * window by that width only cut a column short [E33]. */
  if (type == GWViewTypeBrowser)
    return NSMakeSize(1, 1);
  return NSMakeSize(legacyIncrement, 1);
}

GWViewerBoxLayout
GWViewerBoxLayoutForSize(NSSize size, BOOL showsStatusBar, CGFloat statusBarHeight,
                         BOOL showsPathBar, CGFloat pathBarHeight,
                         BOOL showsInspector, CGFloat inspectorWidth)
{
  GWViewerBoxLayout l;
  CGFloat statusH = showsStatusBar ? statusBarHeight : 0;
  CGFloat barH = showsPathBar ? pathBarHeight : 0;
  CGFloat inspW = showsInspector ? inspectorWidth : 0;
  CGFloat contentY = statusH + barH;
  CGFloat contentH = size.height - contentY;

  if (contentH < 0)
    contentH = 0;
  if (inspW > size.width)
    inspW = size.width;

  l.statusBar = showsStatusBar ? NSMakeRect(0, 0, size.width, statusH) : NSZeroRect;
  l.pathBar = showsPathBar ? NSMakeRect(0, statusH, size.width, barH) : NSZeroRect;
  l.content = NSMakeRect(0, contentY, size.width - inspW, contentH);
  l.inspector = showsInspector
    ? NSMakeRect(size.width - inspW, contentY, inspW, contentH) : NSZeroRect;
  return l;
}

void
GWViewerItemFlowLayout(NSRect content, NSRect *carousel, NSRect *list)
{
  const CGFloat carouselShare = 0.55;
  const CGFloat minListHeight = 100;
  const CGFloat minCarouselHeight = 40;
  CGFloat height = NSHeight(content);
  CGFloat carouselH = MIN(floor(height * carouselShare), height - minListHeight);

  if (carouselH < minCarouselHeight)
    carouselH = 0;

  *list = NSMakeRect(NSMinX(content), NSMinY(content), NSWidth(content), height - carouselH);
  *carousel = NSMakeRect(NSMinX(content), NSMaxY(*list), NSWidth(content), carouselH);
}

void GWViewerSearchBarLayout(NSRect content, CGFloat barHeight, NSRect *bar, NSRect *list)
{
  CGFloat barH = MIN(barHeight, NSHeight(content));

  *list = NSMakeRect(NSMinX(content), NSMinY(content), NSWidth(content), NSHeight(content) - barH);
  *bar = NSMakeRect(NSMinX(content), NSMaxY(*list), NSWidth(content), barH);
}

NSUInteger
GWViewerItemFlowSettlePicture(unsigned char *pixels, NSUInteger height, NSUInteger bytesPerRow,
                              NSUInteger bytesPerPixel)
{
  /* Fainter than this, a row is an icon's soft shadow, not the picture. */
  const unsigned char visibleAlpha = 64;
  NSUInteger empty = 0;

  while (empty < height) {
    const unsigned char *row = pixels + (height - 1 - empty) * bytesPerRow;
    BOOL visible = NO;

    for (NSUInteger x = bytesPerPixel - 1; x < bytesPerRow && !visible; x += bytesPerPixel) {
      visible = (row[x] >= visibleAlpha);
    }
    if (visible) {
      break;
    }
    empty++;
  }
  if (empty == 0 || empty == height) {
    return 0;
  }
  memmove(pixels + empty * bytesPerRow, pixels, (height - empty) * bytesPerRow);
  memset(pixels, 0, empty * bytesPerRow);
  return empty;
}

/* The narrowest knob a pointer can still hold on to. */
static const CGFloat GWItemFlowSliderMinKnobWidth = 24;

NSRect GWItemFlowSliderKnob(NSRect track, NSUInteger count, NSUInteger index)
{
  CGFloat width;

  if (count < 2) {
    return NSZeroRect;
  }
  width = MIN(NSWidth(track), MAX(GWItemFlowSliderMinKnobWidth, floor(NSWidth(track) / count)));
  index = MIN(index, count - 1);
  return NSMakeRect(NSMinX(track) + floor((NSWidth(track) - width) * index / (count - 1)),
                    NSMinY(track), width, NSHeight(track));
}

NSUInteger GWItemFlowSliderIndexAt(NSRect track, NSUInteger count, CGFloat x)
{
  CGFloat travel;
  CGFloat share;

  if (count < 2) {
    return 0;
  }
  travel = NSWidth(track) - NSWidth(GWItemFlowSliderKnob(track, count, 0));
  if (travel <= 0) {
    return 0;
  }
  share = MAX(0, MIN(1, (x - NSMinX(track)) / travel));
  return (NSUInteger)floor(share * (count - 1) + 0.5);
}

NSRect GWViewerContentRectFittingArea(NSRect content, CGFloat titleHeight, NSRect area)
{
  CGFloat maxHeight = NSHeight(area) - titleHeight;

  content.size.width = MIN(NSWidth(content), NSWidth(area));
  content.size.height = MIN(NSHeight(content), maxHeight);
  content.origin.x = MAX(NSMinX(area), MIN(NSMinX(content), NSMaxX(area) - NSWidth(content)));
  content.origin.y =
      MAX(NSMinY(area), MIN(NSMinY(content), NSMinY(area) + maxHeight - NSHeight(content)));
  return content;
}
