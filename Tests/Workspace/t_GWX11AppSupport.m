/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWX11AppSupport.m - a window whose _NET_WM_NAME is not valid UTF-8 must
 * not crash the app monitor's window scan.
 * -[GWX11WindowManager getWindowName:window:] used to XFree the property
 * buffer, find that -stringWithUTF8String: rejected the bytes, and then fall
 * through to an unconditional XFree of the same already-freed pointer - a
 * double free that a modern glibc's tcache guard aborts the process for.
 * The window actions are checked by the client messages they send.
 * Needs a private Xvfb: no window manager or the live desktop is touched. */

#import <Foundation/Foundation.h>
#import "Testing.h"
/* X11AppSupport.m message-sends GWProcessOwnership from windowsOfApplication:,
 * which the Objective-C runtime resolves through a class reference that must
 * still link even though this test never calls that method; the same holds
 * for GWWindowOwnership, linked through GNUmakefile.preamble. */
#include "../../Workspace/GWProcessOwnership.m"
#include "../../Workspace/X11AppSupport.m"

#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <unistd.h>
#include <signal.h>
#include <stdlib.h>

/* :95-:99 are reserved for the isolated uitest slots; the range well below
 * that keeps this test from ever colliding with one. A display whose server
 * answers belongs to someone else and is skipped; a leftover socket or lock
 * of a dead server is no obstacle, Xvfb cleans those up itself. */
static const int firstDisplay = 70;
static const int lastDisplay = 89;
static NSString *displayName = nil;

static Display *waitForXvfb(void)
{
  int tries;

  for (tries = 0; tries < 50; tries++)
    {
      Display *dpy = XOpenDisplay([displayName UTF8String]);
      if (dpy != NULL)
        {
          return dpy;
        }
      usleep(100000); /* 100ms */
    }
  return NULL;
}

/* Starts a private Xvfb on the first display of the range nobody serves;
 * returns the connection and leaves the task in *task, or NULL. */
static NSString *xvfbPath(void)
{
  NSString *dir;
  NSEnumerator *e = [[[[[NSProcessInfo processInfo] environment]
    objectForKey: @"PATH"] componentsSeparatedByString: @":"] objectEnumerator];

  while ((dir = [e nextObject]) != nil)
    {
      NSString *p = [dir stringByAppendingPathComponent: @"Xvfb"];
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: p])
        {
          return p;
        }
    }
  [NSException raise: NSInternalInconsistencyException
              format: @"Xvfb is not in PATH; the test needs it"];
  return nil;
}

static Display *startPrivateXvfb(NSTask **task)
{
  int n;

  for (n = firstDisplay; n <= lastDisplay; n++)
    {
      Display *dpy;

      displayName = [NSString stringWithFormat: @":%d", n];
      dpy = XOpenDisplay([displayName UTF8String]);
      if (dpy != NULL)
        {
          XCloseDisplay(dpy);
          continue;
        }
      *task = [NSTask new];
      /* Xvfb lives in /usr/bin on Linux and /usr/local/bin on the BSDs. */
      [*task setLaunchPath: xvfbPath()];
      [*task setArguments: [NSArray arrayWithObjects:
          displayName, @"-screen", @"0", @"320x240x24", nil]];
      [*task launch];
      dpy = waitForXvfb();
      if (dpy != NULL)
        {
          return dpy;
        }
      [*task terminate];
      [*task waitUntilExit];
      [*task release];
      *task = nil;
    }
  return NULL;
}

/* The next client message of the given type, or one with no type when
   none arrives within a second. */
static XClientMessageEvent nextClientMessage(Display *dpy, Atom type)
{
  XClientMessageEvent none;
  int tries;

  memset(&none, 0, sizeof(none));
  for (tries = 0; tries < 100; tries++)
    {
      while (XPending(dpy) > 0)
        {
          XEvent event;

          XNextEvent(dpy, &event);
          if (event.type == ClientMessage && event.xclient.message_type == type)
            {
              return event.xclient;
            }
        }
      usleep(10000);
    }
  return none;
}

/* Full screen is the window manager's (EWMH _NET_WM_STATE): asked for with
   a client message to the root, read back from the window's state list. */
static void testFullScreen(Display *dpy, GWX11WindowManager *wm, Window win)
{
  Atom netState = XInternAtom(dpy, "_NET_WM_STATE", False);
  Atom fullScreen = XInternAtom(dpy, "_NET_WM_STATE_FULLSCREEN", False);
  Atom above = XInternAtom(dpy, "_NET_WM_STATE_ABOVE", False);
  Atom states[2] = { above, fullScreen };
  XClientMessageEvent msg;

  PASS([wm isWindowFullScreen: win] == NO, "a window with no state is not full screen");
  XChangeProperty(dpy, win, netState, XA_ATOM, 32, PropModeReplace, (unsigned char *)states, 1);
  XSync(dpy, False);
  PASS([wm isWindowFullScreen: win] == NO, "another state alone is not full screen");
  XChangeProperty(dpy, win, netState, XA_ATOM, 32, PropModeReplace, (unsigned char *)states, 2);
  XSync(dpy, False);
  PASS([wm isWindowFullScreen: win], "a window whose state lists full screen is full screen");

  PASS([wm setWindow: win fullScreen: YES], "entering full screen is sent");
  msg = nextClientMessage(dpy, netState);
  PASS(msg.window == win && msg.data.l[0] == 1 && (Atom)msg.data.l[1] == fullScreen
         && msg.data.l[3] == 1,
       "the window manager is asked to add full screen, for an application");

  PASS([wm setWindow: win fullScreen: NO], "leaving full screen is sent");
  msg = nextClientMessage(dpy, netState);
  PASS(msg.window == win && msg.data.l[0] == 0 && (Atom)msg.data.l[1] == fullScreen,
       "the window manager is asked to remove full screen");

  PASS([wm setWindow: 0 fullScreen: YES] == NO, "no window, nothing to ask for");
}

