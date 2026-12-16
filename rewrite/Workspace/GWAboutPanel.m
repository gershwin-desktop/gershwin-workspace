/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAboutPanel.h"

static const CGFloat PanelWidth = 280;
static const CGFloat IconSize = 64;

static NSTextField *CenteredLabel(NSString *text, NSFont *font, CGFloat y)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(10, y, PanelWidth - 20, 20)];
  [label setStringValue:text];
  [label setFont:font];
  [label setAlignment:NSCenterTextAlignment];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  return label;
}

@implementation GWAboutPanel

+ (NSPanel *)makePanel
{
  NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, 170)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [panel setTitle:@"About Workspace"];
  /* Closing only hides it, so the next request shows the same panel. */
  [panel setReleasedWhenClosed:NO];
  [panel setHidesOnDeactivate:NO];
  NSView *content = [panel contentView];

  NSImageView *icon = [[NSImageView alloc]
      initWithFrame:NSMakeRect((PanelWidth - IconSize) / 2, 96, IconSize, IconSize)];
  [icon setImage:[NSApp applicationIconImage]];
  [icon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [content addSubview:icon];

  NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
  NSString *version = [info objectForKey:@"CFBundleShortVersionString"]
                          ?: [info objectForKey:@"ApplicationRelease"];
  [content addSubview:CenteredLabel(@"Workspace", [NSFont boldSystemFontOfSize:14], 66)];
  if ([version length] > 0) {
    [content addSubview:CenteredLabel([NSString stringWithFormat:@"Version %@", version],
                                      [NSFont systemFontOfSize:11], 44)];
  }
  [content
      addSubview:CenteredLabel(@"The Gershwin file manager", [NSFont systemFontOfSize:11], 18)];
  [panel center];
  return panel;
}

+ (void)show
{
  static NSPanel *panel;
  if (panel == nil) {
    panel = [self makePanel];
  }
  [panel makeKeyAndOrderFront:nil];
}

@end
