/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The cell of a sidebar row: a section title in small grey capitals, or a
 * place with its icon whose name turns white while its row is lit. */

#import <AppKit/AppKit.h>

@interface GWSidebarCell : NSBrowserCell {
  NSColor *_textColor;
}

- (instancetype)initAsHeader:(BOOL)header;

/* Takes the text color for a row of the sidebar: grey for a section
 * title, the selected row text color for the chosen place, the plain
 * control text color otherwise. */
- (void)takeTextColorForHeader:(BOOL)header selected:(BOOL)selected inView:(NSView *)view;

- (void)setTextColor:(NSColor *)color;
- (NSColor *)textColor;

@end
