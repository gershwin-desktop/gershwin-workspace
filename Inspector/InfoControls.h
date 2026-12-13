/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Controls the Info windows build alike. */

/* Rows and sections are laid out from the top down. */
@interface InfoFlippedView : NSView
@end

/* A borderless, selectable text; owned by the caller. */
NSTextField *InfoMakeText(NSFont *font, NSTextAlignment align);

/* Adds a row of a right-aligned caption and a value to a flipped view as
 * wide as `width`, at *y, which it moves to the next row; returns the value
 * field.  A value of more than one line wraps at words. */
NSTextField *InfoAddRow(NSView *body, NSString *caption, CGFloat width, NSUInteger lines,
                        CGFloat *y);

/* Makes the window come up with nothing focused; Tab still moves into its
 * controls.  Called once its views are in place. */
void InfoStartUnfocused(NSWindow *window);

/* A date and time as the Info windows show them; narrow places use
 * NSDateFormatterMediumStyle, the windows themselves the long style. */
NSString *InfoDateDescription(NSDate *date, NSDateFormatterStyle dateStyle);

@interface NSPopUpButton (InfoLabels)
/* Fills the pop-up with the label names as the Label menu has them; the tag
 * of an item is the label number.  A label of -1 adds and selects Mixed,
 * shown but not offered, as it is not a label to give. */
- (void)setLabelItemsSelecting:(NSInteger)label;
@end
