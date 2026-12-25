/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockLabelShadow.m - the name label of a Dock tile (S-DOCK-056) is a
 * rounded box drawn in a window of its own with a clear border; the window
 * manager must not cast a drop shadow around that window's rectangle,
 * which would show a dark box around the label.  The label is brought up
 * on several tiles, also moving straight from one tile to the next so the
 * window is reused, and again after it was hidden, since the shadow is
 * decided when the window is first mapped and may differ on a later map.
 * Each time the screen is grabbed through Xlib at once when the window
 * shows and again once it has settled, and a band just outside the window
 * is compared with the same band once the label is gone.  Only the band
 * above the label and the upper half of its sides are compared: below, the
 * magnified tiles change as the pointer leaves. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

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

static NSSet *Viewable(Display *d)
{
  Window root, parent, *kids = NULL;
  unsigned int n = 0, i;
  NSMutableSet *set = [NSMutableSet set];

  if (XQueryTree(d, DefaultRootWindow(d), &root, &parent, &kids, &n))
    {
      for (i = 0; i < n; i++)
        {
          BOOL viewable;

          Geometry(d, kids[i], &viewable);
          if (viewable)
            {
              [set addObject: [NSNumber numberWithUnsignedLong: kids[i]]];
            }
        }
      if (kids != NULL)
        {
          XFree(kids);
        }
    }
  return set;
}

/* A viewable child of the root window that is not in base, or None. */
static Window NewWindow(Display *d, NSSet *base)
{
  NSMutableSet *now = [NSMutableSet setWithSet: Viewable(d)];

  [now minusSet: base];
  return [now count] == 1 ? [[now anyObject] unsignedLongValue] : None;
}

static XImage *GrabScreen(Display *d)
{
  return XGetImage(d, DefaultRootWindow(d), 0, 0, DisplayWidth(d, DefaultScreen(d)),
                   DisplayHeight(d, DefaultScreen(d)), AllPlanes, ZPixmap);
}

/* Pixels inside outer (top left origin) but in none of holes (NSValue
 * rects) that differ clearly between two grabs of the screen. */
static int Changes(XImage *a, XImage *b, NSRect outer, NSArray *holes)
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
            }
        }
    }
  return n;
}

/* The pointer on the middle of the tile named name; the Dock magnifies
 * under the pointer, so the tile is aimed at again where it now is. */
static void PointAt(WTPClient *client, NSString *name, int sh)
{
  int round;

  for (round = 0; round < 3; round++)
    {
      NSRect r = NSRectFromString([ShTileNamed(client, name) objectForKey: WTPTileFrame]);

      ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(r),
                                      sh - (int)NSMidY(r)]);
      [NSThread sleepForTimeInterval: round == 0 ? 0.05 : 0.3];
    }
}

/* Changed pixels in the band outside label (top left origin) that the
 * Dock leaves alone: above it and along the upper half of its sides. */
