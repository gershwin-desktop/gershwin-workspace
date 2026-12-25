/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A window the window manager gives the keyboard becomes key (S-SHELL-340,
 * S-PLAT-314).  The test plays the window manager on a private X server:
 * it sets the focus on a window and names it active, without the focus
 * request the toolkit would act on, as a window manager does when it
 * focuses a window's frame or when the toolkit dropped the request. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWKeyFocus.h"
#import "Testing.h"
#import <GWPlatform/GWWindowServer.h>
#include <X11/Xatom.h>

static Display *wm;

static void RunFor(NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while ([limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

static BOOL WaitKey(NSWindow *window)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3.0];
  while (![window isKeyWindow] && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return [window isKeyWindow];
}

static Window XWindowOf(NSWindow *window)
{
  return (Window)[[GWWindowServer sharedServer] windowIDForWindow:window];
}

/* What the window manager does: the focus first, then the property. */
static void Focus(Window focus, Window active)
{
  long value = (long)active;
  XSetInputFocus(wm, focus, RevertToParent, CurrentTime);
  XChangeProperty(wm, DefaultRootWindow(wm), XInternAtom(wm, "_NET_ACTIVE_WINDOW", False),
                  XA_WINDOW, 32, PropModeReplace, (unsigned char *)&value, 1);
  XSync(wm, False);
}

static NSWindow *Shown(NSRect frame, Class class)
{
  NSWindow *window = [[class alloc] initWithContentRect:frame
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  [window setReleasedWhenClosed:NO];
  [window orderFront:nil];
  return window;
}

/* A window that is never key, as the Dock's. */
@interface NeverKeyWindow : NSWindow
@end

@implementation NeverKeyWindow
- (BOOL)canBecomeKeyWindow
{
  return NO;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-SHELL-340 the window the window manager focuses becomes key")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The application keeps its key window only once it has launched. */
  [NSApp finishLaunching];
  wm = XOpenDisplay(NULL);
  GWKeyFocus *focus = [GWKeyFocus startShared];
  PASS(focus != nil, "the active window is watched on a connection of its own");

  NSWindow *first = Shown(NSMakeRect(20, 20, 200, 150), [NSWindow class]);
  NSWindow *second = Shown(NSMakeRect(300, 20, 200, 150), [NSWindow class]);
  NSWindow *never = Shown(NSMakeRect(20, 300, 200, 150), [NeverKeyWindow class]);
  [NSApp activateIgnoringOtherApps:YES];
  [first makeKeyWindow];
  RunFor(0.5);
  PASS([first isKeyWindow], "the first window is key");

  Focus(XWindowOf(second), XWindowOf(second));
  PASS(WaitKey(second), "a window the window manager focuses and names active becomes key");
  PASS([second isMainWindow], "and main");

  /* The window manager focused the frame around the window (an activation
   * addressed to the frame): a window between the root and the client
   * stands in for it. */
  {
    Window frame = XCreateSimpleWindow(wm, DefaultRootWindow(wm), 0, 0, 400, 300, 0, 0, 0);
    XMapWindow(wm, frame);
    XSync(wm, False);
    [first makeKeyWindow];
    RunFor(0.3);
    XReparentWindow(wm, XWindowOf(second), frame, 0, 0);
    XSync(wm, False);
    RunFor(0.3);
    Focus(frame, XWindowOf(second));
    PASS(WaitKey(second), "so does a window whose frame the window manager focuses");
    XReparentWindow(wm, XWindowOf(second), DefaultRootWindow(wm), 300, 20);
    XDestroyWindow(wm, frame);
    XSync(wm, False);
  }

  /* Named active without the keyboard, it is left alone: the window
   * manager has not focused it. */
  [first makeKeyWindow];
  RunFor(0.3);
  Focus(XWindowOf(first), XWindowOf(second));
  RunFor(0.5);
  PASS([first isKeyWindow] && ![second isKeyWindow],
       "a window named active that does not hold the keyboard does not become key (%d %d)",
       [first isKeyWindow], [second isKeyWindow]);

  Focus(XWindowOf(never), XWindowOf(never));
  RunFor(0.5);
  PASS(![never isKeyWindow] && [first isKeyWindow], "a window that is never key stays so");

  XCloseDisplay(wm);
  END_SET("S-SHELL-340 the window the window manager focuses becomes key")

  [pool release];
  return 0;
}
