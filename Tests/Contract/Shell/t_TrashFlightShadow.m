/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_TrashFlightShadow.m - the icon that flies to the Trash on Move to Trash
 * (S-OPS-409, S-PLAT-312) is drawn in a window of its own; the window
 * manager must not cast a drop shadow around that window's rectangle,
 * which would show a dark box around the whole flight path.  The test
 * catches the flight window while it is on screen, grabs the screen and
 * compares a band just outside the window with the same band once the
 * flight has landed.  The flight lasts well under a second, so the window
 * is watched and the screen grabbed through Xlib, not with tools that take
 * a good part of that time to start. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* One grab of the screen while the flight window stood still. */
typedef struct
{
  XImage *image;
  NSRect window;    /* root coordinates, top left origin */
  NSArray *visited; /* every place the window had until the grab */
} Grab;

/* Windows come and go while the test looks at them; a request about one
 * that is gone fails, which is no reason to end the test. */
static int IgnoreErrors(Display *d, XErrorEvent *e)
{
  return 0;
}

static NSRect Geometry(Display *d, Window w, BOOL *viewable)
{
  XWindowAttributes a;

  *viewable = NO;
  if (!XGetWindowAttributes(d, w, &a))
    {
      return NSZeroRect;
    }
  *viewable = a.map_state == IsViewable;
  return NSMakeRect(a.x, a.y, a.width, a.height);
}

/* A mapped child of the root window that is not in base, or None. */
static Window NewWindow(Display *d, NSSet *base)
{
  Window root, parent, *kids = NULL, found = None;
  unsigned int n = 0, i;

  if (!XQueryTree(d, DefaultRootWindow(d), &root, &parent, &kids, &n))
    {
      return None;
    }
  for (i = 0; i < n && found == None; i++)
    {
      BOOL viewable;

      if (![base containsObject: [NSNumber numberWithUnsignedLong: kids[i]]])
        {
          Geometry(d, kids[i], &viewable);
          if (viewable)
            {
              found = kids[i];
            }
        }
    }
  if (kids != NULL)
    {
      XFree(kids);
    }
  return found;
}

static NSSet *Children(Display *d)
{
  Window root, parent, *kids = NULL;
  unsigned int n = 0, i;
  NSMutableSet *set = [NSMutableSet set];

  if (XQueryTree(d, DefaultRootWindow(d), &root, &parent, &kids, &n))
    {
      for (i = 0; i < n; i++)
        {
          [set addObject: [NSNumber numberWithUnsignedLong: kids[i]]];
        }
      if (kids != NULL)
        {
          XFree(kids);
        }
    }
  return set;
}

static XImage *GrabScreen(Display *d)
{
  return XGetImage(d, DefaultRootWindow(d), 0, 0, DisplayWidth(d, DefaultScreen(d)),
                   DisplayHeight(d, DefaultScreen(d)), AllPlanes, ZPixmap);
}

/* Pixels inside outer (top left origin) but in none of holes (NSValue
 * rects) that differ clearly between two grabs of the screen; where they
 * lie goes to box when it is not NULL. */
