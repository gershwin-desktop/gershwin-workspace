/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGeometry.h"

#include <math.h>

const CGFloat GWPointerApproachSpeed = 1000.0;

NSRect GWFlipRect(NSRect rect, CGFloat rootHeight)
{
  return NSMakeRect(rect.origin.x, rootHeight - NSMaxY(rect), rect.size.width, rect.size.height);
}

NSRect GWRoundRectOutward(NSRect rect)
{
  CGFloat minX = floor(NSMinX(rect));
  CGFloat minY = floor(NSMinY(rect));
  CGFloat maxX = ceil(NSMaxX(rect));
  CGFloat maxY = ceil(NSMaxY(rect));

  return NSMakeRect(minX, minY, maxX - minX, maxY - minY);
}

static CGFloat usableScale(CGFloat scale)
{
  return scale > 0 ? scale : 1;
}

NSRect GWScaledRect(NSRect rect, CGFloat factor)
{
  factor = usableScale(factor);
  return NSMakeRect(rect.origin.x * factor, rect.origin.y * factor, rect.size.width * factor,
                    rect.size.height * factor);
}

NSRect GWRootRectFromScreenRect(NSRect screenRect, CGFloat rootHeight)
{
  return GWRoundRectOutward(GWFlipRect(screenRect, rootHeight));
}

NSRect GWScreenRectFromRootRect(NSRect rootRect, CGFloat rootHeight)
{
  return GWFlipRect(rootRect, rootHeight);
}

NSRect GWScreenRectFromViewRect(NSRect viewRect, NSPoint windowOrigin, CGFloat scale)
{
  return NSOffsetRect(GWScaledRect(viewRect, scale), windowOrigin.x, windowOrigin.y);
}

NSPoint GWViewPointFromScreenPoint(NSPoint screenPoint, NSPoint windowOrigin, CGFloat scale)
{
  scale = usableScale(scale);
  return NSMakePoint((screenPoint.x - windowOrigin.x) / scale,
                     (screenPoint.y - windowOrigin.y) / scale);
}

NSRect GWEdgeWindowFrame(NSRect monitor, GWScreenEdge edge, CGFloat start, CGFloat length,
                         CGFloat thickness, CGFloat scale)
{
  scale = usableScale(scale);
  /* Both ends are rounded, not the length, so neighbouring values never
   * leave a pixel between them. */
  CGFloat from = round(start * scale);
  CGFloat to = round((start + length) * scale);
  CGFloat across = round(thickness * scale);
  switch (edge) {
    case GWScreenEdgeLeft:
      return NSMakeRect(NSMinX(monitor), NSMaxY(monitor) - to, across, to - from);
    case GWScreenEdgeRight:
      return NSMakeRect(NSMaxX(monitor) - across, NSMaxY(monitor) - to, across, to - from);
    case GWScreenEdgeTop:
      return NSMakeRect(NSMinX(monitor) + from, NSMaxY(monitor) - across, to - from, across);
    default:
      return NSMakeRect(NSMinX(monitor) + from, NSMinY(monitor), to - from, across);
  }
}

const CGFloat GWStoredTitleBarHeight = 22;

NSRect GWContentRectFromStoredBounds(NSRect stored, CGFloat scale)
{
  scale = usableScale(scale);
  return NSMakeRect(round(stored.origin.x * scale), round(stored.origin.y * scale),
                    round(stored.size.width * scale),
                    round((stored.size.height - GWStoredTitleBarHeight) * scale));
}

NSRect GWStoredBoundsFromContentRect(NSRect content, CGFloat scale)
{
  scale = usableScale(scale);
  return NSMakeRect(round(content.origin.x / scale), round(content.origin.y / scale),
                    round(content.size.width / scale),
                    round(content.size.height / scale) + GWStoredTitleBarHeight);
}

NSRect GWContentRectFromLegacyRect(NSRect legacy, CGFloat screenHeight, CGFloat scale)
{
  scale = usableScale(scale);
  /* The bottom edge counts from the top in points; flip it against the
   * screen's height in points, then scale. */
  CGFloat bottom = screenHeight / scale - (legacy.origin.y + legacy.size.height);
  return NSMakeRect(round(legacy.origin.x * scale), round(bottom * scale),
                    round(legacy.size.width * scale), round(legacy.size.height * scale));
}

NSRect GWLegacyRectFromContentRect(NSRect content, CGFloat screenHeight, CGFloat scale)
{
  scale = usableScale(scale);
  CGFloat width = round(content.size.width / scale);
  CGFloat height = round(content.size.height / scale);
  CGFloat bottom = round(content.origin.y / scale);
  return NSMakeRect(round(content.origin.x / scale), round(screenHeight / scale) - bottom - height,
                    width, height);
}

