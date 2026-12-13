/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_InfoWindowFocus - an Info window comes up with nothing chosen in it:
 * its icon is not highlighted and no field is being edited until the user
 * clicks one.  Tab still moves into its controls. */

#import "InfoWindow.h"
#import "SummaryInfoWindow.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *file = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_InfoFocus_%d.txt", (int)getpid()]];
  InfoWindow *info;
  NSWindow *window;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [@"words" writeToFile:file atomically:NO];

  info = [[InfoWindow alloc] initWithPath:file labelWriter:nil];
  window = [info window];
  [info show];
  /* What the window does when the window manager makes it key. */
  [window resignKeyWindow];
  [window becomeKeyWindow];

  START_SET("focus of a new Info window")

  PASS([window firstResponder] == window, "nothing in a new Info window has the focus");
  [window selectNextKeyView:nil];
  PASS([[window firstResponder] isKindOfClass:[NSView class]], "Tab moves into its controls");

  END_SET("focus of a new Info window")

  START_SET("focus of a new Summary Info window")
  {
    SummaryInfoWindow *summary = [SummaryInfoWindow new];
    NSWindow *panel;

    [summary showForPaths:[NSArray arrayWithObjects:file, NSTemporaryDirectory(), nil]];
    panel = [summary window];
    [panel resignKeyWindow];
    [panel becomeKeyWindow];
    PASS([panel firstResponder] == panel, "nothing in a new Summary Info window has the focus");
    [summary release];
  }
  END_SET("focus of a new Summary Info window")

  [info release];
  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  [arp release];
  return 0;
}
