/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-312: the Trash flight overlay is shaped to the icon rectangles,
 * again on every frame, and never takes the pointer.  Run against a
 * private X server; the test reads the shapes back as the compositor
 * would. */

#import "GWWindowServer.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <X11/Xlib.h>
#include <X11/extensions/shape.h>

/* The rectangles of one kind of shape of window, as one string per
 * rectangle "x,y,w,h"; nil when the window has no such shape. */
static NSArray *ShapeOf(Display *display, Window window, int kind)
{
  int count = 0, ordering;
  XRectangle *rects = XShapeGetRectangles(display, window, kind, &count, &ordering);
  NSMutableArray *found = [NSMutableArray array];

  for (int i = 0; i < count; i++) {
    [found addObject:[NSString stringWithFormat:@"%d,%d,%u,%u", rects[i].x, rects[i].y,
                                                (unsigned)rects[i].width,
                                                (unsigned)rects[i].height]];
  }
  if (rects != NULL) {
    XFree(rects);
  }
  return found;
}

int main(void)
{
  @autoreleasepool {
    NSString *display = StartPrivateServer();
    Display *observer;
    Window window;
    GWWindowServer *server;

    if (display == nil) {
      PASS(NO, "a private X server starts");
      return 0;
    }
    observer = XOpenDisplay([display UTF8String]);
    window = XCreateSimpleWindow(observer, DefaultRootWindow(observer), 0, 0, 400, 300, 0, 0, 0);
    XSync(observer, False);
    server = [[GWWindowServer alloc] initWithDisplayName:display];

    START_SET("S-PLAT-312 the flight window is shaped to the icons")
    {
      NSArray *icons = @[ [NSValue valueWithRect:NSMakeRect(10, 20, 48, 48)],
                          [NSValue valueWithRect:NSMakeRect(100.5, 80, 32, 32)] ];
      BOOL applied = [server setShapeRects:icons forWindow:window];
      PASS(applied, "the shape is applied");
    }
    XSync(observer, False);
    {
      NSArray *bounding = ShapeOf(observer, window, ShapeBounding);
      NSArray *expected = @[ @"10,20,48,48", @"100,80,33,32" ];
      PASS_EQUAL(bounding, expected, "the visible region is the icon rectangles, rounded outwards");
    }
    PASS([ShapeOf(observer, window, ShapeInput) count] == 0,
         "the input region is empty: clicks go to the windows below");

    [server setShapeRects:@[ [NSValue valueWithRect:NSMakeRect(12, 22, 40, 40)] ]
                forWindow:window];
    XSync(observer, False);
    {
      NSArray *shrunk = @[ @"12,22,40,40" ];
      PASS_EQUAL(ShapeOf(observer, window, ShapeBounding), shrunk,
                 "the icons shrink in flight: the shape follows on each frame");
    }
    PASS([ShapeOf(observer, window, ShapeInput) count] == 0, "and still takes no input");
    END_SET("S-PLAT-312 the flight window is shaped to the icons")

    START_SET("S-PLAT-312 the flight window is left alone by the window manager")
    {
      XWindowAttributes attributes;

      PASS([server setType:GWWindowTypeOverlay forWindow:window], "the overlay type is set");
      XSync(observer, False);
      XGetWindowAttributes(observer, window, &attributes);
      /* Override redirect: the window manager neither frames nor casts a
       * shadow around a window it does not manage, which would outline
       * the whole flight path. */
      PASS(attributes.override_redirect, "the window is not managed (override redirect)");
    }
    END_SET("S-PLAT-312 the flight window is left alone by the window manager")

    START_SET("S-PLAT-102 the input shape is set again only when it changed")
    {
      XRectangle other = { 0, 0, 7, 7 };
      NSArray *expected = @[ @"0,0,7,7" ];
      NSArray *updated = @[ @"1,2,30,40" ];

      [server setInputRect:NSMakeRect(5, 5, 20, 20) forWindow:window];
      /* Another client changes the shape; an unchanged request must not
       * write again (it would cost a round trip on every frame). */
      XShapeCombineRectangles(observer, window, ShapeInput, 0, 0, &other, 1, ShapeSet, Unsorted);
      XSync(observer, False);
      [server setInputRect:NSMakeRect(5, 5, 20, 20) forWindow:window];
      XSync(observer, False);
      PASS_EQUAL(ShapeOf(observer, window, ShapeInput), expected,
                 "the same rectangle writes nothing");
      [server setInputRect:NSMakeRect(1, 2, 30, 40) forWindow:window];
      XSync(observer, False);
      PASS_EQUAL(ShapeOf(observer, window, ShapeInput), updated, "a changed one is written");
    }
    END_SET("S-PLAT-102 the input shape is set again only when it changed")

    START_SET("S-PLAT-312 without a display")
    {
      GWWindowServer *absent = [[[GWWindowServer alloc] initWithDisplayName:@":1999"] autorelease];
      NSArray *one = @[ [NSValue valueWithRect:NSMakeRect(0, 0, 8, 8)] ];
      BOOL shaped = [absent setShapeRects:one forWindow:1];
      PASS(!shaped, "nothing is shaped and nothing raises");
    }
    END_SET("S-PLAT-312 without a display")

    [server close];
    [server release];
    XCloseDisplay(observer);
    StopPrivateServer();
  }
  return 0;
}
