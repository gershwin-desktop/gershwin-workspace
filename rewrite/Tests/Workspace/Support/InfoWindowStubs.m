/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stand-ins for the icon view and the item collection that the Info window
 * sources name but a test without a display never reaches. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

NSString *const GWItemCollectionSelectionDidChangeNotification =
    @"GWItemCollectionSelectionDidChangeNotification";

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

NSImage *GWIconForItemShowingPreview(GWItem *item, CGFloat size, BOOL preview)
{
  return nil;
}
