/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_TrashFlight.m - S-OPS-409: whichever way an item is moved to the
 * Trash, its icon is seen flying from where it was shown to the Dock's
 * Trash tile.  The flight is a window of its own that shows only the icon
 * (a small window that moves, or a large one shaped to the icon), so the
 * test watches the part of every new window that shows on the screen,
 * through Xlib, from the moment the move begins: the flight maps, takes
 * several places along the way, shows a picture on its way, begins at
 * the icon and ends on the Trash tile.  Tried from a folder window in each
 * view, by the menu and by the keyboard, and from the Desktop.  The Scale
 * suite runs the same test with a scale factor set. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/extensions/shape.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static int IgnoreErrors(Display *d, XErrorEvent *e)
{
  return 0;
}

/* The part of w that shows, in root coordinates with a top left origin,
 * or an empty rectangle when w is not viewable. */
static NSRect Shown(Display *d, Window w)
{
  XWindowAttributes a;
  Bool bounding, clip;
  int bx, by, cx, cy;
  unsigned int bw, bh, cw, ch;

  if (!XGetWindowAttributes(d, w, &a) || a.map_state != IsViewable)
    {
      return NSZeroRect;
    }
  if (XShapeQueryExtents(d, w, &bounding, &bx, &by, &bw, &bh, &clip, &cx, &cy, &cw, &ch)
      && bounding)
    {
      return NSMakeRect(a.x + bx, a.y + by, bw, bh);
    }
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
          if (!NSIsEmptyRect(Shown(d, kids[i])))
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

static CGFloat Distance(NSRect a, NSRect b)
{
  return hypot(NSMidX(a) - NSMidX(b), NSMidY(a) - NSMidY(b));
}

static XImage *GrabScreen(Display *d)
{
  return XGetImage(d, DefaultRootWindow(d), 0, 0, DisplayWidth(d, DefaultScreen(d)),
                   DisplayHeight(d, DefaultScreen(d)), AllPlanes, ZPixmap);
}

/* Pixels inside r (top left origin) that differ clearly between two
 * grabs of the screen. */
static int Changes(XImage *a, XImage *b, NSRect r)
{
  int x, y, n = 0;
  int x0 = MAX(0, (int)NSMinX(r)), y0 = MAX(0, (int)NSMinY(r));
  int x1 = MIN(a->width, (int)NSMaxX(r)), y1 = MIN(a->height, (int)NSMaxY(r));

  for (y = y0; y < y1; y++)
    {
      for (x = x0; x < x1; x++)
        {
          unsigned long p = XGetPixel(a, x, y), q = XGetPixel(b, x, y);
          int c, most = 0;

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

/* One window that showed up after the move began. */
@interface Seen : NSObject
{
@public
  NSMutableArray *places; /* NSValue, top left origin */
  XImage *grabs[5];       /* the screen while the window stood at grabbed */
  NSRect grabbed[5];
  NSRect around[5];       /* grabbed and the places just before it */
  int count;
}
@end

@implementation Seen
- (id) init
{
  self = [super init];
  places = [NSMutableArray new];
  return self;
}
- (void) dealloc
{
  int i;

  [places release];
  for (i = 0; i < count; i++)
    {
      XDestroyImage(grabs[i]);
    }
  [super dealloc];
}
@end

/* Starts the move with trigger and watches the windows that show up for
 * a flight from icon to tile (both top left origin).  Answers a line on
 * what was seen; flew tells whether it was a flight. */
static NSString *Watch(Display *d, void (^trigger)(void), NSRect icon, NSRect tile, BOOL *flew)
{
  NSSet *base = Viewable(d);
  NSMutableDictionary *windows = [NSMutableDictionary dictionary];
  NSDate *deadline;
  NSString *best = @"no new window shows";
  NSNumber *key;
  NSEnumerator *e;
  XImage *after;

  *flew = NO;
  trigger();
  deadline = [NSDate dateWithTimeIntervalSinceNow: 4.0];
  while ([deadline timeIntervalSinceNow] > 0)
    {
      NSMutableSet *now = [NSMutableSet setWithSet: Viewable(d)];
      NSEnumerator *f;

      [now minusSet: base];
      f = [now objectEnumerator];
      while ((key = [f nextObject]) != nil)
        {
          NSRect r = Shown(d, [key unsignedLongValue]);
          Seen *seen = [windows objectForKey: key];

          if (seen == nil)
            {
              seen = [[Seen new] autorelease];
              [windows setObject: seen forKey: key];
            }
          if (NSIsEmptyRect(r)
              || ([seen->places count] > 0
                  && NSEqualRects(r, [[seen->places lastObject] rectValue])))
            {
              continue;
            }
          [seen->places addObject: [NSValue valueWithRect: r]];
          /* Once on its way, the screen is grabbed where the window
           * stands, a few times, to see that it shows a picture there:
           * every other place, as a loaded machine shows a flight in as
           * few as eight places, and the picture may lag the first moves
           * (18 pixels of it in the two grabs of every third place, Arch
           * at 4c759733). */
          if ([seen->places count] % 2 == 0 && seen->count < 5)
            {
              XImage *image = GrabScreen(d);

              if (image != NULL && NSEqualRects(r, Shown(d, [key unsignedLongValue])))
                {
                  seen->grabs[seen->count] = image;
                  NSUInteger p, n = [seen->places count];

                  seen->grabbed[seen->count] = r;
                  seen->around[seen->count] = r;
                  for (p = n > 4 ? n - 4 : 0; p < n; p++)
                    {
                      seen->around[seen->count] =
                        NSUnionRect(seen->around[seen->count],
                                    [[seen->places objectAtIndex: p] rectValue]);
                    }
                  seen->count++;
                }
              else if (image != NULL)
                {
                  XDestroyImage(image);
                }
            }
        }
      [NSThread sleepForTimeInterval: 0.003];
    }
  after = GrabScreen(d);
  e = [windows keyEnumerator];
  while ((key = [e nextObject]) != nil)
    {
      Seen *seen = [windows objectForKey: key];
      NSRect first, last;
      int drawn = 0, g;
      NSRect where = NSZeroRect;
      BOOL ok;

      if ([seen->places count] == 0)
        {
          continue;
        }
      first = [[seen->places objectAtIndex: 0] rectValue];
      last = [[seen->places lastObject] rectValue];
      for (g = 0; g < seen->count && after != NULL; g++)
        {
          /* The screen may show a window that moves a frame behind. */
          int n = Changes(seen->grabs[g], after, seen->around[g]);

          if (n > drawn)
            {
              drawn = n;
              where = seen->grabbed[g];
            }
        }
      /* Begins on the icon: within an icon's width, or a sixth of the way
       * to the Trash, as on a busy machine the first place seen can be a few
       * frames into the flight (29 and 43 pixels on from a 16 pixel icon, of
       * over 500, on Arch at 6d58128d and Debian at 0de4963c; 56 of 441 for
       * the old application's Desktop icon on Arch at 1eeb6a2a).  Takes
       * several places, shows a picture on its way (a tenth of its
       * rectangle at least) and ends on the Trash tile. */
      ok = [seen->places count] >= 3
           && Distance(first, icon) <= MAX(NSWidth(icon), Distance(icon, tile) / 6)
           && Distance(last, tile) <= NSWidth(tile)
           && drawn > 0 && drawn * 10 >= NSWidth(where) * NSHeight(where);
      if (ok || !*flew)
        {
          best = [NSString stringWithFormat:
                             @"%lu places, from %s to %s, %d pixels drawn in %s; icon %s, tile %s",
                           (unsigned long)[seen->places count],
                           [NSStringFromRect(first) UTF8String],
                           [NSStringFromRect(last) UTF8String], drawn,
                           [NSStringFromRect(where) UTF8String],
                           [NSStringFromRect(icon) UTF8String],
                           [NSStringFromRect(tile) UTF8String]];
        }
      *flew = *flew || ok;
    }
  if (after != NULL)
    {
      XDestroyImage(after);
    }
  return best;
}

static NSRect TopLeft(NSRect r, int sh)
{
  return NSMakeRect(NSMinX(r), sh - NSMaxY(r), NSWidth(r), NSHeight(r));
}

static NSDictionary *DesktopItem(WTPClient *c, NSString *name, NSNumber **window)
{
  int i;

  for (i = 0; i < 50; i++)
    {
      NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);

      if ([d count] > 0)
        {
          NSDictionary *item;

          *window = [[d objectAtIndex: 0] objectForKey: WTPWindowNumber];
          item = ShItemNamed(c, *window, name);
          if (item != nil)
            {
              return item;
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the icon flies to the Trash")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *trash, *desktop, *line;
    NSNumber *win, *desk = nil;
    NSDictionary *item;
    NSRect tile, icon;
    Display *d;
    int sh, i;
    BOOL flew;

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
    trash = [ShHome() stringByAppendingPathComponent: @".Trash"];
    root = ShFixture(@"trashfly");
    ShWrite([root stringByAppendingPathComponent: @"by-menu.txt"], @"fly\n");
    ShWrite([root stringByAppendingPathComponent: @"by-key.txt"], @"fly\n");
    ShWrite([root stringByAppendingPathComponent: @"in-list.txt"], @"fly\n");
    ShWrite([root stringByAppendingPathComponent: @"in-column.txt"], @"fly\n");
    [client.app openFolder: root newBrowser: NO];
    win = [ShViewerFor(client, root, 20.0) objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer of the folder opens")
    [client waitUntilIdle: 20.0];
    for (i = 0; i < 50 && ShItemNamed(client, win, @"by-key.txt") == nil; i++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    ShX(@"mousemove 5 5");
    [NSThread sleepForTimeInterval: 1.0];
    tile = TopLeft(NSRectFromString([ShTileNamed(client, @"Trash") objectForKey: WTPTileFrame]),
                   sh);

    /* File > Move to Trash in a folder window. */
    item = ShItemNamed(client, win, @"by-menu.txt");
    icon = TopLeft(NSRectFromString([item objectForKey: WTPItemIconFrame]), sh);
    [client.app selectItems: [NSArray arrayWithObject: @"by-menu.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    line = Watch(d, ^{ [client.app performMenuItem: @"File > Move to Trash"]; }, icon, tile,
                 &flew);
    PASS(flew, "S-OPS-409 Move to Trash from the menu flies the icon to the Trash (%s)",
         WTPStr(line))
    [client waitUntilIdle: 30.0];

    /* Command-Backspace typed in the folder window. */
    item = ShItemNamed(client, win, @"by-key.txt");
    icon = TopLeft(NSRectFromString([item objectForKey: WTPItemIconFrame]), sh);
    [client.app selectItems: [NSArray arrayWithObject: @"by-key.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    line = Watch(d, ^{ ShX(@"key alt+BackSpace"); }, icon, tile, &flew);
    PASS(flew, "S-OPS-409 Command-Backspace flies the icon to the Trash (%s)", WTPStr(line))
    [client waitUntilIdle: 30.0];
    PASS([fm fileExistsAtPath: [trash stringByAppendingPathComponent: @"by-key.txt"]],
         "the typed item is in the Trash")
    /* The same from a list and from columns: the small icon of the row
     * or cell flies. */
    {
      NSArray *types = [NSArray arrayWithObjects: WTPViewTypeList, WTPViewTypeColumn, nil];
      NSArray *files = [NSArray arrayWithObjects: @"in-list.txt", @"in-column.txt", nil];
      NSUInteger t;

      for (t = 0; t < [types count]; t++)
        {
          NSString *file = [files objectAtIndex: t];

          [client.app setViewType: [types objectAtIndex: t] ofWindow: win];
          [client waitUntilIdle: 20.0];
          for (i = 0; i < 50 && ShItemNamed(client, win, file) == nil; i++)
            {
              [NSThread sleepForTimeInterval: 0.2];
            }
          item = ShItemNamed(client, win, file);
          icon = TopLeft(NSRectFromString([item objectForKey: WTPItemIconFrame]), sh);
          if (NSIsEmptyRect(icon))
            {
              icon = TopLeft(NSRectFromString([item objectForKey: WTPItemFrame]), sh);
            }
          [client.app selectItems: [NSArray arrayWithObject: file] inWindow: win];
          [client waitUntilIdle: 20.0];
          line = Watch(d, ^{ [client.app performMenuItem: @"File > Move to Trash"]; }, icon,
                       tile, &flew);
          /* The old application starts a column view's flight off the
           * screen when a scale factor is set. */
          WTP_PASS_FIXED(flew, "S-OPS-409",
                         "Move to Trash in the %s view flies the icon to the Trash (%s)",
                         WTPStr([types objectAtIndex: t]), WTPStr(line));
          [client waitUntilIdle: 30.0];
        }
    }
    ShCloseViewersUnder(client, root);
    [client waitUntilIdle: 20.0];

    /* File > Move to Trash on the Desktop. */
    desktop = [[ShHome() stringByAppendingPathComponent: @"Desktop"]
                stringByAppendingPathComponent: @"from-desk.txt"];
    ShWrite(desktop, @"fly\n");
    item = DesktopItem(client, @"from-desk.txt", &desk);
    PASS(item != nil, "the file shows on the Desktop")
    if (item != nil)
      {
        icon = TopLeft(NSRectFromString([item objectForKey: WTPItemIconFrame]), sh);
        [client.app selectItems: [NSArray arrayWithObject: @"from-desk.txt"] inWindow: desk];
        [client waitUntilIdle: 20.0];
        line = Watch(d, ^{ [client.app performMenuItem: @"File > Move to Trash"]; }, icon, tile,
                     &flew);
        PASS(flew, "S-OPS-409 Move to Trash on the Desktop flies the icon to the Trash (%s)",
             WTPStr(line))
        [client waitUntilIdle: 30.0];
      }

    XCloseDisplay(d);
    [fm removeItemAtPath: desktop error: NULL];
    [fm removeItemAtPath: root error: NULL];
  END_SET("the icon flies to the Trash")

  [pool release];
  return 0;
}
