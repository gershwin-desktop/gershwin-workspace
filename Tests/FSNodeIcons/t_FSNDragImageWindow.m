/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The window that carries dragged icons under the pointer is
 * override-redirect, so no window manager takes it over. It stays that way
 * once shown, and it goes exactly where it is moved. Its X background is
 * transparent: shown before anything is drawn in it, it is clear, not a
 * copy of the screen beneath. A compositor that finds it opaque then draws
 * a shadow around its whole rectangle. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

/* The window's pixel in the middle, as the X server holds it. */
static unsigned long middlePixel(Display *dpy, Window w)
{
  XWindowAttributes attributes;
  XImage *image;
  unsigned long pixel;

  XGetWindowAttributes(dpy, w, &attributes);
  image = XGetImage(dpy, w, attributes.width / 2, attributes.height / 2, 1, 1, AllPlanes, ZPixmap);
  pixel = XGetPixel(image, 0, 0);
  XDestroyImage(image);
  return pixel;
}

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

  /* Mapped as the X server maps it, before the application draws. */
  XMapRaised(dpy, w);
  XSync(dpy, False);
  PASS(middlePixel(dpy, w) == 0, "shown before it is drawn, it is clear (pixel 0x%lx)",
       middlePixel(dpy, w));
  XUnmapWindow(dpy, w);
  XSync(dpy, False);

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
