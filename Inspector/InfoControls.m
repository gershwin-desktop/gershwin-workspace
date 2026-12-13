/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoControls.h"
#import "AppearanceMetrics.h"
#import "FSNFunctions.h"

@implementation InfoFlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end

NSTextField *InfoMakeText(NSFont *font, NSTextAlignment align)
{
  NSTextField *f = [[NSTextField alloc] initWithFrame:NSZeroRect];

  [f setFont:font];
  [f setBezeled:NO];
  [f setDrawsBackground:NO];
  [f setEditable:NO];
  [f setSelectable:YES];
  [f setAlignment:align];
  return f;
}

void InfoStartUnfocused(NSWindow *window)
{
  /* A window that becomes key with nothing focused would focus the first
   * view of its key loop, and show it selected.  The content view starts
   * the loop instead: it takes no focus, and Tab goes on from it into the
   * controls. */
  [window recalculateKeyViewLoop];
  [window setInitialFirstResponder:[window contentView]];
}

NSTextField *InfoAddRow(NSView *body, NSString *caption, CGFloat width, NSUInteger lines,
                        CGFloat *y)
{
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  NSTextField *cap = InfoMakeText(METRICS_FONT_SYSTEM_BOLD_11, NSRightTextAlignment);
  NSTextField *val = InfoMakeText(METRICS_FONT_SYSTEM_REGULAR_11, NSLeftTextAlignment);

  [cap setSelectable:NO];
  [cap setStringValue:caption];
  [cap setFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, *y, METRICS_INFO_CAPTION_WIDTH,
                           METRICS_INFO_LINE_HEIGHT)];
  [val setFrame:NSMakeRect(valueX, *y, width - valueX - METRICS_INFO_SIDE_MARGIN,
                           METRICS_INFO_LINE_HEIGHT * lines)];
  if (lines > 1) {
    [[val cell] setWraps:YES];
  }
  else {
    /* Paths and kinds can be longer than the window is wide; the ends say most. */
    [[val cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  }
  [body addSubview:cap];
  [body addSubview:val];
  [cap release];
  [val release];
  *y += METRICS_INFO_LINE_HEIGHT * lines + METRICS_INFO_LINE_GAP;
  return val;
}

NSString *InfoDateDescription(NSDate *date, NSDateFormatterStyle dateStyle)
{
  NSDateFormatter *f = [[[NSDateFormatter alloc] init] autorelease];

  [f setFormatterBehavior:NSDateFormatterBehavior10_4];
  [f setDateStyle:dateStyle];
  [f setTimeStyle:NSDateFormatterShortStyle];
  return [f stringFromDate:date];
}

@implementation NSPopUpButton (InfoLabels)

- (void)setLabelItemsSelecting:(NSInteger)label
{
  [self removeAllItems];
  if (label < 0) {
    [self addItemWithTitle:NSLocalizedString(@"Mixed", @"Value differs between the items")];
    [[self lastItem] setTag:-1];
  }
  /* The same names as the Label menus.  Only the names: a pop-up shows
   * an item's picture in place of its arrows. */
  for (NSMenuItem *item in FSNLabelMenuItems(NULL, nil)) {
    [self addItemWithTitle:[item title]];
    [[self lastItem] setTag:[item tag]];
  }
  [self selectItemAtIndex:label < 0 ? 0 : MIN(label, 7)];
}

@end
