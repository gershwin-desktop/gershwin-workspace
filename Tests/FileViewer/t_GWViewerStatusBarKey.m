/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWViewerStatusBarKey - the strip along the bottom of a browsing window
 * is drawn as the theme draws a toolbar, which can look different in the
 * key or main window, so it is redrawn whenever its window becomes or stops
 * being key or main. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/FileViewer/GWViewerStatusBar.m"

/* A borderless window can be key or main only if it says so. */
@interface KeyableWindow : NSWindow
@end

@implementation KeyableWindow
- (BOOL)canBecomeKeyWindow
{
  return YES;
}

- (BOOL)canBecomeMainWindow
{
  return YES;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *window;
  GWViewerStatusBar *bar;

  [NSApplication sharedApplication];

  START_SET("status bar follows its window's key state")
  window = [[KeyableWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 60)
                                            styleMask:NSBorderlessWindowMask
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
  bar = [[GWViewerStatusBar alloc]
      initWithFrame:NSMakeRect(0, 0, 200, [GWViewerStatusBar preferredHeight])];
  [[window contentView] addSubview:bar];
  [window orderFront:nil];

  [window makeKeyWindow];
  [window display];
  [window resignKeyWindow];
  PASS([bar needsDisplay], "the status bar is redrawn when its window stops being key");

  [window display];
  [window makeKeyWindow];
  PASS([bar needsDisplay], "the status bar is redrawn when its window becomes key");

  [window display];
  [window makeMainWindow];
  PASS([bar needsDisplay], "the status bar is redrawn when its window becomes main");

  [window display];
  [window resignMainWindow];
  PASS([bar needsDisplay], "the status bar is redrawn when its window stops being main");

  [window display];
  [bar removeFromSuperview];
  [window resignKeyWindow];
  [window makeKeyWindow];
  [window makeMainWindow];
  [window resignMainWindow];
  PASS(![bar needsDisplay], "once out of the window it no longer follows the window");
  [bar release];
  END_SET("status bar follows its window's key state")

  [arp release];
  return 0;
}
