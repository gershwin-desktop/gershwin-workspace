/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LaunchBounce.m - S-DOCK-022: a launch makes the Dock tile of its
 * application bounce from the request on, however it was asked for, and
 * the bounce ends once the application's window shows.  Two requests are
 * tried: a double click on the application in a viewer, a launch another
 * GNUstep program asks of NSWorkspace, which the toolkit hands to the
 * workspace application, and gopen, which the menu bar opens applications
 * with.  The bounce is read from the screen: the
 * tile's picture is grabbed again and again and compared with the tile at
 * rest, shifted up by every height, so nothing but what a user sees is
 * measured. */

#import <AppKit/AppKit.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/Xatom.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* Pixels above the tile that are grabbed too, for the icon in the air. */
#define LBAbove 48

typedef struct
{
  int x, y, w, h;
} LBRegion;

/* A window that goes away between two requests is no error of the test. */
static int LBIgnoreErrors(Display *d, XErrorEvent *e)
{
  return 0;
}

static double LBNow(void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

/* The grey levels of the region, one byte a pixel; nil when it could not be
 * read. */
static NSData *LBGrab(Display *d, LBRegion r)
{
  XImage *image = XGetImage(d, DefaultRootWindow(d), r.x, r.y, r.w, r.h, AllPlanes, ZPixmap);
  NSMutableData *grey;
  unsigned char *bytes;
  int i, j;

  if (image == NULL)
    {
      return nil;
    }
  grey = [NSMutableData dataWithLength: r.w * r.h];
  bytes = [grey mutableBytes];
  for (j = 0; j < r.h; j++)
    {
      for (i = 0; i < r.w; i++)
        {
          unsigned long p = XGetPixel(image, i, j);

          bytes[j * r.w + i] = (((p >> 16) & 255) * 3 + ((p >> 8) & 255) * 6 + (p & 255)) / 10;
        }
    }
  XDestroyImage(image);
  return grey;
}

/* How many pixels the icon in frame stands above where it is in rest: the
 * shift of the upper part of the tile (above the running dot) that matches
 * best, 0 when no shift matches clearly better than none. */
static int LBLift(NSData *frame, NSData *rest, LBRegion r, int tile)
{
  const unsigned char *f = [frame bytes];
  const unsigned char *g = [rest bytes];
  int top = LBAbove + tile / 8;
  int bottom = LBAbove + tile * 5 / 8;
  int left = r.w / 2 - tile / 3;
  int right = r.w / 2 + tile / 3;
  double none = 0, best = -1;
  int lift = 0, s, i, j;

  for (s = 0; s <= LBAbove - 2; s++)
    {
      double sum = 0;

      for (j = top; j < bottom; j++)
        {
          for (i = left; i < right; i++)
            {
              sum += abs((int)f[(j - s) * r.w + i] - (int)g[j * r.w + i]);
            }
        }
      if (s == 0)
        {
          none = sum;
        }
      if (best < 0 || sum < best)
        {
          best = sum;
          lift = s;
        }
    }
  return best < none * 0.6 ? lift : 0;
}

/* Whether a program whose windows are of the instance name shows one on
 * the screen: read from the window manager's list in this process, as a
 * helper program would stall the grabs for longer than a hop. */
static BOOL LBShown(Display *d, NSString *name)
{
  Atom list = XInternAtom(d, "_NET_CLIENT_LIST", False);
  Atom type;
  int format;
  unsigned long count = 0, after = 0, i;
  unsigned char *data = NULL;
  BOOL shown = NO;

  if (XGetWindowProperty(d, DefaultRootWindow(d), list, 0, 4096, False, XA_WINDOW, &type,
                         &format, &count, &after, &data) != Success || data == NULL)
    {
      return NO;
    }
  for (i = 0; i < count && !shown; i++)
    {
      Window w = ((Window *)data)[i];
      XClassHint hint = { NULL, NULL };
      XWindowAttributes attributes;

      if (XGetClassHint(d, w, &hint))
        {
          shown = hint.res_name != NULL && strcmp(hint.res_name, [name UTF8String]) == 0
            && XGetWindowAttributes(d, w, &attributes) && attributes.map_state == IsViewable;
          if (hint.res_name != NULL)
            {
              XFree(hint.res_name);
            }
          if (hint.res_class != NULL)
            {
              XFree(hint.res_class);
            }
        }
    }
  XFree(data);
  return shown;
}

/* Watches the tile from just after a launch request was made: the highest
 * lift before the window showed and up to a hop after, and the highest
 * lift from a second after it showed for one and a half seconds. */
static BOOL LBWatch(Display *d, LBRegion r, int tile, NSData *rest, NSString *name,
                    int *during, int *after)
{
  double start = LBNow(), shown = 0, lastLook = 0;

  *during = 0;
  *after = 0;
  while (LBNow() - start < 30)
    {
      double now = LBNow();
      NSData *frame = LBGrab(d, r);
      int lift = frame != nil ? LBLift(frame, rest, r, tile) : 0;

      if (shown == 0 || now < shown + 0.4)
        {
          *during = MAX(*during, lift);
        }
      else if (now > shown + 1.0)
        {
          *after = MAX(*after, lift);
        }
      if (shown > 0 && now > shown + 2.5)
        {
          return YES;
        }
      if (shown == 0 && now - lastLook > 0.1)
        {
          lastLook = now;
          if (LBShown(d, name))
            {
              shown = LBNow();
            }
        }
      usleep(5000);
    }
  return NO;
}

/* The tile of TextEdit at rest, with the pointer away from the Dock. */
static NSData *LBRest(WTPClient *c, Display *d, int height, LBRegion *r, int *tile)
{
  NSRect frame;

  ShX(@"mousemove 400 300");
  [NSThread sleepForTimeInterval: 1.5];
  frame = NSRectFromString([ShTileNamed(c, @"TextEdit") objectForKey: WTPTileFrame]);
  *tile = (int)NSHeight(frame);
  r->x = (int)NSMinX(frame);
  r->w = (int)NSWidth(frame);
  r->y = height - (int)NSMaxY(frame) - LBAbove;
  r->h = (int)NSHeight(frame) + LBAbove;
  if (r->y < 0 || r->w <= 0)
    {
      return nil;
    }
  return LBGrab(d, *r);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-022 a launch bounces the tile until the window shows")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    Display *d;
    NSString *geometry, *app, *folder;
    NSDictionary *viewer;
    NSNumber *window;
    NSRect icon;
    LBRegion r;
    NSData *rest;
    int height, tile, during, after;
    BOOL watched;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    d = XOpenDisplay([ShDisplay() UTF8String]);
    if (d == NULL || height <= 0)
      {
        SKIP("the display of the application cannot be read")
      }
    XSetErrorHandler(LBIgnoreErrors);
    if (ShTileNamed(client, @"TextEdit") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit tile")
      }
    app = [ShTileNamed(client, @"TextEdit") objectForKey: WTPTilePath];
    if ([app length] == 0)
      {
        app = [[NSWorkspace sharedWorkspace] fullPathForApplication: @"TextEdit"];
      }
    folder = [app stringByDeletingLastPathComponent];

    /* A double click on the application in a viewer. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    window = [[client.app openFolder: folder newBrowser: NO] objectForKey: @"window"];
    viewer = ShViewerFor(client, folder, 10.0);
    if (viewer != nil)
      {
        window = [viewer objectForKey: WTPWindowNumber];
      }
    [client waitUntilIdle: 10.0];
    /* Selected, so the view scrolls it into sight; a list row has no icon
     * frame of its own and is hit anywhere. */
    [client.app selectItems: [NSArray arrayWithObject: [app lastPathComponent]] inWindow: window];
    [client waitUntilIdle: 10.0];
    icon = NSRectFromString([ShItemNamed(client, window, [app lastPathComponent])
                              objectForKey: WTPItemIconFrame]);
    if (NSIsEmptyRect(icon))
      {
        icon = NSRectFromString([ShItemNamed(client, window, [app lastPathComponent])
                                  objectForKey: WTPItemFrame]);
        icon.size.width = MIN(NSWidth(icon), 60);
      }
    rest = LBRest(client, d, height, &r, &tile);
    PASS(rest != nil && !NSIsEmptyRect(icon),
         "the tile of TextEdit and its icon in a viewer of %s are found", [folder UTF8String])
    [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                           @"click", WTPMouseKind,
                           NSStringFromPoint(NSMakePoint(NSMidX(icon), NSMidY(icon))), WTPMousePoint,
                           [NSNumber numberWithInt: 2], WTPMouseClicks, nil]
             inWindow: window];
    watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
    PASS(watched, "a double click in a viewer starts TextEdit and its window shows")
    WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                   "the tile bounced from the double click on (%d pixels up)", during);
    PASS(watched && after <= 1,
         "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)
    [client.app closeWindow: window];

    /* A launch another program asks of NSWorkspace. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    rest = LBRest(client, d, height, &r, &tile);
    PASS([[NSWorkspace sharedWorkspace] launchApplication: app],
         "S-SHELL-156 another program asks NSWorkspace to launch TextEdit")
    watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
    PASS(watched, "TextEdit starts and its window shows")
    WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                   "the tile bounced from the request on (%d pixels up)", during);
    PASS(watched && after <= 1,
         "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)

    /* The menu bar opens an application with gopen, which asks
     * NSWorkspace as well. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath: @"/System/Library/Tools/gopen"])
      {
        rest = LBRest(client, d, height, &r, &tile);
        ShSh([NSString stringWithFormat: @"DISPLAY=%@ /System/Library/Tools/gopen '%@' "
                                         @">/dev/null 2>&1 &", ShDisplay(), app], NULL);
        watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
        PASS(watched, "gopen starts TextEdit and its window shows")
        WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                       "the tile bounced from gopen's request on (%d pixels up)", during);
        PASS(watched && after <= 1,
             "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)
      }

    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    XCloseDisplay(d);
  END_SET("S-DOCK-022 a launch bounces the tile until the window shows")

  [pool release];
  return 0;
}
