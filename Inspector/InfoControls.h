/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class FSNode;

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

/* A date and time as the Info windows show them; narrow places use
 * NSDateFormatterMediumStyle, the windows themselves the long style. */
NSString *InfoDateDescription(NSDate *date, NSDateFormatterStyle dateStyle);

/* The name an item shows under: the file name as the views show it, and the
 * translated "System Disk" for the root.  File names are never looked up in
 * the string table, where a folder called "Folder" would find the kind. */
NSString *InfoDisplayName(FSNode *node);

@interface NSPopUpButton (InfoLabels)
/* Fills the pop-up with the label names as the Label menu has them; the tag
 * of an item is the label number.  A label of -1 adds and selects Mixed,
 * shown but not offered, as it is not a label to give. */
- (void)setLabelItemsSelecting:(NSInteger)label;
@end
