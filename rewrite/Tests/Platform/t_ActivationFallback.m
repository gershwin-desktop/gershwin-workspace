/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-303 (Q-B-0234): the X11 part of activating an application: an
 * activate-window request on a window of the process or of a process it
 * started, and when there is none a raise by process id.  The test plays
 * the window manager on a private X server. */

#import "GWWindowServer.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <X11/Xlib.h>

static Display *wm;

static Atom A(const char *name)
{
  return XInternAtom(wm, name, False);
}

static void SetLongs(Window window, const char *property, const char *type, const long *values,
                     int count)
{
  XChangeProperty(wm, window, A(property), A(type), 32, PropModeReplace,
                  (const unsigned char *)values, count);
  XSync(wm, False);
}

/* A mapped window published by process pid. */
static Window PublishedWindow(long pid)
{
  Window window = XCreateSimpleWindow(wm, DefaultRootWindow(wm), 0, 0, 100, 100, 0, 0, 0);

  SetLongs(window, "_NET_WM_PID", "CARDINAL", &pid, 1);
  XMapWindow(wm, window);
  XSync(wm, False);
  return window;
}

static void PublishList(Window *windows, int count)
{
  long list[4];

  for (int i = 0; i < count; i++) {
    list[i] = (long)windows[i];
  }
  SetLongs(DefaultRootWindow(wm), "_NET_CLIENT_LIST", "WINDOW", list, count);
}

/* The next client message the window manager side receives, waiting up to
 * a second; type 0 when none came. */
static XClientMessageEvent NextMessage(void)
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
    GWWindowServer *server;
    XClientMessageEvent message;
    Window own, child, stranger, list[3];
    NSSet *started = [NSSet setWithObject:@(700)];

    if (display == nil) {
      PASS(NO, "a private X server starts");
      return 0;
    }
    wm = XOpenDisplay([display UTF8String]);
    XSelectInput(wm, DefaultRootWindow(wm), SubstructureRedirectMask | SubstructureNotifyMask);
    server = [[GWWindowServer alloc] initWithDisplayName:display];
    [server setApplicationActivationMessage:@"_TEST_ACTIVATE_APPLICATION"];
    stranger = PublishedWindow(900);
    child = PublishedWindow(700);
    own = PublishedWindow(600);

    START_SET("S-PLAT-303 activate-window request on the application's windows")
    list[0] = stranger;
    list[1] = own;
    PublishList(list, 2);
    PASS([server activateApplicationWithPid:600 startedProcesses:started], "a window is activated");
    message = NextMessage();
    PASS(message.message_type == A("_NET_ACTIVE_WINDOW") && message.window == own,
         "its own window, not another application's");
    END_SET("S-PLAT-303 activate-window request on the application's windows")

    START_SET("S-PLAT-303 windows of processes the application started")
    list[0] = stranger;
    list[1] = child;
    PublishList(list, 2);
    PASS([server activateApplicationWithPid:600 startedProcesses:started], "a window is activated");
    message = NextMessage();
    PASS(message.message_type == A("_NET_ACTIVE_WINDOW") && message.window == child,
         "the window of a started process takes over when the application has none");
    END_SET("S-PLAT-303 windows of processes the application started")

    START_SET("S-PLAT-303 raise by process id")
    list[0] = stranger;
    PublishList(list, 1);
    PASS([server activateApplicationWithPid:600 startedProcesses:started], "the pid is raised");
    message = NextMessage();
    PASS(message.message_type == A("_TEST_ACTIVATE_APPLICATION") && message.data.l[0] == 600,
         "with the vendor message, when no window belongs to it");
    END_SET("S-PLAT-303 raise by process id")

    [server close];
    [server release];
    XCloseDisplay(wm);
    StopPrivateServer();
  }
  return 0;
}
