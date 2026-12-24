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

NSDictionary *GWDesktopKeptPlaces(NSDictionary *stored, NSDictionary *shown, NSArray *names,
                                  NSMutableSet *kept)
{
  NSMutableDictionary *places = [NSMutableDictionary dictionaryWithDictionary:stored];
  NSSet *present = [NSSet setWithArray:names];
  for (NSString *name in shown) {
    if (![present containsObject:name]) {
      [places removeObjectForKey:name];
      [kept removeObject:name];
    }
    else if ([places objectForKey:name] == nil) {
      [places setObject:[shown objectForKey:name] forKey:name];
      [kept addObject:name];
    }
  }
  return places;
}

NSString *const GWDesktopActivateApplicationMessage = @"_ACTIVATE_APPLICATION";

BOOL GWDesktopEventActivates(NSEventType type, BOOL applicationActive)
{
  return GWDesktopEventReportsFrontmost(type) && !applicationActive;
}

BOOL GWDesktopEventReportsFrontmost(NSEventType type)
{
  return type == NSLeftMouseDown || type == NSRightMouseDown;
}

BOOL GWDesktopStackPressClearsSelection(NSPoint point, NSArray *ownFrames, BOOL overForeignWindow,
                                        BOOL overIcon, BOOL renaming)
{
  if (overForeignWindow || overIcon || renaming) {
    return NO;
  }
  for (NSValue *frame in ownFrames) {
    if (NSPointInRect(point, [frame rectValue])) {
      return NO;
    }
  }
  return YES;
}

NSString *GWDesktopEnsureFolders(NSString *home, NSArray *names)
{
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *name in names) {
    NSString *path = [home stringByAppendingPathComponent:name];
    BOOL folder = NO;
    if (!([files fileExistsAtPath:path isDirectory:&folder] && folder) &&
        ![files createDirectoryAtPath:path
            withIntermediateDirectories:YES
                             attributes:nil
                                  error:NULL]) {
      return path;
    }
  }
  return nil;
}

NSArray *GWDesktopTakeArrivals(NSMutableSet *awaited, NSArray *names)
{
  NSMutableArray *arrived = [NSMutableArray array];
  for (NSString *name in names) {
    if ([awaited containsObject:name]) {
      [arrived addObject:name];
      [awaited removeObject:name];
    }
  }
  return arrived;
}
