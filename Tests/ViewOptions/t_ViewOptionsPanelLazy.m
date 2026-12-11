/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Workspace makes the View Options controller while it launches, so the
 * controller must not build its window until the window is first shown:
 * building it costs the launch tens of milliseconds for a panel most
 * sessions never open.  Needs a display. */

#import "GWViewOptionsPanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWViewOptionsPanel *options;

  [NSApplication sharedApplication];

  options = [GWViewOptionsPanel sharedPanel];
  PASS([options isPanelLoaded] == NO, "making the controller builds no window");
  PASS([options hasViewerToEdit] == NO, "with no viewer open there is nothing to edit");
  PASS([options isPanelLoaded] == NO, "asking whether there is a viewer to edit builds no window");

  [options showForMainWindow];
  PASS([options isPanelLoaded] && [[options panel] isVisible],
       "showing the controller builds and shows its window");
  PASS([[[options panel] title] length] > 0, "the shown window has its title");

  [pool release];
  return 0;
}
