/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWTrashBar.h"
#import "AppearanceMetrics.h"
#import "GWViewerChrome.h"

/* As tall as the search bar's top row, so the two bars look alike. */
static const CGFloat kBarHeight = 30.0;
static const CGFloat kMargin = 8.0;

@implementation GWTrashBar

+ (CGFloat)preferredHeight
{
  return kBarHeight;
}

- (id)initWithFrame:(NSRect)frame target:(id)target action:(SEL)action
{
  self = [super initWithFrame:frame];
  if (self) {
    _titleField = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [_titleField setEditable:NO];
    [_titleField setSelectable:NO];
    [_titleField setBezeled:NO];
    [_titleField setBordered:NO];
    [_titleField setDrawsBackground:NO];
    [_titleField setFont:METRICS_FONT_SYSTEM_BOLD_11];
    /* "Recycler" is the Trash's name throughout the application's strings. */
    [_titleField setStringValue:NSLocalizedString(@"Recycler", @"")];
    [_titleField sizeToFit];
    [self addSubview:_titleField];
    [_titleField release];

    _emptyButton = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_emptyButton setButtonType:NSMomentaryPushInButton];
    [_emptyButton setBezelStyle:NSRoundedBezelStyle];
    [_emptyButton setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_emptyButton setTitle:NSLocalizedString(@"Empty", @"")];
    [_emptyButton setTarget:target];
    [_emptyButton setAction:action];
    [_emptyButton sizeToFit];
    [_emptyButton setFrameSize:NSMakeSize(NSWidth([_emptyButton frame]) + kMargin,
                                          METRICS_BUTTON_SMALL_HEIGHT + 3)];
    [self addSubview:_emptyButton];
    [_emptyButton release];

    [self setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [self resizeSubviewsWithOldSize:frame.size];
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (NSButton *)emptyButton
{
  return _emptyButton;
}

- (void)setCanEmpty:(BOOL)flag
{
  [_emptyButton setEnabled:flag];
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  NSRect b = [self bounds];
  CGFloat mid = floor(NSMidY(b));
  NSSize title = [_titleField frame].size;
  NSSize button = [_emptyButton frame].size;

  [_titleField setFrameOrigin:NSMakePoint(kMargin, mid - floor(title.height / 2))];
  [_emptyButton setFrameOrigin:NSMakePoint(NSMaxX(b) - kMargin - button.width,
                                           mid - floor(button.height / 2))];
}

- (void)drawRect:(NSRect)rect
{
  [GWViewerChrome drawBarInBounds:[self bounds] dirtyRect:rect];
}

@end
