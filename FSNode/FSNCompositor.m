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

  /* A window manager that takes the window over makes it a client window:
   * its compositor draws a shadow around the whole rectangle unless it
   * finds the edges transparent, and it looks before the window has drawn
   * anything, when the X server has filled it with the screen beneath (the
   * X11 backend leaves new windows without a background). On a slow
   * machine it found that, and the icons cut to their shape floated in the
   * shadow of a rectangle. Override-redirect windows get no shadow, and a
   * drag image has no use for a window manager anyway. */
  attributes.override_redirect = True;
  XChangeWindowAttributes(dpy, w, CWOverrideRedirect, &attributes);
#endif
}
