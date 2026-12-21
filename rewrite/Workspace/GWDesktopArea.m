/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopArea.h"

/* The measured margins of the desktop grid (Desktop.md section 4). */
static const CGFloat SideMargin = 26;
static const CGFloat TopMargin = 12;
static const CGFloat BottomMargin = 8;

NSRect GWDesktopUsableArea(NSRect primary, CGFloat menuBarHeight, GWScreenEdge dockEdge,
                           CGFloat dockThickness)
{
  NSRect area = primary;
  area.origin.y += menuBarHeight;
  area.size.height -= menuBarHeight;
  switch (dockEdge) {
    case GWScreenEdgeLeft:
      area.origin.x += dockThickness;
      area.size.width -= dockThickness;
      break;
    case GWScreenEdgeRight:
      area.size.width -= dockThickness;
      break;
    case GWScreenEdgeTop:
      area.origin.y += dockThickness;
      area.size.height -= dockThickness;
      break;
    case GWScreenEdgeBottom:
      area.size.height -= dockThickness;
      break;
  }
  return area;
}

NSRect GWDesktopIconArea(NSRect usable)
{
  /* (T-039) The rightmost column's half width is its margin from the
   * edge (S-DESK-020); the side margin keeps the left side clear. */
  NSRect area = usable;
  area.origin.x += SideMargin;
  area.size.width -= SideMargin;
  area.origin.y += TopMargin;
  area.size.height -= TopMargin + BottomMargin;
  return area;
}

NSArray *GWDesktopCleanUpOrder(NSArray *disks, NSArray *others, BOOL (^isRoot)(id disk))
{
  NSMutableArray *order = [NSMutableArray array];
  for (id disk in disks) {
    if (isRoot(disk)) {
      [order addObject:disk];
    }
  }
  for (id disk in disks) {
    if (!isRoot(disk)) {
      [order addObject:disk];
    }
  }
  [order addObjectsFromArray:others];
  return order;
}
