/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWNetworkHeader.h"
#import "GWLocalization.h"
#import "GWNetworkCommands.h"
#import "GWPanelMetrics.h"

/* As tall as the Trash's bar, which takes the same place (S-VIEW-306). */
const CGFloat GWNetworkHeaderHeight = 29;

static const CGFloat ChromeFontSize = 11;

static NSFont *ChromeFont(void)
{
  return [NSFont systemFontOfSize:ChromeFontSize];
}

@implementation GWNetworkHeader {
  NSTextField *_label;
  NSButton *_connectAs;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    NSString *title = GWLocalized(@"Connect As...", @"button");
    CGFloat text = [title sizeWithAttributes:@{ NSFontAttributeName : ChromeFont() }].width;
    _connectAs = [[NSButton alloc]
        initWithFrame:NSMakeRect(0, 0, MAX(GWMetricsButtonMinWidth, ceil(text) + 2 * GWPanelGap),
                                 GWMetricsButtonHeight)];
    [_connectAs setTitle:title];
    [_connectAs setBezelStyle:NSRoundedBezelStyle];
    [_connectAs setFont:ChromeFont()];
    [_connectAs setTarget:self];
    [_connectAs setAction:@selector(connectAs:)];
    [self addSubview:_connectAs];
    _label = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [_label setEditable:NO];
    [_label setSelectable:NO];
    [_label setBezeled:NO];
    [_label setDrawsBackground:NO];
    [_label setFont:ChromeFont()];
    [self addSubview:_label];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(userChanged:)
                                                 name:GWNetworkUserDidChangeNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setHost:(NSString *)host
{
  _host = [host copy];
  [_label setStringValue:[self text]];
}

- (void)userChanged:(NSNotification *)note
{
  if ([[note object] isEqual:_host]) {
    [_label setStringValue:[self text]];
  }
}

- (NSString *)text
{
  NSString *user = _host != nil ? [GWNetworkCommands userOfServer:_host] : nil;
  return [NSString
      stringWithFormat:GWLocalized(@"Connected as: %@", @"header of a server window"),
                       [user length] > 0 ? user : GWLocalized(@"Guest", @"connected as a guest")];
}

- (void)connectAs:(id)sender
{
  if (_host != nil) {
    [GWNetworkCommands connectAsToServer:_host inWindow:[self window]];
  }
}

- (void)setFrame:(NSRect)frame
{
  CGFloat height =
      ceil([@"Connected as:" sizeWithAttributes:@{ NSFontAttributeName : ChromeFont() }].height);
  [super setFrame:frame];
  [_connectAs
      setFrameOrigin:NSMakePoint(NSWidth(frame) - GWMetricsLabelGap - NSWidth([_connectAs frame]),
                                 floor((NSHeight(frame) - GWMetricsButtonHeight) / 2))];
  [_label setFrame:NSMakeRect(GWMetricsLabelGap, floor((NSHeight(frame) - height) / 2),
                              NSMinX([_connectAs frame]) - 2 * GWMetricsLabelGap, height)];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(dirty);
  [[NSColor colorWithCalibratedWhite:0.33 alpha:1] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth([self bounds]), 1));
}

@end
