/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The window that carries dragged icons under the pointer is
 * override-redirect, so no window manager takes it over and its compositor
 * draws no shadow around the window's whole rectangle. It stays that way
 * once shown, and it goes exactly where it is moved. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>

static Bool overrideRedirect(Display *dpy, Window w)
{
  XWindowAttributes attributes;

  XGetWindowAttributes(dpy, w, &attributes);
  return attributes.override_redirect;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GSDisplayServer *server;
  NSWindow *window;
  Display *dpy;
  Window w;

  [NSApplication sharedApplication];
  server = GSCurrentServer();
  dpy = (Display *)[server serverDevice];

  /* Made the way FSNIconDragSession makes its overlay. */
  window = [[NSWindow alloc] initWithContentRect:NSMakeRect(40, 50, 120, 90)
                                       styleMask:NSBorderlessWindowMask
                                         backing:NSBackingStoreNonretained
                                           defer:NO];
  [window setLevel:NSPopUpMenuWindowLevel];
  w = (Window)[server windowDevice:[window windowNumber]];

  PASS(overrideRedirect(dpy, w) == False, "an ordinary borderless window is managed");

  FSNMakeDragImageWindow(window);
  XSync(dpy, False);
  PASS(overrideRedirect(dpy, w) == True, "a drag image window is override-redirect");

  [window orderFront:nil];
  XSync(dpy, False);
  PASS(overrideRedirect(dpy, w) == True, "it stays override-redirect once shown");

  [window setFrameOrigin:NSMakePoint(200, 150)];
  XSync(dpy, False);
  PASS(NSEqualPoints([window frame].origin, NSMakePoint(200, 150)), "it moves where it is told");

  [window close];
  [pool release];
  return 0;
}
