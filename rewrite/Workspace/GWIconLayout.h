/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view: one cell per item, an icon above a name plate, filled in
 * reading order.  It only lays out, draws and hit-tests; what a click
 * means is the host's business. */

#import "GWLayoutHost.h"

@interface GWIconLayout : NSView <GWLayoutView>
@property (nonatomic, weak) id<GWLayoutHost> host;

/* Re-flows the cells for a visible width; the view is at least minHeight
 * tall so it fills the scroll view. */
- (void)tileForWidth:(CGFloat)width minimumHeight:(CGFloat)minHeight;
- (NSInteger)indexOfItemAtPoint:(NSPoint)point;
@end
