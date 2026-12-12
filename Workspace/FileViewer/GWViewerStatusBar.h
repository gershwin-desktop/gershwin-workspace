/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The strip along the bottom of a browsing window that says what the
 * folder holds and how much room its disk has left. */

#import <AppKit/AppKit.h>

@interface GWViewerStatusBar : NSView {
  NSString *_text;
}

/* The height of the resize corner's grow box, which fits a line of text. */
+ (CGFloat)preferredHeight;

- (void)setText:(NSString *)text;
- (NSString *)text;

@end
