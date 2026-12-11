/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWToolbarButton - every button in the browsing window's toolbar is as
 * tall as the back and forward control.  The toolbar sizes each item's view
 * to fit, which makes a bordered button the theme's own button height;
 * a toolbar button keeps the height it is given instead.  Needs an X
 * display. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/FileViewer/GWToolbarButton.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSSegmentedControl *backForward;
  GWToolbarButton *button;
  GWToolbarMenuButton *menuButton;
  CGFloat height;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  /* The toolbar's images, at their real size, live in Workspace's bundle. */
  [[[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease] setName:@"GWToolbarBack"];
  [[[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease] setName:@"GWToolbarForward"];

  START_SET("toolbar buttons are as tall as back and forward")
  backForward = [[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 56, 10)] autorelease];
  [backForward setSegmentCount:2];
  [backForward setImage:[NSImage imageNamed:@"GWToolbarBack"] forSegment:0];
  [backForward setImage:[NSImage imageNamed:@"GWToolbarForward"] forSegment:1];
  [backForward sizeToFit];
  height = GWToolbarControlHeight();
  PASS(height >= 16 && height == NSHeight([backForward frame]),
       "the height is that of the back and forward control (%.0f, %.0f)", height,
       NSHeight([backForward frame]));

  button = [GWToolbarButton buttonWithImageNamed:@"NSMenuArrow" width:36];
  [button sizeToFit];
  PASS(NSHeight([button frame]) == height,
       "a button keeps that height when the toolbar fits it (%.0f)", NSHeight([button frame]));
  PASS(NSWidth([button frame]) == 36, "and its width");
  PASS([button bezelStyle] == NSTexturedRoundedBezelStyle && [button refusesFirstResponder],
       "it is a bordered toolbar button that takes no keyboard focus");

  menuButton = [GWToolbarMenuButton buttonWithImageNamed:@"NSMenuArrow" width:44];
  [menuButton sizeToFit];
  PASS(NSHeight([menuButton frame]) == height, "so does a button with a menu (%.0f)",
       NSHeight([menuButton frame]));
  PASS([menuButton menu] != nil, "which has its menu ready to fill");
  END_SET("toolbar buttons are as tall as back and forward")

  [arp release];
  return 0;
}
