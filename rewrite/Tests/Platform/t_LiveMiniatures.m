/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock's side of the live miniature protocol (S-DOCK-060,
 * S-DOCK-061) against a private Xvfb.  The test plays the window manager:
 * it advertises the protocol, lists windows on the root and reads the
 * answers the framework writes on the client windows. */

#import "GWLiveMiniatures.h"
#import "PlatformTestSupport.h"
#import "Testing.h"

#include <X11/Xatom.h>

static Display *wm;

static Atom A(const char *name)
{
  return XInternAtom(wm, name, False);
}

static void SetSupported(BOOL supported)
{
  Atom atoms[2] = { A("_NET_WM_STATE"), A("_WINDOW_LIVE_MINIATURE") };
  XChangeProperty(wm, DefaultRootWindow(wm), A("_NET_SUPPORTED"), XA_ATOM, 32, PropModeReplace,
                  (const unsigned char *)atoms, supported ? 2 : 1);
  XSync(wm, False);
}

static void List(const Window *windows, int count)
{
  XChangeProperty(wm, DefaultRootWindow(wm), A("_WINDOW_LIVE_MINIATURES"), XA_WINDOW, 32,
                  PropModeReplace, (const unsigned char *)windows, count);
  XSync(wm, False);
}

static Window MakeWindow(const char *title)
{
  Window window = XCreateSimpleWindow(wm, DefaultRootWindow(wm), 0, 0, 50, 50, 0, 0, 0);
  XStoreName(wm, window, title);
  XSync(wm, False);
  return window;
}

/* The 32-bit values of a property, count 0 when unset. */
static int Longs(Window window, const char *property, long *values, int max)
{
  Atom type;
  int format;
  unsigned long count, remaining;
  unsigned char *data = NULL;
  int i;

  if (XGetWindowProperty(wm, window, A(property), 0, max, False, AnyPropertyType, &type, &format,
                         &count, &remaining, &data) != Success ||
      type == None) {
    return 0;
  }
  for (i = 0; i < (int)count && i < max; i++) {
    values[i] = ((long *)data)[i];
  }
  XFree(data);
  return (int)count;
}

@interface Recorder : NSObject <GWLiveMiniaturesDelegate>
@property (nonatomic) int changes;
@end

@implementation Recorder
- (void)liveMiniaturesDidChange:(GWLiveMiniatures *)miniatures
{
  _changes++;
}
@end

static void RunUntil(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  while (!done() && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *display = StartPrivateServer();

  START_SET("live miniatures")
  if (display == nil) {
    SKIP("no Xvfb could start")
  }
  wm = XOpenDisplay([display UTF8String]);
  Window one = MakeWindow("One"), two = MakeWindow("Two"), three = MakeWindow("Three");
  Window dock = MakeWindow("Dock");
  Recorder *recorder = [[Recorder new] autorelease];
  GWLiveMiniatures *miniatures =
      [[[GWLiveMiniatures alloc] initWithDisplayName:display] autorelease];
  miniatures.delegate = recorder;

  /* Without the window manager's support the list is not read. */
  Window first[3] = { one, two, three };
  List(first, 3);
  SetSupported(NO);
  PASS([miniatures start], "the watcher starts on a display");
  PASS(!miniatures.supported && [miniatures.listedWindows count] == 0,
       "an unsupporting window manager lists nothing");

  SetSupported(YES);
  RunUntil(2, ^{
    return (BOOL)(miniatures.supported);
  });
  PASS(miniatures.supported, "support advertised later is noticed without polling");
  PASS_EQUAL(miniatures.listedWindows, (@[ @(one), @(two), @(three) ]),
             "the listed windows in the window manager's order");

  NSArray *shown = [miniatures windowsToShowWithLimit:2];
  PASS_EQUAL(shown, (@[ @(one), @(two) ]), "at most the limit, in the order they came");

  /* two is restored, a fourth window comes: three stays out while
   * listed, four takes the free place. */
  Window four = MakeWindow("Four");
  Window second[3] = { one, three, four };
  int before = recorder.changes;
  List(second, 3);
  RunUntil(2, ^{
    return (BOOL)(recorder.changes > before);
  });
  shown = [miniatures windowsToShowWithLimit:2];
  PASS_EQUAL(shown, (@[ @(one), @(four) ]), "a window once left out stays out while listed");

  /* The answer goes on after the rectangle. */
  PASS([miniatures placeWindow:one atRect:NSMakeRect(10.4, 20, 40, 40) aboveWindow:dock],
       "a shown window is answered");
  long values[4] = { 0 };
  PASS(Longs(one, "_NET_WM_ICON_GEOMETRY", values, 4) == 4 && values[0] == 10 && values[1] == 20 &&
           values[2] == 41 && values[3] == 40,
       "the tile's rectangle is written rounded outwards");
  PASS(Longs(one, "_WINDOW_LIVE_MINIATURE", values, 1) == 1 && (Window)values[0] == dock,
       "the answer names the Dock's window");
  PASS(![miniatures placeWindow:three atRect:NSMakeRect(0, 0, 40, 40) aboveWindow:dock] &&
           Longs(three, "_WINDOW_LIVE_MINIATURE", values, 1) == 0,
       "a window left out is never answered");

  /* An unchanged rectangle writes nothing; a moved one only the
   * rectangle. */
  XDeleteProperty(wm, one, A("_NET_WM_ICON_GEOMETRY"));
  XDeleteProperty(wm, one, A("_WINDOW_LIVE_MINIATURE"));
  XSync(wm, False);
  [miniatures placeWindow:one atRect:NSMakeRect(10.4, 20, 40, 40) aboveWindow:dock];
  PASS(Longs(one, "_NET_WM_ICON_GEOMETRY", values, 4) == 0,
       "the same rectangle is not written again");
  [miniatures placeWindow:one atRect:NSMakeRect(60, 20, 48, 48) aboveWindow:dock];
  PASS(Longs(one, "_NET_WM_ICON_GEOMETRY", values, 4) == 4 && values[0] == 60 && values[2] == 48,
       "a moved tile writes its new rectangle");
  PASS(Longs(one, "_WINDOW_LIVE_MINIATURE", values, 1) == 0,
       "the answer is given once per listing");
  PASS_EQUAL([miniatures titleOfWindow:four], @"Four", "the title comes from the window");

  /* Limit 0 (the setting off) makes no new tile; a tile already made
   * stays while its window is listed, because the window manager has no
   * way to take a live miniature back but the Dock window's end. */
  Window five = MakeWindow("Five");
  Window third[4] = { one, three, four, five };
  before = recorder.changes;
  List(third, 4);
  RunUntil(2, ^{
    return (BOOL)(recorder.changes > before);
  });
  PASS_EQUAL([miniatures windowsToShowWithLimit:0], (@[ @(one), @(four) ]),
             "limit 0 keeps the tiles made and makes no new one");
  PASS_EQUAL([miniatures windowsToShowWithLimit:8], (@[ @(one), @(four) ]),
             "a window left out at limit 0 stays out while listed");

  [miniatures stop];
  XCloseDisplay(wm);
  StopPrivateServer();
  END_SET("live miniatures")

  [pool release];
  return 0;
}
