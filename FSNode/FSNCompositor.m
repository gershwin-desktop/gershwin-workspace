/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import "FSNFunctions.h"

#ifndef _WIN32
#include <X11/Xlib.h>
#endif

BOOL FSNCompositingManagerRunning(void)
{
#ifdef _WIN32
  return NO;
#else
  GSDisplayServer *server = GSCurrentServer();
  Display *dpy;
  char name[32];

  /* Only the X11 backend's device is an X Display. */
  if ([server isKindOfClass: NSClassFromString(@"XGServer")] == NO)
    {
      return NO;
    }
  dpy = (Display *)[server serverDevice];
  /* The EWMH announcement of a compositing manager, the one the X11 backend
   * checks before it leaves a non-opaque window unshaped. */
  snprintf(name, sizeof(name), "_NET_WM_CM_S%d", DefaultScreen(dpy));
  return XGetSelectionOwner(dpy, XInternAtom(dpy, name, False)) != None;
#endif
}

void FSNMakeDragImageWindow(NSWindow *window)
{
#ifndef _WIN32
  GSDisplayServer *server = GSServerForWindow(window);
  Display *dpy;
  Window w;
  XSetWindowAttributes attributes;

  if ([server isKindOfClass: NSClassFromString(@"XGServer")] == NO)
    {
      return;
    }
  dpy = (Display *)[server serverDevice];
  w = (Window)[server windowDevice: [window windowNumber]];

  /* Without a background of its own, which the X11 backend never gives a
   * window, a window being shown is filled with a copy of the screen
   * beneath, opaque, until the application has drawn in it. The window
   * manager's compositor decides from the window's first pixels whether to
   * draw a shadow around its whole rectangle, and on a slow machine it saw
   * that copy: the icons, cut to their shape, floated in the shadow of a
   * rectangle. A transparent background is what the X server shows it
   * with instead (pixel 0 is transparent black in a window with alpha). */
  XSetWindowBackground(dpy, w, 0);

  /* A drag image has no use for a window manager. */
  attributes.override_redirect = True;
  XChangeWindowAttributes(dpy, w, CWOverrideRedirect, &attributes);
#endif
}
