/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a layout view asks of its window controller and what the controller
 * asks of a layout.  The layouts only draw and hit-test; selection, opening
 * and commands stay in the controller, so every view type behaves the same
 * (PLAN section 7). */

#import <AppKit/AppKit.h>

@class GWItem;

typedef NS_ENUM(NSInteger, GWItemPart) {
  GWItemPartWhole = 0,
  GWItemPartIcon,
  GWItemPartLabel
};

@protocol GWLayoutHost <NSObject>
/* The shown items in model order. */
- (NSArray *)layoutItems;
- (BOOL)layoutItemIsSelected:(GWItem *)item;
/* One click gesture; item is nil on the background. */
- (void)layoutClickItem:(GWItem *)item modifiers:(NSUInteger)modifiers;
/* A layout with a selection of its own (a table) reports the whole set. */
- (void)layoutSetSelectedItems:(NSArray *)items;
- (void)layoutOpenItem:(GWItem *)item;
/* Escape: give up the pending Cut. */
- (void)layoutCancelOperation;
@end

@protocol GWLayoutView <NSObject>
- (void)reloadItems;
- (void)refreshSelection;
/* In the layout view's own coordinates. */
- (NSRect)rectOfPart:(GWItemPart)part forItemAtIndex:(NSUInteger)index;
@end

/* The picture of an item at a square size; cached by kind and extension
 * so a folder of thousands of files asks the system a handful of times. */
NSImage *GWIconForItem(GWItem *item, CGFloat size);
