/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoControls.h"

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

@implementation NSPopUpButton (InfoLabels)

- (void)setLabelItemsSelecting:(NSInteger)label
{
  /* Looked up in the application table, where the Label menu gets them. */
  NSArray *names = [NSArray arrayWithObjects:@"None", @"Red", @"Orange", @"Yellow", @"Green",
                                             @"Blue", @"Purple", @"Grey", nil];
  NSUInteger i;

  [self removeAllItems];
  if (label < 0) {
    [self addItemWithTitle:NSLocalizedString(@"Mixed", @"Value differs between the items")];
    [[self lastItem] setTag:-1];
  }
  for (i = 0; i < [names count]; i++) {
    [self addItemWithTitle:NSLocalizedString([names objectAtIndex:i], @"")];
    [[self lastItem] setTag:i];
  }
  [self selectItemAtIndex:label < 0 ? 0 : MIN(label, 7)];
}

@end
