/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_TRASH_BAR_H
#define GW_TRASH_BAR_H

#import <AppKit/AppKit.h>

/* The bar across the top of a window showing the Trash: its name, and an
 * Empty button at the right end that sends "action" to "target". */
@interface GWTrashBar : NSView {
  NSTextField *_titleField;
  NSButton *_emptyButton;
}

+ (CGFloat)preferredHeight;

- (id)initWithFrame:(NSRect)frame target:(id)target action:(SEL)action;

- (NSButton *)emptyButton;

/* Whether there is anything to empty. */
- (void)setCanEmpty:(BOOL)flag;

@end

#endif /* GW_TRASH_BAR_H */
