/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The window server against a private Xvfb.  The test plays the window
 * manager on a connection of its own: it publishes root properties and
 * reads the client messages the framework sends (EWMH 1.5). */

#import "GWMonitors.h"
#import "GWWindowServer.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/extensions/shape.h>

static Display *wm;

static Atom A(const char *name)
{
  return XInternAtom(wm, name, False);
}

static Window MakeWindow(int x, int y, int width, int height)
{
  Window window = XCreateSimpleWindow(wm, DefaultRootWindow(wm), x, y, width, height, 0, 0, 0);
  XSync(wm, False);
  return window;
}

static void SetCardinals(Window window, const char *property, const char *type, const long *values,
                         int count)
{
  XChangeProperty(wm, window, A(property), A(type), 32, PropModeReplace,
                  (const unsigned char *)values, count);
  XSync(wm, False);
}

/* The next client message the window manager side receives, waiting up to
 * a second; type 0 when none came. */
static XClientMessageEvent NextMessage(void)
{
  XEvent event;
  int tries;

  memset(&event, 0, sizeof(event));
  for (tries = 0; tries < 100; tries++) {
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

static void DrainMessages(void)
{
  XEvent event;

  XSync(wm, False);
  while (XPending(wm) > 0) {
    XNextEvent(wm, &event);
  }
}

static NSArray *Longs(GWWindowServer *server, const char *property, Window window)
{
  return [server longsOfProperty:[NSString stringWithUTF8String:property] window:window];
}

int main(void)
{
  @autoreleasepool {
    NSString *display = StartPrivateServer();
    GWWindowServer *server, *absent;
    Window root, window, other, utility, framed;
    XClientMessageEvent message;
    GWFrameExtents extents;
    NSRect rect;
    NSArray *values;

    if (display == nil) {
      PASS(NO, "a private X server starts");
      return 0;
    }
    wm = XOpenDisplay([display UTF8String]);
    root = DefaultRootWindow(wm);
    /* Only one client may redirect the root: we are the window manager. */
    XSelectInput(wm, root, SubstructureRedirectMask | SubstructureNotifyMask);
    server = [[GWWindowServer alloc] initWithDisplayName:display];

    START_SET("connection and screen (S-PLAT-002, S-PLAT-202, S-PLAT-201)")
    PASS([server connected], "a connection of its own opens");
    PASS(NSEqualSizes([server rootSize], NSMakeSize(1024, 768)),
         "the root size is asked of the server");
    @autoreleasepool {
      /* Its own pool: the monitors hold the server, which must go before
       * the X server does. */
      GWMonitors *monitors = [[[GWMonitors alloc] initWithWindowServer:server] autorelease];
      PASS(NSEqualRects([monitors primaryRootFrame], NSMakeRect(0, 0, 1024, 768)),
           "the only monitor (or the whole screen) is primary (%s of %s)",
           [NSStringFromRect([monitors primaryRootFrame]) UTF8String],
           [[[server monitorRectsWithPrimaryIndex:NULL] description] UTF8String]);
      /* The toolkit's window and screen frames are device pixels whatever
       * the scale factor (S-PLAT-206): the desktop was a third too small at
       * 1.5 when they were taken for points. */
      PASS(NSEqualRects([monitors desktopScreenFrame], NSMakeRect(0, 0, 1024, 768)),
           "the desktop covers the root in the toolkit's screen coordinates");
      PASS(NSEqualRects([monitors rootRectForScreenRect:NSMakeRect(0, 0, 10, 10)],
                        NSMakeRect(0, 758, 10, 10)),
           "screen coordinates are root pixels from the bottom");
      PASS(NSEqualRects([monitors primaryScreenFrame], NSMakeRect(0, 0, 1024, 768)),
           "the primary monitor is in device pixels too");
    }
    END_SET("connection and screen (S-PLAT-002, S-PLAT-202, S-PLAT-201)")

    START_SET("client messages (S-PLAT-004, S-PLAT-301, S-PLAT-304, S-PLAT-305)")
    window = MakeWindow(10, 10, 100, 100);
    DrainMessages();
    PASS([server activateWindow:window], "activation is requested");
    message = NextMessage();
    PASS(message.message_type == A("_NET_ACTIVE_WINDOW") && message.window == window &&
             message.format == 32 && message.data.l[0] == 1,
         "_NET_ACTIVE_WINDOW reaches the root with source indication application");

    PASS([server setFullScreen:YES forWindow:window], "full screen is requested");
    message = NextMessage();
    PASS(message.message_type == A("_NET_WM_STATE") && message.data.l[0] == 1 &&
             (Atom)message.data.l[1] == A("_NET_WM_STATE_FULLSCREEN") && message.data.l[3] == 1,
         "full screen adds _NET_WM_STATE_FULLSCREEN with a client message");
    [server setFullScreen:NO forWindow:window];
    message = NextMessage();
    PASS(message.data.l[0] == 0, "leaving full screen removes the state");
    PASS(![server isFullScreen:window], "a window without the state is not full screen");
    {
      long state = (long)A("_NET_WM_STATE_FULLSCREEN");
      SetCardinals(window, "_NET_WM_STATE", "ATOM", &state, 1);
    }
    PASS([server isFullScreen:window], "full screen is read from the state list");

    PASS([server closeWindow:window], "a window without WM_DELETE_WINDOW is closed");
    message = NextMessage();
    PASS(message.message_type == A("_NET_CLOSE_WINDOW") && message.window == window,
         "through the window manager's close request");
    {
      Atom protocol = A("WM_DELETE_WINDOW");
      XSetWMProtocols(wm, window, &protocol, 1);
      XSync(wm, False);
    }
    [server closeWindow:window];
    message = NextMessage();
    PASS(message.message_type == A("WM_PROTOCOLS") &&
             (Atom)message.data.l[0] == A("WM_DELETE_WINDOW") && message.window == window,
         "a window that takes WM_DELETE_WINDOW gets it");

    PASS(![server activateApplicationWithPid:42], "no activation message without its name");
    [server setApplicationActivationMessage:@"_TEST_ACTIVATE_APPLICATION"];
    PASS([server activateApplicationWithPid:42], "the application is activated by pid");
    message = NextMessage();
    PASS(message.message_type == A("_TEST_ACTIVATE_APPLICATION") && message.data.l[0] == 42,
         "with the vendor message the window manager names (S-PLAT-302)");
    END_SET("client messages (S-PLAT-004, S-PLAT-301, S-PLAT-304, S-PLAT-305)")

    START_SET("window types, struts and shape (S-PLAT-101 to S-PLAT-103)")
    PASS([server setType:GWWindowTypeDesktop forWindow:window], "the desktop type is set");
    values = Longs(server, "_NET_WM_WINDOW_TYPE", window);
    PASS([values count] == 1 &&
             (Atom)[[values objectAtIndex:0] longValue] == A("_NET_WM_WINDOW_TYPE_DESKTOP"),
         "of type DESKTOP");
    values = Longs(server, "_NET_WM_STATE", window);
    PASS([values count] == 2 &&
             (Atom)[[values objectAtIndex:0] longValue] == A("_NET_WM_STATE_BELOW") &&
             (Atom)[[values objectAtIndex:1] longValue] == A("_NET_WM_STATE_STICKY"),
         "below and sticky");
    values = Longs(server, "_NET_WM_DESKTOP", window);
    PASS([values count] == 1 && ([[values objectAtIndex:0] longValue] & 0xFFFFFFFF) == 0xFFFFFFFF,
         "on all workspaces");
    [server setType:GWWindowTypeDock forWindow:window];
    values = Longs(server, "_NET_WM_STATE", window);
    PASS([values count] == 3 && ![values containsObject:@((long)A("_NET_WM_STATE_ABOVE"))] &&
             [values containsObject:@((long)A("_NET_WM_STATE_SKIP_TASKBAR"))],
         "the Dock skips the taskbar and pager, sticky, not above");
    PASS([server setPid:1234 forWindow:window] &&
             [[Longs(server, "_NET_WM_PID", window) objectAtIndex:0] intValue] == 1234,
         "windows carry the process id (S-PLAT-105)");

    PASS([server reserveRect:NSMakeRect(100, 700, 800.5, 68)
                      atEdge:GWScreenEdgeBottom
                   forWindow:window],
         "the Dock reserves its edge");
    values = Longs(server, "_NET_WM_STRUT_PARTIAL", window);
    PASS([values count] == 12 && [[values objectAtIndex:3] longValue] == 68 &&
             [[values objectAtIndex:10] longValue] == 100 &&
             [[values objectAtIndex:11] longValue] == 900,
         "the partial strut covers only the bar, rounded outwards");
    values = Longs(server, "_NET_WM_STRUT", window);
    PASS([values count] == 4 && [[values objectAtIndex:3] longValue] == 68,
         "and the older strut too");

    PASS([server setInputRect:NSMakeRect(0.5, 10, 50, 20) forWindow:window], "input shape set");
    {
      int count = 0, ordering;
      XRectangle *rects = XShapeGetRectangles(wm, window, ShapeInput, &count, &ordering);
      PASS(count == 1 && rects[0].x == 0 && rects[0].y == 10 && rects[0].width == 51 &&
               rects[0].height == 20,
           "the input shape is the bar's rectangle rounded outwards");
      if (rects != NULL) {
        XFree(rects);
      }
    }
    END_SET("window types, struts and shape (S-PLAT-101 to S-PLAT-103)")

    START_SET("work area and frames (S-PLAT-203 to S-PLAT-205)")
    PASS(![server getWorkArea:&rect], "no published work area answers none");
    {
      long area[8] = { 0, 0, 1, 1, 0, 22, 1024, 700 };
      long desktop = 1;
      SetCardinals(root, "_NET_WORKAREA", "CARDINAL", area, 8);
      SetCardinals(root, "_NET_CURRENT_DESKTOP", "CARDINAL", &desktop, 1);
    }
    PASS([server getWorkArea:&rect] && NSEqualRects(rect, NSMakeRect(0, 22, 1024, 700)),
         "the work area of the current desktop is read");

    framed = MakeWindow(50, 60, 300, 200);
    {
      long zeros[4] = { 0, 0, 0, 0 };
      SetCardinals(framed, "_NET_FRAME_EXTENTS", "CARDINAL", zeros, 4);
    }
    PASS(![server getFrameExtents:&extents ofWindow:framed attempts:2],
         "a zero top is not framed yet, and nothing was framed before");
    {
      long live[4] = { 1, 2, 22, 3 };
      SetCardinals(framed, "_NET_FRAME_EXTENTS", "CARDINAL", live, 4);
    }
    PASS([server getFrameExtents:&extents ofWindow:framed attempts:1] && extents.top == 22 &&
             extents.right == 2,
         "live extents are read");
    other = MakeWindow(0, 0, 10, 10);
    PASS([server getFrameExtents:&extents ofWindow:other attempts:2] && extents.top == 22,
         "a slow window manager gets the last framed window's extents");

    PASS(![server getContentRect:&rect ofWindow:framed], "an unmapped window has no geometry");
    XMapWindow(wm, framed);
    XSync(wm, False);
    PASS([server getContentRect:&rect ofWindow:framed] &&
             NSEqualRects(rect, NSMakeRect(50, 60, 300, 200)),
         "a mapped, framed window's content rectangle comes from the X geometry");
    END_SET("work area and frames (S-PLAT-203 to S-PLAT-205)")

    START_SET("animations and paths (S-PLAT-306 to S-PLAT-310)")
    DrainMessages();
    PASS(![server supportsWindowAnimations], "no animations without the supported atoms");
    PASS(![server requestCloseAnimationOfWindow:window to:NSMakeRect(1, 2, 3, 4)],
         "and nothing is sent then");
    PASS(NextMessage().message_type == 0, "no close animation message went out");
    {
      long supported[2] = { (long)A("_WINDOW_BIRTH_ANIMATION"),
                            (long)A("_WINDOW_CLOSE_ANIMATION") };
      SetCardinals(root, "_NET_SUPPORTED", "ATOM", supported, 2);
    }
    PASS([server supportsWindowAnimations], "both atoms in _NET_SUPPORTED turn them on");
    PASS([server requestBirthAnimationFrom:NSMakeRect(10, 10, 40, 0)
                                        to:NSMakeRect(100, 100, 300, 200)
                                      type:1
                                 forWindow:window],
         "a birth animation is requested");
    {
      Atom type;
      int format;
      unsigned long count, after;
      unsigned char *data = NULL;
      XGetWindowProperty(wm, window, A("_WINDOW_BIRTH_ANIMATION"), 0, 64, False, AnyPropertyType,
                         &type, &format, &count, &after, &data);
      PASS(format == 32 && count == 9 && ((long *)data)[3] == 16 && ((long *)data)[1] == 2 &&
               ((long *)data)[6] == 300 && ((long *)data)[8] == 1,
           "nine 32-bit values on the server; a flat source grows to 16 pixels");
      if (data != NULL) {
        XFree(data);
      }
    }
    PASS([server requestCloseAnimationOfWindow:window to:NSMakeRect(5, 6, 7, 8)],
         "a close animation is requested");
    message = NextMessage();
    PASS(message.message_type == A("_WINDOW_CLOSE_ANIMATION") && message.window == window &&
             message.data.l[0] == 0 && message.data.l[1] == 5 && message.data.l[2] == 6 &&
             message.data.l[3] == 7 && message.data.l[4] == 8,
         "about the window, with the type (shrink) and the target rectangle");
    PASS([server requestCloseAnimationOfWindow:window to:NSZeroRect], "a fade is requested");
    message = NextMessage();
    PASS(message.message_type == A("_WINDOW_CLOSE_ANIMATION") && message.data.l[0] == 2 &&
             message.data.l[3] == 0 && message.data.l[4] == 0,
         "an empty target is the plain fade, type 2");

    PASS([server setIconGeometry:NSMakeRect(1, 2, 48, 48) forWindow:window] &&
             [[Longs(server, "_NET_WM_ICON_GEOMETRY", window) objectAtIndex:2] intValue] == 48,
         "the icon geometry is published");

    PASS(![server setSpatialPath:@"/home" forWindow:window], "no path without a property name");
    [server setSpatialPathProperty:@"_TEST_SPATIAL_PATH"];
    [server setNavigationRequestProperty:@"_TEST_NAVIGATE"];
    PASS([server setSpatialPath:@"/home/ü" forWindow:window] &&
             [[server stringOfProperty:@"_TEST_SPATIAL_PATH" window:window] isEqual:@"/home/ü"],
         "the folder path is published in UTF-8");
    XChangeProperty(wm, window, A("_TEST_NAVIGATE"), A("UTF8_STRING"), 8, PropModeReplace,
                    (const unsigned char *)"/tmp", 4);
    XSync(wm, False);
    PASS([[server takeNavigationRequestOfWindow:window] isEqual:@"/tmp"] &&
             [server takeNavigationRequestOfWindow:window] == nil,
         "a navigation request is read once");
    END_SET("animations and paths (S-PLAT-306 to S-PLAT-310)")

    START_SET("events (S-PLAT-005)")
    {
      __block NSString *seen = nil;
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
      [server watchPropertiesOfWindow:window
                              handler:^(GWWindowID changed, NSString *property) {
                                if (changed == window) {
                                  [seen release];
                                  seen = [property copy];
                                }
                              }];
      XChangeProperty(wm, window, A("_TEST_CHANGE"), XA_STRING, 8, PropModeReplace,
                      (const unsigned char *)"x", 1);
      XSync(wm, False);
      while (seen == nil && [limit timeIntervalSinceNow] > 0) {
        /* Posting a notification may autorelease its observer: a pool of
         * its own, so the server still goes before the X server does. */
        @autoreleasepool {
          [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                   beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
      }
      PASS([seen isEqual:@"_TEST_CHANGE"], "a property change wakes the run loop on the socket");
      [seen release];
    }
    END_SET("events (S-PLAT-005)")

    START_SET("client list (S-PLAT-501)")
    utility = MakeWindow(0, 0, 10, 10);
    {
      XClassHint hint = { (char *)"textedit", (char *)"TextEdit" };
      long pid = 4242;
      long skip = (long)A("_NET_WM_STATE_SKIP_TASKBAR");
      long utilityType = (long)A("_NET_WM_WINDOW_TYPE_UTILITY");
      long list[3];

      XSetClassHint(wm, framed, &hint);
      XStoreName(wm, framed, "Notes");
      SetCardinals(framed, "_NET_WM_PID", "CARDINAL", &pid, 1);
      SetCardinals(other, "_NET_WM_STATE", "ATOM", &skip, 1);
      SetCardinals(utility, "_NET_WM_WINDOW_TYPE", "ATOM", &utilityType, 1);
      XMapWindow(wm, other);
      XMapWindow(wm, utility);
      list[0] = (long)framed;
      list[1] = (long)other;
      list[2] = (long)utility;
      SetCardinals(root, "_NET_CLIENT_LIST", "WINDOW", list, 3);
    }
    values = [server clientWindowsForTaskbar:YES];
    PASS([values count] == 1, "windows that skip the taskbar or are helpers are left out");
    {
      GWClientWindow *client = [values lastObject];
      PASS([client windowID] == framed && [client pid] == 4242 &&
               [[client windowClass] isEqual:@"TextEdit"] &&
               [[client windowInstance] isEqual:@"textedit"] && [[client title] isEqual:@"Notes"] &&
               ![client hidden],
           "a reading gives id, class, instance, process and title");
    }
    PASS([[server clientWindowsForTaskbar:NO] count] == 3,
         "the unfiltered list holds every mapped window");
    XUnmapWindow(wm, utility);
    XSync(wm, False);
    PASS([[server clientWindowsForTaskbar:NO] count] == 2, "unmapped windows are not on screen");
    {
      /* Minimized windows stay in the list, marked hidden, so the Dock
       * can still tell that the application has a window. */
      long hiddenState = (long)A("_NET_WM_STATE_HIDDEN");

      SetCardinals(framed, "_NET_WM_STATE", "ATOM", &hiddenState, 1);
      XSync(wm, False);
      values = [server clientWindowsForTaskbar:YES];
      PASS([values count] == 1 && [[values lastObject] hidden] &&
               ![[values lastObject] skipsTaskbar],
           "a minimized window is hidden but does not skip the taskbar");
    }
    END_SET("client list (S-PLAT-501)")

    START_SET("pointer (S-PLAT-401, S-PLAT-402)")
    {
      NSPoint location;
      XWarpPointer(wm, None, root, 0, 0, 0, 0, 100, 100);
      XSync(wm, False);
      PASS([server getPointerLocation:&location] && NSEqualPoints(location, NSMakePoint(100, 100)),
           "the pointer is read from the server");
      PASS([server pointerIsOverForeignWindowOfPid:getpid() skipping:nil],
           "a window of another process under the pointer is foreign");
      PASS(![server pointerIsOverForeignWindowOfPid:4242 skipping:nil],
           "the process's own window is not");
      PASS(![server pointerIsOverForeignWindowOfPid:getpid() skipping:@[ @(framed) ]],
           "a skipped transparent window passes to what is below (nothing known: NO)");
      XWarpPointer(wm, None, root, 0, 0, 0, 0, 5, 5);
      XSync(wm, False);
      PASS(![server pointerIsOverForeignWindowOfPid:getpid() skipping:nil],
           "a window of unknown owner is not foreign");
    }
    END_SET("pointer (S-PLAT-401, S-PLAT-402)")

    START_SET("errors and compositing (S-PLAT-003, S-PLAT-006)")
    XDestroyWindow(wm, utility);
    XSync(wm, False);
    PASS(Longs(server, "_NET_WM_PID", utility) == nil, "a vanished window answers none");
    PASS([server setPid:1 forWindow:utility], "writing to a vanished window does not abort");
    [server synchronize];
    PASS([server connected], "the connection survives the bad-window error");
    PASS(![server hasCompositingManager], "no compositing manager without the selection owner");
    XSetSelectionOwner(wm, A("_NET_WM_CM_S0"), other, CurrentTime);
    XSync(wm, False);
    PASS([server hasCompositingManager], "the screen's selection owner is a compositing manager");
    END_SET("errors and compositing (S-PLAT-003, S-PLAT-006)")

    START_SET("without a display (S-PLAT-801, S-PLAT-802)")
    absent = [[[GWWindowServer alloc] initWithDisplayName:@":1999"] autorelease];
    PASS(![absent connected], "no display: not connected");
    PASS(![absent activateWindow:1] && ![absent setFullScreen:YES forWindow:1] &&
             ![absent isFullScreen:1] && ![absent getWorkArea:&rect] &&
             ![absent supportsWindowAnimations] &&
             [[absent clientWindowsForTaskbar:YES] count] == 0 &&
             ![absent pointerIsOverForeignWindowOfPid:1 skipping:nil] &&
             ![absent keyGrabsAvailable] &&
             ![absent grabKey:@"space" modifiers:GWKeyModifierCommand] &&
             NSEqualSizes([absent rootSize], NSZeroSize) &&
             [[absent monitorRectsWithPrimaryIndex:NULL] count] == 0,
         "every call answers none, NO or empty without raising");
    END_SET("without a display (S-PLAT-801, S-PLAT-802)")

    /* Closed before the server goes, or Xlib's sync on close finds it gone. */
    [server close];
    [server release];
    XCloseDisplay(wm);
    StopPrivateServer();
  }
  return 0;
}
