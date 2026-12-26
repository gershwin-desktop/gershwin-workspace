/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FilePanels.m - S-PLAT-710 to S-PLAT-717: programs of other toolkits
 * ask the workspace application for its open and save panels over
 * Distributed Objects, as the toolkit modules do.  Two programs get a
 * panel each at the same time; the filter and the program's choices are
 * in the panel; a cancel from the program closes its panel while the other
 * stays; Save answers the path.  A panel for a program's X window opens
 * centered on that window, found through the X server alone (no window
 * manager runs here).  The old application has no such service: against
 * it the test dashes. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#include <X11/Xlib.h>
#include <X11/Xutil.h>

@protocol GWFilePanelServer
- (bycopy NSDictionary *) runFilePanel: (bycopy NSDictionary *)request;
- (oneway void) cancelFilePanel: (bycopy NSString *)requestID;
@end

#define SERVER @"io.github.gershwin-desktop.FilePanelServer"

/* A program waiting for its panel, on a thread of its own as the toolkit
 * modules wait. */
@interface Asker : NSObject
{
@public
  NSDictionary *request;
  NSDictionary *reply;
  BOOL done;
}
@end

@implementation Asker
- (void) ask
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *c = [NSConnection connectionWithRegisteredName: SERVER host: nil];
  id proxy = [c rootProxy];

  NS_DURING
    {
      [proxy setProtocolForProxy: @protocol(GWFilePanelServer)];
      reply = [[proxy runFilePanel: request] copy];
    }
  NS_HANDLER
    {
      reply = nil;
    }
  NS_ENDHANDLER
  done = YES;
  [pool release];
}
@end

static Asker *Ask(NSDictionary *request)
{
  Asker *asker = [[Asker new] autorelease];

  asker->request = [request retain];
  [NSThread detachNewThreadSelector: @selector(ask) toTarget: asker withObject: nil];
  return asker;
}