NSInteger GWPrimaryMonitorIndex(const NSRect *monitors, NSUInteger count, NSInteger randrPrimary)
{
  NSUInteger i;

  if (count == 0) {
    return -1;
  }
  if (randrPrimary >= 0 && (NSUInteger)randrPrimary < count) {
    return randrPrimary;
  }
  /* Without a primary the monitor at the root origin is the stable choice:
   * output order changes when cables are swapped, the origin does not. */
  for (i = 0; i < count; i++) {
    if (NSPointInRect(NSZeroPoint, monitors[i])) {
      return (NSInteger)i;
    }
  }
  return 0;
}

NSRect GWMonitorRectOnRoot(NSRect crtc, NSSize rootSize)
{
  return NSIntersectionRect(crtc, NSMakeRect(0, 0, rootSize.width, rootSize.height));
}

void GWStrutForBar(NSRect barRect, NSSize rootSize, GWScreenEdge edge, long strut[12])
{
  NSRect bar = GWRoundRectOutward(barRect);
  long minX = (long)NSMinX(bar);
  long minY = (long)NSMinY(bar);
  long maxX = (long)NSMaxX(bar);
  long maxY = (long)NSMaxY(bar);
  int i;

  for (i = 0; i < 12; i++) {
    strut[i] = 0;
  }
  if (NSIsEmptyRect(bar)) {
    return;
  }
  /* The end values of the partial strut are inclusive pixel coordinates. */
  switch (edge) {
    case GWScreenEdgeLeft:
      strut[0] = maxX;
      strut[4] = minY;
      strut[5] = maxY - 1;
      break;
    case GWScreenEdgeRight:
      strut[1] = (long)rootSize.width - minX;
      strut[6] = minY;
      strut[7] = maxY - 1;
      break;
    case GWScreenEdgeTop:
      strut[2] = maxY;
      strut[8] = minX;
      strut[9] = maxX - 1;
      break;
    case GWScreenEdgeBottom:
      strut[3] = (long)rootSize.height - minY;
      strut[10] = minX;
      strut[11] = maxX - 1;
      break;
  }
  for (i = 0; i < 4; i++) {
    if (strut[i] < 0) {
      strut[i] = 0;
    }
  }
}

void GWBirthAnimationValues(NSRect source, NSRect target, long type, long values[9])
{
  NSRect from = GWRoundRectOutward(source);
  NSRect to = GWRoundRectOutward(target);

  /* A list row can be zero pixels high, which gives the window manager
   * nothing to scale from. */
  if (from.size.width < 16) {
    from.origin.x -= floor((16 - from.size.width) / 2);
    from.size.width = 16;
  }
  if (from.size.height < 16) {
    from.origin.y -= floor((16 - from.size.height) / 2);
    from.size.height = 16;
  }
  values[0] = (long)from.origin.x;
  values[1] = (long)from.origin.y;
  values[2] = (long)from.size.width;
  values[3] = (long)from.size.height;
  values[4] = (long)to.origin.x;
  values[5] = (long)to.origin.y;
  values[6] = (long)to.size.width;
  values[7] = (long)to.size.height;
  values[8] = type;
}

void GWCloseAnimationValues(NSRect target, long values[5])
{
  NSRect to = NSIsEmptyRect(target) ? NSZeroRect : GWRoundRectOutward(target);

  values[0] = NSIsEmptyRect(target) ? 2 : 0;
  values[1] = (long)to.origin.x;
  values[2] = (long)to.origin.y;
  values[3] = (long)to.size.width;
  values[4] = (long)to.size.height;
}

static CGFloat distanceToRect(NSRect rect, NSPoint point)
{
  CGFloat dx = MAX(MAX(NSMinX(rect) - point.x, 0), point.x - NSMaxX(rect));
  CGFloat dy = MAX(MAX(NSMinY(rect) - point.y, 0), point.y - NSMaxY(rect));

  return sqrt((dx * dx) + (dy * dy));
}

BOOL GWPointerIsNearBar(NSRect barRect, NSPoint pointer, NSPoint previous, NSTimeInterval elapsed,
                        CGFloat nearDistance)
{
  CGFloat now = distanceToRect(barRect, pointer);
  CGFloat before = distanceToRect(barRect, previous);

  if (now <= nearDistance) {
    return YES;
  }
  if (elapsed <= 0 || now >= before) {
    return NO;
  }
  return (before - now) / elapsed >= GWPointerApproachSpeed;
}