static int Band(XImage *with, XImage *without, NSRect label)
{
  NSRect outer = NSInsetRect(label, -12, -12);
  NSArray *holes = [NSArray arrayWithObjects:
    [NSValue valueWithRect: NSInsetRect(label, -1, -1)],
    [NSValue valueWithRect: NSMakeRect(0, NSMidY(label), 100000, 100000)], nil];

  return Changes(with, without, outer, holes);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the Dock label casts no shadow box")
    Display *d;
    NSArray *tiles;
    NSMutableArray *names = [NSMutableArray array];
    NSUInteger i;
    int sh, round, shown = 0, worst = 0, checked = 0, drawn = 0, settled = 0, worstEdge = 0;
    NSMutableArray *blank = [NSMutableArray array];
    NSRect worstRect = NSZeroRect;
    NSString *worstWhen = @"";
    BOOL override = YES;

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
    [client waitUntilIdle: 20.0];
    tiles = ShTiles(client);
    for (i = 0; i < [tiles count] && [names count] < 3; i++)
      {
        [names addObject: [[tiles objectAtIndex: i] objectForKey: WTPTileName]];
      }
    if ([names count] > 0 && ![names containsObject: @"Trash"] && ShTileNamed(client, @"Trash"))
      {
        [names replaceObjectAtIndex: [names count] - 1 withObject: @"Trash"];
      }

    /* Twice over the tiles: the first round finds the label window new,
     * the second maps it again.  Within a round the pointer goes straight
     * from tile to tile, so the label window moves while it is up. */
    for (round = 0; round < 2; round++)
      {
        NSMutableArray *grabs = [NSMutableArray array];
        NSSet *base;
        Window label = None;
        NSRect last = NSZeroRect;
        XImage *after;

        ShX(@"mousemove 400 200");
        [NSThread sleepForTimeInterval: 1.0];
        base = Viewable(d);
        for (i = 0; i < [names count]; i++)
          {
            NSString *name = [names objectAtIndex: i];
            NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
            NSRect now = NSZeroRect;
            BOOL viewable = NO, found = NO;
            XImage *image;

            PointAt(client, name, sh);
            while (!found && [deadline timeIntervalSinceNow] > 0)
              {
                if (label == None)
                  {
                    label = NewWindow(d, base);
                  }
                if (label != None)
                  {
                    now = Geometry(d, label, &viewable);
                    found = viewable && !NSEqualRects(now, last);
                  }
                if (!found)
                  {
                    [NSThread sleepForTimeInterval: 0.005];
                  }
              }
            if (!found)
              {
                NSLog(@"no label window for %@", name);
                continue;
              }
            shown++;
            {
              XWindowAttributes a;

              if (XGetWindowAttributes(d, label, &a) && !a.override_redirect)
                {
                  override = NO;
                }
            }
            /* At once, when the window manager has just been told of
             * the window or its move, and once everything is drawn. */
            image = GrabScreen(d);
            if (image != NULL)
              {
                [grabs addObject: [NSArray arrayWithObjects:
                  [NSValue valueWithPointer: image], [NSValue valueWithRect: now],
                  [NSString stringWithFormat: @"%@ at once, round %d", name, round + 1], nil]];
              }
            [NSThread sleepForTimeInterval: 0.6];
            image = GrabScreen(d);
            now = Geometry(d, label, &viewable);
            if (image != NULL && viewable)
              {
                [grabs addObject: [NSArray arrayWithObjects:
                  [NSValue valueWithPointer: image], [NSValue valueWithRect: now],
                  [NSString stringWithFormat: @"%@ settled, round %d", name, round + 1], nil]];
              }
            else if (image != NULL)
              {
                XDestroyImage(image);
              }
            last = now;
          }
        ShX(@"mousemove 400 200");
        [NSThread sleepForTimeInterval: 1.0];
        after = GrabScreen(d);
        for (i = 0; i < [grabs count]; i++)
          {
            NSArray *g = [grabs objectAtIndex: i];
            XImage *image = [[g objectAtIndex: 0] pointerValue];
            NSRect rect = [[g objectAtIndex: 1] rectValue];

            if (after != NULL)
              {
                int n = Band(image, after, rect);
                int seen = Changes(image, after, NSInsetRect(rect, 12, 12), nil);
                int edge = Changes(image, after, rect,
                                   [NSArray arrayWithObject:
                                     [NSValue valueWithRect: NSInsetRect(rect, 3, 3)]]);

                checked++;
                /* A grab at once may come before the label is drawn into
                 * its new window (once in twelve on a busy machine); it
                 * still shows a shadow there would be.  Settled, the box
                 * must show. */
                if ([[g objectAtIndex: 2] rangeOfString: @" at once,"].location != NSNotFound)
                  {
                    if (seen == 0)
                      {
                        [blank addObject: [g objectAtIndex: 2]];
                      }
                  }
                else
                  {
                    settled++;
                    if (seen > 0)
                      {
                        drawn++;
                      }
                    else
                      {
                        [blank addObject: [g objectAtIndex: 2]];
                      }
                  }
                worstEdge = MAX(worstEdge, edge);
                if (n >= worst)
                  {
                    worst = n;
                    worstRect = rect;
                    worstWhen = [g objectAtIndex: 2];
                  }
              }
            XDestroyImage(image);
          }
        if (after != NULL)
          {
            XDestroyImage(after);
          }
      }

    PASS(shown == 2 * (int)[names count], "S-DOCK-056 resting on a tile shows its label (%d of %lu)",
         shown, (unsigned long)(2 * [names count]))
    if (shown > 0)
      {
        PASS(settled > 0 && drawn == settled,
             "S-DOCK-056 every settled grab shows the label's box (%d of %d; blank: %s)", drawn,
             settled, WTPStr([blank componentsJoinedByString: @", "]))
        /* The window's outer border is clear: there the screen shows what
         * lies beneath, as it does once the label is gone. */
        PASS(checked > 0 && worstEdge < 8, "S-DOCK-056 the label window's border is clear (%d "
             "pixels of it differ from the screen beneath)", worstEdge)
        /* A shadow darkens a band along whole edges of the window, at
         * least as many pixels as the label is high; a few changed pixels
         * elsewhere are no shadow. */
        WTP_PASS_FIXED(checked > 0 && worst < MIN(NSWidth(worstRect), NSHeight(worstRect)),
                       "S-PLAT-313",
                       "no shadow is drawn around the label window (%d pixels just outside "
                       "%s change, %s; %d grabs; override redirect %d)",
                       worst, WTPStr(NSStringFromRect(worstRect)), WTPStr(worstWhen), checked,
                       (int)override);
      }
    ShX(@"mousemove 400 200");
    XCloseDisplay(d);
  END_SET("the Dock label casts no shadow box")

  [pool release];
  return 0;
}
