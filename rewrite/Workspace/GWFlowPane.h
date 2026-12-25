/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pane over the list of an Item Flow view (S-VIEW-344): the carousel
 * of the ItemFlow framework, the front item's name and kind under it, a
 * scroller through the items, and the divider at its bottom edge that
 * sets its height against the list (S-VIEW-381).  Built only when the
 * framework is installed (GNUmakefile). */

#import <AppKit/AppKit.h>

@class GWFlowPane;
@class GWItem;

@protocol GWFlowPaneDelegate <NSObject>
/* The user turned the carousel (a click, a key, the wheel or the
 * scroller): item is in front now and becomes the selection. */
- (void)flowPane:(GWFlowPane *)pane didBringItemToFront:(GWItem *)item;
/* A double click on the front item. */
- (void)flowPane:(GWFlowPane *)pane openItem:(GWItem *)item;
/* A key the carousel does not take; it belongs to the list. */
- (void)flowPane:(GWFlowPane *)pane passKeyDown:(NSEvent *)event;
/* The divider was dragged to height (the pane's height it asks for, in
 * points); done is YES when the button came up. */
- (void)flowPane:(GWFlowPane *)pane dividerAskedForHeight:(CGFloat)height done:(BOOL)done;
@end

@interface GWFlowPane : NSView
@property (nonatomic, weak) id<GWFlowPaneDelegate> delegate;
/* The items in the list's order and the one to show in front: the first
 * of the selection.  Unchanged items keep their pictures. */
- (void)setItems:(NSArray *)items frontItem:(GWItem *)front;
@property (nonatomic, readonly, strong) GWItem *frontItem;
@end
