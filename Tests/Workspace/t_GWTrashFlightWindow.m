/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The window the icons fly to the Trash in is override-redirect, like the
 * window of dragged icons: no window manager takes it over, so its
 * compositor draws no shadow around the window's whole rectangle while the
 * icons in it are cut to their shape. */

#include "../../Workspace/GWTrashFlight.m"
#include "../../Workspace/GWTrashFlightPath.m"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GSDisplayServer *server;
  GWTrashFlight *flight;
  NSWindow *overlay;
  XWindowAttributes attributes;

  [NSApplication sharedApplication];
  server = GSCurrentServer();

  flight = [[GWTrashFlight alloc] initWithItems:[NSArray array]
                                      trashRect:NSMakeRect(500, 10, 48, 48)
                                     completion:NULL];
  [flight _createOverlayWindowIfNeeded];
  overlay = [flight valueForKey:@"overlay"];
  PASS(overlay != nil, "the flight has its window");

  XGetWindowAttributes((Display *)[server serverDevice],
                       (Window)[server windowDevice:[overlay windowNumber]], &attributes);
  PASS(attributes.override_redirect == True, "the flight's window is override-redirect");

  [flight release];
  [pool release];
  return 0;
}
