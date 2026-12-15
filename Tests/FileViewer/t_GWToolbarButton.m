/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWToolbarButton - every control in the browsing window's toolbar is as
 * tall as the search field beside them.  The toolbar sizes each item's view
 * to fit, which makes a bordered button or a segmented control the theme's
 * own height; a toolbar control keeps the height it is given instead.
 * Needs an X display. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/AppearanceMetrics.h"
#include "../../Workspace/FileViewer/GWToolbarButton.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSSegmentedControl *segments;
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

  START_SET("toolbar controls are as tall as the search field")
  height = GWToolbarControlHeight();
  PASS(height == METRICS_TEXT_INPUT_FIELD_HEIGHT,
       "the height is that of a text field such as the search field (%.0f)", height);

  segments = [GWToolbarSegments segmentsWithImagesNamed:[NSArray arrayWithObjects:@"GWToolbarBack",
                                                                  @"GWToolbarForward", nil]
                                           segmentWidth:30];
  [segments sizeToFit];
  PASS(NSHeight([segments frame]) == height,
       "segments keep that height when the toolbar fits them (%.0f)", NSHeight([segments frame]));
  PASS([segments segmentCount] == 2 && NSWidth([segments frame]) == 60
           && [segments widthForSegment:1] == 30,
       "and their width, each segment as wide as asked");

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
  END_SET("toolbar controls are as tall as the search field")

  [arp release];
  return 0;
}