static int Changes(XImage *a, XImage *b, NSRect outer, NSArray *holes, NSRect *box)
{
  int x, y, n = 0;
  int x0 = MAX(0, (int)NSMinX(outer)), y0 = MAX(0, (int)NSMinY(outer));
  int x1 = MIN(a->width, (int)NSMaxX(outer)), y1 = MIN(a->height, (int)NSMaxY(outer));
  NSUInteger h, count = [holes count];

  for (y = y0; y < y1; y++)
    {
      for (x = x0; x < x1; x++)
        {
          unsigned long p, q;
          int c, most = 0;
          BOOL skip = NO;

          for (h = 0; h < count && !skip; h++)
            {
              skip = NSPointInRect(NSMakePoint(x + 0.5, y + 0.5),
                                   [[holes objectAtIndex: h] rectValue]);
            }
          if (skip)
            {
              continue;
            }
          p = XGetPixel(a, x, y);
          q = XGetPixel(b, x, y);
          for (c = 0; c < 24; c += 8)
            {
              most = MAX(most, abs((int)((p >> c) & 0xff) - (int)((q >> c) & 0xff)));
            }
          if (most > 10)
            {
              n++;
              if (box != NULL)
                {
                  *box = NSUnionRect(*box, NSMakeRect(x, y, 1, 1));
                }
            }
        }
    }
  return n;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the Trash flight casts no shadow box")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *file, *trash;
    NSNumber *win;
    NSRect tile;
    NSDate *deadline;
    Display *d;
    Window flight = None;
    Grab grabs[8];
    XImage *after;
    NSMutableArray *visited = [NSMutableArray array];
    int i, count = 0, shown = 0, shadow = 0, ring, sh, polls = 0;
    NSRect shadowed = NSZeroRect, box = NSZeroRect;
    BOOL override = NO, viewable;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    d = XOpenDisplay([ShDisplay() UTF8String]);
    if (d == NULL)
      {
        SKIP("the display of the application cannot be opened")
      }
    XSetErrorHandler(IgnoreErrors);
    sh = DisplayHeight(d, DefaultScreen(d));
    root = ShFixture(@"trashflight");
    file = [root stringByAppendingPathComponent: @"flying.txt"];
    trash = [[ShHome() stringByAppendingPathComponent: @".Trash"]
                stringByAppendingPathComponent: @"flying.txt"];
    [fm removeItemAtPath: trash error: NULL];
    ShWrite(file, @"fly\n");
    [client.app openFolder: root newBrowser: NO];
    win = [ShViewerFor(client, root, 20.0) objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer of the folder opens")
    [client waitUntilIdle: 20.0];
    for (i = 0; i < 50 && ShItemNamed(client, win, @"flying.txt") == nil; i++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    [client.app selectItems: [NSArray arrayWithObject: @"flying.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    /* The pointer rests where it neither covers the flight nor lights a
     * tile. */
    ShX(@"mousemove 5 5");
    [NSThread sleepForTimeInterval: 1.0];
    /* The Trash tile changes its picture when the Trash fills, whether an
     * icon flies or not; the flying icon is looked for elsewhere. */
    tile = NSRectFromString([ShTileNamed(client, @"Trash") objectForKey: WTPTileFrame]);
    tile = NSInsetRect(NSMakeRect(NSMinX(tile), sh - NSMaxY(tile), NSWidth(tile), NSHeight(tile)),
                       -6, -6);

    {
      NSSet *base = Children(d);

      [client.app performMenuItem: @"File > Move to Trash"];
      deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
      while (flight == None && [deadline timeIntervalSinceNow] > 0)
        {
          flight = NewWindow(d, base);
          if (flight == None)
            {
              [NSThread sleepForTimeInterval: 0.005];
            }
        }
    }
    /* Grabs only while the window stands still, so a band outside it
     * shows what lies around the window, not an icon that moved on.  A
     * window that moves (an icon of its own size) may still show where it
     * was a moment ago until the screen is drawn again, so the places it
     * had are remembered and left out of the band. */
    deadline = [NSDate dateWithTimeIntervalSinceNow: 2.0];
    while (flight != None && count < 8 && [deadline timeIntervalSinceNow] > 0)
      {
        NSRect before = Geometry(d, flight, &viewable), now;
        XImage *image;

        if (!viewable)
          {
            break;
          }
        [visited addObject: [NSValue valueWithRect: NSInsetRect(before, -1, -1)]];
        if (++polls % 8 != 0)
          {
            [NSThread sleepForTimeInterval: 0.005];
            continue;
          }
        image = GrabScreen(d);
        now = Geometry(d, flight, &viewable);
        if (image != NULL && viewable && NSEqualRects(before, now))
          {
            grabs[count].image = image;
            grabs[count].window = now;
            grabs[count].visited = [[visited copy] autorelease];
            count++;
          }
        else if (image != NULL)
          {
            XDestroyImage(image);
          }
      }
    if (flight != None)
      {
        XWindowAttributes a;

        override = XGetWindowAttributes(d, flight, &a) && a.override_redirect;
      }
    [client waitUntilIdle: 30.0];
    for (i = 0; i < 50 && ![fm fileExistsAtPath: trash]; i++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS([fm fileExistsAtPath: trash], "the file is moved to the Trash")
    /* Well after the flight has landed. */
    [NSThread sleepForTimeInterval: 1.5];
    after = GrabScreen(d);

    PASS(flight != None && count > 0,
         "S-OPS-409 a window of its own shows the icon flying to the Trash (%d grabs)", count)
    if (count > 0)
      {
        shadowed = grabs[0].window;
      }
    for (i = 0; i < count && after != NULL; i++)
      {
        NSRect w = grabs[i].window, path = w;
        NSUInteger v;

        /* The icon is looked for wherever the window has been: a moving
         * window may not show it in its newest place yet. */
        for (v = 0; v < [grabs[i].visited count]; v++)
          {
            path = NSUnionRect(path, [[grabs[i].visited objectAtIndex: v] rectValue]);
          }
        if (Changes(grabs[i].image, after, path,
                    [NSArray arrayWithObject: [NSValue valueWithRect: tile]], NULL) > 0)
          {
            shown++;
          }
        /* A shadow lies in a band around the window; the pixel next to
         * the window is left out, where the edge of an icon may show. */
        ring = Changes(grabs[i].image, after, NSInsetRect(w, -12, -12), grabs[i].visited, &box);
        if (ring > shadow)
          {
            shadow = ring;
            shadowed = w;
          }
      }
    if (count > 0)
      {
        PASS(shown > 0, "S-OPS-409 a grab of the screen shows the flying icon")
        /* A shadow darkens a band along whole edges of the window, so it
         * changes at least as many pixels as the window's shorter side is
         * long; a few changed pixels elsewhere (a clock, a blinking cursor)
         * are no shadow. */
        WTP_PASS_FIXED(shown > 0 && shadow < MIN(NSWidth(shadowed), NSHeight(shadowed)),
                       "S-PLAT-312",
                       "no shadow is drawn around the flight window %s (%d pixels just outside "
                       "it change, in %s; override redirect %d)",
                       WTPStr(NSStringFromRect(shadowed)), shadow, WTPStr(NSStringFromRect(box)),
                       (int)override);
      }

    for (i = 0; i < count; i++)
      {
        XDestroyImage(grabs[i].image);
      }
    if (after != NULL)
      {
        XDestroyImage(after);
      }
    XCloseDisplay(d);
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: trash error: NULL];
    [fm removeItemAtPath: root error: NULL];
  END_SET("the Trash flight casts no shadow box")

  [pool release];
  return 0;
}
