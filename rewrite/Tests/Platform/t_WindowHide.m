/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-305: Hide of an X11 application that does not announce it asks
 * the window manager to minimize each of its windows (the ICCCM
 * WM_CHANGE_STATE request to the root, state iconic).  The test plays the
 * window manager on a private X server. */

#import "GWWindowServer.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <X11/Xlib.h>
#include <X11/Xutil.h>

/* The next client message the window manager side receives, waiting up to
 * a second; type 0 when none came. */
static XClientMessageEvent NextMessage(Display *wm)
{
  XEvent event;

  memset(&event, 0, sizeof(event));
  for (int tries = 0; tries < 100; tries++) {
    while (XPending(wm) > 0) {
      XNextEvent(wm, &event);
      if (event.type == ClientMessage) {
        return event.xclient;
      }
    }
    usleep(10000);
  }
  memset(&event, 0, sizeof(event));
  return event.xclient;
}

int main(void)
{
  @autoreleasepool {
    NSString *display = StartPrivateServer();
    Display *wm;
    Window window;
    GWWindowServer *server;
    XClientMessageEvent message;

    if (display == nil) {
      PASS(NO, "a private X server starts");
      return 0;
    }
    wm = XOpenDisplay([display UTF8String]);
    /* Only one client may redirect the root: we are the window manager. */
    XSelectInput(wm, DefaultRootWindow(wm), SubstructureRedirectMask | SubstructureNotifyMask);
    window = XCreateSimpleWindow(wm, DefaultRootWindow(wm), 0, 0, 100, 100, 0, 0, 0);
    XSync(wm, False);
    server = [[GWWindowServer alloc] initWithDisplayName:display];

    START_SET("S-PLAT-305 Hide minimizes the application's windows")
    PASS([server minimizeWindow:window], "minimizing is requested");
    message = NextMessage(wm);
    PASS(message.message_type == XInternAtom(wm, "WM_CHANGE_STATE", False) &&
             message.window == window && message.format == 32 && message.data.l[0] == IconicState,
         "as a WM_CHANGE_STATE request for the window, state iconic");
    PASS(![server minimizeWindow:0], "no window, nothing to minimize");
    END_SET("S-PLAT-305 Hide minimizes the application's windows")

    START_SET("S-PLAT-305 Show All maps the windows again")
    {
      XEvent event;
      BOOL mapRequested = NO;
      PASS([server restoreWindow:window], "restoring is requested");
      for (int tries = 0; tries < 100 && !mapRequested; tries++) {
        while (XPending(wm) > 0) {
          XNextEvent(wm, &event);
          if (event.type == MapRequest && event.xmaprequest.window == window) {
            mapRequested = YES;
          }
        }
        usleep(10000);
      }
      PASS(mapRequested, "as a map of the window, the way out of the iconic state");
      PASS(![server restoreWindow:0], "no window, nothing to restore");
    }
    END_SET("S-PLAT-305 Show All maps the windows again")

    START_SET("S-PLAT-305 without a display")
    {
      GWWindowServer *absent = [[[GWWindowServer alloc] initWithDisplayName:@":1999"] autorelease];
      BOOL minimized = [absent minimizeWindow:window];
      BOOL closed = [absent closeWindow:window];
      BOOL restored = [absent restoreWindow:window];
      PASS(!minimized && !closed && !restored,
           "minimizing, restoring and closing answer NO and never raise");
    }
    END_SET("S-PLAT-305 without a display")

    [server close];
    [server release];
    XCloseDisplay(wm);
    StopPrivateServer();
  }
  return 0;
}
