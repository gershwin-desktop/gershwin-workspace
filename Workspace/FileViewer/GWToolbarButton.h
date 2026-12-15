/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The controls of the browsing window's toolbar.  All of them are as tall
 * as the search field beside them. */

#import <AppKit/AppKit.h>

/* The height of a toolbar control: a text field's, which the search field
 * has. */
CGFloat GWToolbarControlHeight(void);

/* A segmented control of image segments, each a tool.  The toolbar fits
 * every item's view to its content, which makes a segmented control the
 * theme's own height, taller than the search field; this one keeps the size
 * it is given. */
@interface GWToolbarSegments : NSSegmentedControl
+ (instancetype)segmentsWithImagesNamed:(NSArray *)imageNames segmentWidth:(CGFloat)width;
@end

/* A bordered toolbar button with an image.  The toolbar fits every item's
 * view to its content, which makes a bordered button the theme's own button
 * height, taller than the search field; this one keeps the height it is
 * given. */
@interface GWToolbarButton : NSButton
+ (instancetype)buttonWithImageNamed:(NSString *)imageName width:(CGFloat)width;
@end

/* A toolbar button that drops its menu below itself on a press. */
@interface GWToolbarMenuButton : GWToolbarButton
@end