static BOOL WaitDone(Asker *asker, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  while (!asker->done && [limit timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  return asker->done;
}

/* The number of the visible window with this title, or nil. */
static NSNumber *WindowTitled(WTPClient *client, NSString *title, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  do
    {
      NSEnumerator *e = [[client.app windows] objectEnumerator];
      NSDictionary *w;

      while ((w = [e nextObject]) != nil)
        {
          if ([[w objectForKey: WTPWindowTitle] isEqual: title]
              && [[w objectForKey: WTPWindowVisible] boolValue])
            {
              return [w objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([limit timeIntervalSinceNow] > 0);
  return nil;
}

/* A program's top-level X window, mapped where it asks to be. */
static Window ProgramWindow(Display *display, int x, int y, int width, int height)
{
  XSetWindowAttributes attributes;
  XSizeHints hints;
  Window window;

  attributes.background_pixel = WhitePixel(display, DefaultScreen(display));
  window = XCreateWindow(display, DefaultRootWindow(display), x, y, width, height, 0,
                         CopyFromParent, InputOutput, CopyFromParent, CWBackPixel,
                         &attributes);
  hints.flags = USPosition | USSize;
  hints.x = x;
  hints.y = y;
  hints.width = width;
  hints.height = height;
  XSetWMNormalHints(display, window, &hints);
  XStoreName(display, window, "Contract Program");
  XMapWindow(display, window);
  XSync(display, False);
  return window;
}

/* The X window named name under window, searched depth first (a window
 * manager puts its frame between the root and the window). */
static Window WindowNamed(Display *display, Window window, const char *name)
{
  Window root, parent, *children = NULL, found = 0;
  unsigned int count = 0, i;
  Atom type;
  int format;
  unsigned long items, left;
  unsigned char *title = NULL;

  /* GNUstep names its windows in UTF-8 only. */
  if (XGetWindowProperty(display, window, XInternAtom(display, "_NET_WM_NAME", False), 0, 256,
                         False, AnyPropertyType, &type, &format, &items, &left, &title)
      == Success && title != NULL)
    {
      BOOL same = strcmp((char *)title, name) == 0;
      XFree(title);
      if (same)
        {
          return window;
        }
    }
  if (!XQueryTree(display, window, &root, &parent, &children, &count))
    {
      return 0;
    }
  for (i = 0; i < count && found == 0; i++)
    {
      found = WindowNamed(display, children[i], name);
    }
  if (children != NULL)
    {
      XFree(children);
    }
  return found;
}

/* The frame of a window of the application, in the application's
 * coordinates; NSZeroRect when it is not there. */
static NSRect FrameOf(WTPClient *client, NSNumber *number)
{
  NSEnumerator *e = [[client.app windows] objectEnumerator];
  NSDictionary *w;

  while ((w = [e nextObject]) != nil)
    {
      if ([[w objectForKey: WTPWindowNumber] isEqual: number])
        {
          return NSRectFromString([w objectForKey: WTPWindowFrame]);
        }
    }
  return NSZeroRect;
}

static BOOL HasControl(WTPClient *client, NSNumber *window, NSString *title)
{
  NSEnumerator *e = [[client.app controlsInWindow: window] objectEnumerator];
  NSDictionary *control;

  while ((control = [e nextObject]) != nil)
    {
      if ([[control objectForKey: WTPControlTitle] isEqual: title])
        {
          return YES;
        }
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: file panels for other programs")
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
      [NSString stringWithFormat: @"filepanels-%d", getpid()]];
    NSConnection *c;
    id server = nil;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 10.0];
    [[NSFileManager defaultManager] createDirectoryAtPath: folder
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    [@"x" writeToFile: [folder stringByAppendingPathComponent: @"a.txt"]
           atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    c = [NSConnection connectionWithRegisteredName: SERVER host: nil];
    [c setRequestTimeout: 5.0];
    [c setReplyTimeout: 5.0];
    NS_DURING
      server = [c rootProxy];
    NS_HANDLER
      server = nil;
    NS_ENDHANDLER
    WTP_PASS_FIXED(server != nil, "S-PLAT-710",
                   "the application serves %s", [SERVER UTF8String]);
    if (server != nil)
      {
        Asker *open, *save;
        NSNumber *openWindow, *saveWindow;

        [server setProtocolForProxy: @protocol(GWFilePanelServer)];
        open = Ask([NSDictionary dictionaryWithObjectsAndKeys:
          @"contract-open", @"RequestID", @"Open", @"Mode",
          @"Contract Open", @"Title", folder, @"Folder",
          [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
            @"Text", @"Name", [NSArray arrayWithObject: @"*.txt"], @"Patterns", nil]],
          @"Filters",
          [NSArray arrayWithObject: [NSDictionary dictionaryWithObjectsAndKeys:
            @"ro", @"ID", @"Open read-only", @"Label", @"true", @"Default", nil]],
          @"Choices", nil]);
        openWindow = WindowTitled(client, @"Contract Open", 10.0);
        PASS(openWindow != nil, "S-PLAT-710 an open request shows a panel");
        save = Ask([NSDictionary dictionaryWithObjectsAndKeys:
          @"contract-save", @"RequestID", @"Save", @"Mode",
          @"Contract Save", @"Title", folder, @"Folder", @"new.txt", @"Name", nil]);
        saveWindow = WindowTitled(client, @"Contract Save", 10.0);
        PASS(saveWindow != nil && WindowTitled(client, @"Contract Open", 1.0) != nil,
             "S-PLAT-713 a second program's panel opens beside the first");
        PASS(openWindow != nil && HasControl(client, openWindow, @"Open read-only"),
             "S-PLAT-717 the program's choice is in its panel");

        [server cancelFilePanel: @"contract-open"];
        PASS(WaitDone(open, 5.0) && [[open->reply objectForKey: @"Result"] isEqual: @"Cancel"],
             "S-PLAT-714 the program's cancel closes its panel and answers Cancel");
        PASS(!save->done && WindowTitled(client, @"Contract Save", 1.0) != nil,
             "S-PLAT-713 the other panel stays and its program still waits");

        if (saveWindow != nil)
          {
            [client.app pressButton: @"Save" inWindow: saveWindow];
          }
        PASS(WaitDone(save, 5.0)
             && [[save->reply objectForKey: @"Result"] isEqual: @"OK"]
             && [[save->reply objectForKey: @"Paths"] isEqual:
                  [NSArray arrayWithObject: [folder stringByAppendingPathComponent: @"new.txt"]]],
             "S-PLAT-712 Save answers the path of the name in the folder: %s",
             [[save->reply description] UTF8String]);
        if (!save->done)
          {
            [server cancelFilePanel: @"contract-save"];
            WaitDone(save, 5.0);
          }
        /* S-PLAT-717: centered on the program's window.  The window sits
         * off the screen's center, so a panel centered on the screen
         * misses it. */
        {
          Display *display = XOpenDisplay(NULL);
          int rootWidth, rootHeight, width = 360, height = 240, x, y;
          Window program;
          Asker *placed;
          NSNumber *placedWindow;
          NSRect frame;
          double dx, dy;

          if (display == NULL)
            {
              SKIP("no X display to put a program's window on")
            }
          rootWidth = DisplayWidth(display, DefaultScreen(display));
          rootHeight = DisplayHeight(display, DefaultScreen(display));
          x = rootWidth / 2 + 60 - width / 2;
          y = rootHeight / 2 + 40 - height / 2;
          program = ProgramWindow(display, x, y, width, height);
          [NSThread sleepForTimeInterval: 0.5];
          /* Where it is: a window manager may have moved it. */
          {
            Window child;
            XTranslateCoordinates(display, program, DefaultRootWindow(display), 0, 0,
                                  &x, &y, &child);
          }
          placed = Ask([NSDictionary dictionaryWithObjectsAndKeys:
            @"contract-placed", @"RequestID", @"Save", @"Mode",
            @"Contract Placed", @"Title", folder, @"Folder",
            [NSNumber numberWithUnsignedLong: program], @"ParentWindow", nil]);
          placedWindow = WindowTitled(client, @"Contract Placed", 10.0);
          [NSThread sleepForTimeInterval: 0.5];
          frame = FrameOf(client, placedWindow);
          /* The application counts from the bottom, X from the top. */
          dx = NSMidX(frame) - (x + width / 2.0);
          dy = (rootHeight - NSMidY(frame)) - (y + height / 2.0);
          PASS(placedWindow != nil && fabs(dx) <= 4 && fabs(dy) <= 4,
               "S-PLAT-717 the panel opens centered on the program's window "
               "(window %d,%d %dx%d, panel %s, off by %.0f,%.0f)",
               x, y, width, height, [NSStringFromRect(frame) UTF8String], dx, dy);
          /* And where the X server shows it, not only where the application
           * thinks it is. */
          {
            Window panel = WindowNamed(display, DefaultRootWindow(display), "Contract Placed");
            XWindowAttributes attributes;
            Window child;
            int px = 0, py = 0;

            attributes.width = attributes.height = 0;
            if (panel != 0)
              {
                XGetWindowAttributes(display, panel, &attributes);
                XTranslateCoordinates(display, panel, DefaultRootWindow(display), 0, 0,
                                      &px, &py, &child);
              }
            dx = (px + attributes.width / 2.0) - (x + width / 2.0);
            dy = (py + attributes.height / 2.0) - (y + height / 2.0);
            PASS(panel != 0 && fabs(dx) <= 4 && fabs(dy) <= 4,
                 "S-PLAT-717 on the screen too (panel at %d,%d %dx%d, off by %.0f,%.0f)",
                 px, py, attributes.width, attributes.height, dx, dy);
          }
          [server cancelFilePanel: @"contract-placed"];
          WaitDone(placed, 5.0);

          /* A window the program has not shown yet has no place on the
           * screen to center on: the panel is centered on the screen,
           * not pushed into the corner where the hidden window sits. */
          XUnmapWindow(display, program);
          XMoveResizeWindow(display, program, 0, 0, 1, 1);
          XSync(display, False);
          [NSThread sleepForTimeInterval: 0.3];
          placed = Ask([NSDictionary dictionaryWithObjectsAndKeys:
            @"contract-hidden", @"RequestID", @"Save", @"Mode",
            @"Contract Hidden", @"Title", folder, @"Folder",
            [NSNumber numberWithUnsignedLong: program], @"ParentWindow", nil]);
          placedWindow = WindowTitled(client, @"Contract Hidden", 10.0);
          [NSThread sleepForTimeInterval: 0.5];
          frame = FrameOf(client, placedWindow);
          dx = NSMidX(frame) - rootWidth / 2.0;
          dy = (rootHeight - NSMidY(frame)) - rootHeight / 2.0;
          PASS(placedWindow != nil && fabs(dx) <= 4 && fabs(dy) <= 60,
               "S-PLAT-717 for a window not shown yet the panel opens centered "
               "on the screen (panel %s, off by %.0f,%.0f)",
               [NSStringFromRect(frame) UTF8String], dx, dy);
          [server cancelFilePanel: @"contract-hidden"];
          WaitDone(placed, 5.0);
          XDestroyWindow(display, program);
          XCloseDisplay(display);
        }
      }
    [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
  END_SET("Shell: file panels for other programs")

  [pool release];
  return 0;
}