static void testWindowActions(Display *dpy, GWX11WindowManager *wm)
{
  Window root = DefaultRootWindow(dpy);
  Window closable = XCreateSimpleWindow(dpy, root, 0, 0, 10, 10, 0, 0, 0);
  Window plain = XCreateSimpleWindow(dpy, root, 0, 0, 10, 10, 0, 0, 0);
  Atom protocols = XInternAtom(dpy, "WM_PROTOCOLS", False);
  Atom deleteWindow = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
  Atom netClose = XInternAtom(dpy, "_NET_CLOSE_WINDOW", False);
  Atom netActive = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
  Atom activateApp = XInternAtom(dpy, "_ACTIVATE_APPLICATION", False);
  Atom closeAnimation = XInternAtom(dpy, "_WINDOW_CLOSE_ANIMATION", False);
  XClientMessageEvent msg;

  /* Messages for the window manager go to the root, where this
     connection listens in its place. */
  XSelectInput(dpy, root, SubstructureNotifyMask);
  XSetWMProtocols(dpy, closable, &deleteWindow, 1);
  XMapWindow(dpy, plain);
  XSync(dpy, False);

  PASS([wm closeWindow: closable], "closing a window that takes WM_DELETE_WINDOW is sent");
  msg = nextClientMessage(dpy, protocols);
  PASS(msg.window == closable && (Atom)msg.data.l[0] == deleteWindow,
       "the window itself is asked to delete itself");

  PASS([wm closeWindow: plain], "closing any other window is sent");
  msg = nextClientMessage(dpy, netClose);
  PASS(msg.window == plain && msg.data.l[1] == 1,
       "the window manager is asked to close it, for an application");

  PASS([wm activateWindow: plain], "activating a window is sent");
  msg = nextClientMessage(dpy, netActive);
  PASS(msg.window == plain && msg.data.l[0] == 1,
       "the window manager is asked to activate it, for an application");

  PASS([wm makeApplicationFrontmostWithPID: 4321], "making an application frontmost is sent");
  msg = nextClientMessage(dpy, activateApp);
  PASS(msg.window == root && msg.data.l[0] == 4321,
       "the window manager is told which process to bring to the front");

  PASS([wm animateWindowClose: plain targetRect: NSZeroRect], "a close animation is sent");
  msg = nextClientMessage(dpy, closeAnimation);
  PASS(msg.window == plain && msg.data.l[0] == 2,
       "without a target the window manager is asked to fade the window");

  testFullScreen(dpy, wm, plain);

  XDestroyWindow(dpy, closable);
  XDestroyWindow(dpy, plain);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSTask *xvfb;
  Display *dpy;
  Window win;
  Atom net_wm_name, utf8_string;
  /* 0xFF and 0xFE are never valid UTF-8 lead bytes, so this cannot decode -
   * exactly the property content that used to trigger the double free. */
  unsigned char badName[] = { 0xFF, 0xFE, 'X' };
  GWX11WindowManager *wm;
  NSString *name;

  xvfb = nil;
  dpy = startPrivateXvfb(&xvfb);
  if (dpy == NULL)
    {
      NSLog(@"no private Xvfb could be started on :%d-:%d", firstDisplay, lastDisplay);
      [arp release];
      return 1;
    }

  win = XCreateSimpleWindow(dpy, DefaultRootWindow(dpy), 0, 0, 10, 10, 0, 0, 0);
  net_wm_name = XInternAtom(dpy, "_NET_WM_NAME", False);
  utf8_string = XInternAtom(dpy, "UTF8_STRING", False);
  XChangeProperty(dpy, win, net_wm_name, utf8_string, 8, PropModeReplace,
                  badName, sizeof(badName));
  XSync(dpy, False);

  wm = [GWX11WindowManager sharedManager];
  /* If getWindowName:window: still double frees, the process aborts right
   * here and no PASS below ever runs - that is the RED signal. */
  name = [wm getWindowName: dpy window: win];
  PASS(name == nil,
       "a non-UTF8 _NET_WM_NAME yields no name instead of crashing");

  /* The manager opens its own connection, to the display in DISPLAY. */
  setenv("DISPLAY", [displayName UTF8String], 1);
  testWindowActions(dpy, wm);

  XDestroyWindow(dpy, win);
  XCloseDisplay(dpy);
  [xvfb terminate];
  [xvfb waitUntilExit];

  [arp release];
  return 0;
}
