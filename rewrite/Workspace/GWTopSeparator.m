/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTopSeparator.h"

@implementation GWTopSeparator

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    /* Stays on the top edge and as wide as the window when it is resized. */
    [self setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
  }
  return self;
}

- (NSView *)hitTest:(NSPoint)point
{
  return nil;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor darkGrayColor] set];
  NSRectFill([self bounds]);
}

@end
