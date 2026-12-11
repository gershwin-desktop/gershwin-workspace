/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The buttons of the browsing window's toolbar.  All of them are as tall as
 * the back and forward control beside them. */

#import <AppKit/AppKit.h>

/* The height of a toolbar control: what the back and forward control, with
 * its images, fits itself to under the current theme. */
CGFloat GWToolbarControlHeight(void);

/* A bordered toolbar button with an image.  The toolbar fits every item's
 * view to its content, which makes a bordered button the theme's own button
 * height, taller than a segmented control; this one keeps the height it is
 * given. */
@interface GWToolbarButton : NSButton
+ (instancetype)buttonWithImageNamed:(NSString *)imageName width:(CGFloat)width;
@end

/* A toolbar button that drops its menu below itself on a press. */
@interface GWToolbarMenuButton : GWToolbarButton
@end
