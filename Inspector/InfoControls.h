/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* Controls the Info windows build alike. */

/* A borderless, selectable text; owned by the caller. */
NSTextField *InfoMakeText(NSFont *font, NSTextAlignment align);

@interface NSPopUpButton (InfoLabels)
/* Fills the pop-up with the label names as the Label menu has them; the tag
 * of an item is the label number.  A label of -1 adds and selects Mixed,
 * shown but not offered, as it is not a label to give. */
- (void)setLabelItemsSelecting:(NSInteger)label;
@end
