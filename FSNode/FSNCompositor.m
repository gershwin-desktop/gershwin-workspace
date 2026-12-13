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
