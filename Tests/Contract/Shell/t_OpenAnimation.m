/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_OpenAnimation.m - S-PLAT-311: an item that is opened grows and fades
 * from its own icon, however the open was asked for and wherever the icon
 * is shown.  The items are applications whose icon is a square of solid
 * magenta, and in list and columns documents of such an application, so
 * the animation is found on the screen: in each grab, the pixels around
 * the icon that turned magenta since the open began.  Their
 * bounding box is a square that grows about the centre of the icon it
 * started from; a part of it the window cuts off is not square, and is not
 * used.  It grows to about 4.4 times the icon, as on the old application;
 * that size is read from the extent, across or up, that is even about the
 * centre of the icon, where the window cuts the picture off on one side
 * only.  The icon is where the screen showed it before the open, so the
 * test also holds where the protocol names no icon rectangle (the old
 * application's list).  Tried in an icon view by a double click, by
 * File > Open, by Command-Down and by File > Open With, with two items
 * selected, with a label that wraps, in a window that was moved and one
 * partly off the screen, in a scrolled window, in the list and column views
 * and on the Desktop.  The
 * Scale suite runs the same test with a scale factor set. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "AppImageFixture.h"

static int IgnoreErrors(Display *d, XErrorEvent *e)
{
  return 0;
}

static Display *X;
static int SW, SH;
/* The Dock's tiles, and half a tile's height around them (top left
 * origin): a launch bounces a magenta tile there, on a busy machine while
 * the picture still grows.  Earlier tests of a suite may leave the Dock on
 * any side of the screen, so what lies there is left out of every box
 * rather than cut off below a line. */
static NSRect DockZone;
/* DockZone in the coordinates of the grab being scanned. */
static int SkipX0, SkipY0, SkipX1 = -1, SkipY1 = -1;

static void SkipDockIn(NSRect grabbed)
{
  NSRect z = NSOffsetRect(DockZone, -NSMinX(grabbed), -NSMinY(grabbed));

  SkipX0 = (int)floor(NSMinX(z));
  SkipY0 = (int)floor(NSMinY(z));
  SkipX1 = (int)ceil(NSMaxX(z));
  SkipY1 = (int)ceil(NSMaxY(z));
}

static BOOL MagentaAbove(unsigned long p, int least)
{
  int r = (p >> 16) & 0xff, g = (p >> 8) & 0xff, b = p & 0xff;

  return r - g > least && b - g > least;
}

static BOOL Magenta(unsigned long p)
{
  return MagentaAbove(p, 25);
}

/* Faded to a tenth of its strength, as the animation is near its end. */
static BOOL FaintMagenta(unsigned long p)
{
  return MagentaAbove(p, 10);
}

static XImage *Grab(void)
{
  return XGetImage(X, DefaultRootWindow(X), 0, 0, SW, SH, AllPlanes, ZPixmap);
}

/* The part r (top left origin) of the screen. */
static XImage *GrabArea(NSRect r)
{
  if (NSIsEmptyRect(r))
    {
      return NULL;
    }
  return XGetImage(X, DefaultRootWindow(X), (int)NSMinX(r), (int)NSMinY(r),
                   (unsigned)NSWidth(r), (unsigned)NSHeight(r), AllPlanes, ZPixmap);
}

/* The pixel at x, y; read straight from the image where it is plain 32-bit
 * words, as XGetPixel is slow enough over the wide area to let the few
 * frames of a fast animation go by unseen on a loaded CI machine. */
static inline unsigned long Pixel(XImage *img, int x, int y)
{
  if (img->bits_per_pixel == 32 && img->byte_order == LSBFirst
      && (*(const unsigned short *)"\1\0") == 1)
    {
      return ((const unsigned int *)(img->data + y * img->bytes_per_line))[x] & 0xffffff;
    }
  return XGetPixel(img, x, y);
}

/* Bounding box (top left origin) of the pixels of img inside r that are
 * magenta, and when base is given, were not so in base. */
static NSRect MagentaBoxOf(XImage *base, XImage *img, NSRect r, BOOL (*magenta)(unsigned long))
{
  int x, y, x0 = 100000, y0 = 100000, x1 = -1, y1 = -1;
  int xa = MAX(0, (int)NSMinX(r)), ya = MAX(0, (int)NSMinY(r));
  int xb = MIN(img->width, (int)ceil(NSMaxX(r))), yb = MIN(img->height, (int)ceil(NSMaxY(r)));

  for (y = ya; y < yb; y++)
    {
      for (x = xa; x < xb; x++)
        {
          unsigned long p;

          if (x >= SkipX0 && x < SkipX1 && y >= SkipY0 && y < SkipY1)
            {
              continue;
            }
          p = Pixel(img, x, y);
          if (magenta(p) && (base == NULL || p != Pixel(base, x, y)))
            {
              x0 = MIN(x0, x);
              y0 = MIN(y0, y);
              x1 = MAX(x1, x);
              y1 = MAX(y1, y);
            }
        }
    }
  if (x1 < 0)
    {
      return NSZeroRect;
    }
  return NSMakeRect(x0, y0, x1 - x0 + 1, y1 - y0 + 1);
}

static NSRect MagentaBox(XImage *base, XImage *img, NSRect r)
{
  return MagentaBoxOf(base, img, r, Magenta);
}

static NSRect TopLeft(NSRect r)
{
  return NSMakeRect(NSMinX(r), SH - NSMaxY(r), NSWidth(r), NSHeight(r));
}

/* The icon of an item as the screen shows it (top left origin): the
 * magenta inside the rectangle the protocol gives for its icon, or for the
 * whole item where it names no icon. */
static NSRect ShownIcon(NSDictionary *item)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemIconFrame]);
  XImage *img;
  NSRect box;

  if (NSIsEmptyRect(r))
    {
      r = NSRectFromString([item objectForKey: WTPItemFrame]);
    }
  SkipDockIn(NSMakeRect(0, 0, SW, SH));
  if (NSIsEmptyRect(r) || (img = Grab()) == NULL)
    {
      return NSZeroRect;
    }
  box = MagentaBox(NULL, img, NSInsetRect(TopLeft(r), -1, -1));
  XDestroyImage(img);
  return box;
}

/* How far the picture grew, against the icon, in the last Watch of one
 * icon: 0 where nothing was seen. */
static CGFloat Growth;

/* The old application grows the picture to about 4.4 times the icon.
 * Kept busy by the launch it starts, it may stop drawing before that (on
 * a loaded CI machine it was seen to stop at 2.75 times): there the size
 * dashes.  The last frames are faint and quick, and a busy machine may
 * grab none of them, so 3.5 times is enough: twice, the size before, is
 * well short of it. */
#define GROWN(what) \
  do \
    { \
      WTP_PASS_FIXED(Growth >= 3.5 && Growth <= 4.8, "S-PLAT-311", "%s the picture grows" \
                     " to about 4.4 times the icon (%.2f)", what, (double)Growth); \
      Growth = 0; \
    } \
  while (0)

/* Opens with trigger and watches each icon (top left origin): whether a
 * square grew about its centre, and none about another; what was seen in
 * *why.  With one icon, also how far it grew, in Growth. */
static NSArray *Watch(NSArray *icons, void (^trigger)(void), NSString **why)
{
  NSUInteger n = [icons count], k;
  NSMutableArray *squares = [NSMutableArray array];
  NSMutableArray *ok = [NSMutableArray array];
  NSMutableString *line = [NSMutableString string];
  XImage *base;
  NSDate *start;
  NSRect areas[8];
  NSRect all = NSZeroRect;
  NSRect wide = NSZeroRect;
  CGFloat reach = 0;

  /* Only what is watched is grabbed, so the frames come quickly enough to
   * see an animation that grows fast. */
  for (k = 0; k < n && k < 8; k++)
    {
      NSRect icon = [[icons objectAtIndex: k] rectValue];

      /* Wide enough for the first frames, narrow enough that the
       * animation of an item next to it does not reach in. */
      areas[k] = NSIntersectionRect(NSInsetRect(icon, -NSWidth(icon), -NSHeight(icon)),
                                    NSMakeRect(0, 0, SW, SH));
      all = NSUnionRect(all, areas[k]);
      [squares addObject: [NSMutableArray array]];
    }
  n = MIN(n, 8);
  /* Room for the picture at its largest, about 4.4 times the icon. */
  if (n == 1)
    {
      NSRect icon = [[icons objectAtIndex: 0] rectValue];

      wide = NSIntersectionRect(NSInsetRect(icon, -2.5 * NSWidth(icon), -2.5 * NSHeight(icon)),
                                NSMakeRect(0, 0, SW, SH));
      all = NSUnionRect(all, wide);
      /* With nothing next to it to keep apart, the squares are looked for
       * there too: the picture grows past the narrow area within a few
       * frames, too few to be sure of one on a busy machine. */
      areas[0] = wide;
    }
  Growth = 0;
  SkipDockIn(all);
  base = GrabArea(all);
  trigger();
  start = [NSDate date];
  /* Long enough for the second of two items where one grows after the
   * other: the old application does so, slowly with a scale factor. */
  while (base != NULL && [start timeIntervalSinceNow] > -4.0)
    {
      XImage *img = GrabArea(all);

      if (img == NULL)
        {
          continue;
        }
      for (k = 0; k < n; k++)
        {
          NSRect icon = [[icons objectAtIndex: k] rectValue];
          NSRect area = areas[k];
          NSRect box;
          NSMutableArray *seen = [squares objectAtIndex: k];

          box = NSOffsetRect(MagentaBox(base, img, NSOffsetRect(area, -NSMinX(all), -NSMinY(all))),
                             NSMinX(all), NSMinY(all));
          /* Grown past the icon on every side, square, and not cut off
           * by the edge of what is watched. */
          if (NSWidth(box) >= NSWidth(icon) + 4 && fabs(NSWidth(box) - NSHeight(box)) <= 1
              && NSMinX(box) > NSMinX(area) && NSMinY(box) > NSMinY(area)
              && NSMaxX(box) < NSMaxX(area) && NSMaxY(box) < NSMaxY(area)
              && ![seen containsObject: [NSValue valueWithRect: box]])
            {
              [seen addObject: [NSValue valueWithRect: box]];
            }
        }
      /* The window may cut the picture off on some sides, and something
       * else may change colour nearby (a preview of the item opened):
       * only an extent even on both sides of the centre of the icon tells
       * the size of the picture.  Faint, as it is near its end. */
      if (n == 1 && !NSIsEmptyRect(wide))
        {
          NSRect icon = [[icons objectAtIndex: 0] rectValue];
          NSRect box = NSOffsetRect(MagentaBoxOf(base, img, NSOffsetRect(wide, -NSMinX(all),
                                                                        -NSMinY(all)),
                                                 FaintMagenta),
                                    NSMinX(all), NSMinY(all));

          if (!NSIsEmptyRect(box) && fabs(NSMidX(box) - NSMidX(icon)) <= 1)
            {
              reach = MAX(reach, NSWidth(box) / 2);
            }
          if (!NSIsEmptyRect(box) && fabs(NSMidY(box) - NSMidY(icon)) <= 1)
            {
              reach = MAX(reach, NSHeight(box) / 2);
            }
        }
      XDestroyImage(img);
    }
  if (n == 1 && NSWidth([[icons objectAtIndex: 0] rectValue]) > 0)
    {
      Growth = 2 * reach / NSWidth([[icons objectAtIndex: 0] rectValue]);
    }
  if (base != NULL)
    {
      XDestroyImage(base);
    }
  for (k = 0; k < n; k++)
    {
      NSRect icon = [[icons objectAtIndex: k] rectValue];
      NSArray *seen = [squares objectAtIndex: k];
      NSUInteger s, off = 0;
      NSRect worst = NSZeroRect;

      for (s = 0; s < [seen count]; s++)
        {
          NSRect box = [[seen objectAtIndex: s] rectValue];

          /* Within two pixels: the centre of the icon may lie on half a
           * one, and at a scale factor a large frame of the picture is
           * rounded a pixel more on one side (1.5 off on Arch at 9d8c9413,
           * for a square 3.4 times the icon).  The squares of an item next
           * to it are an icon's width away. */
          if (fabs(NSMidX(box) - NSMidX(icon)) > 2 || fabs(NSMidY(box) - NSMidY(icon)) > 2)
            {
              off++;
              worst = box;
            }
        }
      /* One square off is forgiven: a grab taken while the window is
       * being drawn has the top of one frame and the bottom of the next,
       * a square a few pixels low (2.5 on the old application on Arch at
       * 6fffa61f).  A picture that grows elsewhere is off in every grab. */
      [ok addObject: [NSNumber numberWithBool: [seen count] > off && off <= 1]];
      [line appendFormat: @"%sicon %s: %lu growing squares", k > 0 ? "; " : "",
            [NSStringFromRect(icon) UTF8String], (unsigned long)[seen count]];
      if (off > 0)
        {
          [line appendFormat: @", %lu off its centre, e.g. %s", (unsigned long)off,
                [NSStringFromRect(worst) UTF8String]];
        }
      if ([seen count] > 0)
        {
          [line appendFormat: @", first %s",
                [NSStringFromRect([[seen objectAtIndex: 0] rectValue]) UTF8String]];
        }
    }
  if (n == 1)
    {
      [line appendFormat: @", grew to %.2f times the icon", (double)Growth];
    }
  *why = line;
  return ok;
}

/* Whether the item grew from its icon; how far in Growth. */
static BOOL WatchOne(NSRect icon, void (^trigger)(void), NSString **why)
{
  return [[Watch([NSArray arrayWithObject: [NSValue valueWithRect: icon]], trigger, why)
            objectAtIndex: 0] boolValue];
}

/* xdotool, without waiting for it: the animation begins on the second
 * click, and on a busy machine xdotool may take longer to exit than the
 * picture takes to grow past what is watched. */
static void XSoon(NSString *args)
{
  ShSpawn([NSArray arrayWithObjects: @"/bin/sh", @"-c",
                   [NSString stringWithFormat: @"DISPLAY=%@ xdotool %@", ShDisplay(), args],
                   nil]);
}

static void DoubleClick(NSRect icon)
{
  XSoon([NSString stringWithFormat: @"mousemove %d %d click --repeat 2 --delay 80 1",
                                    (int)NSMidX(icon), (int)NSMidY(icon)]);
}

/* An application bundle whose icon is solid magenta and whose program
 * only waits a moment.  Each has a program name of its own: one that is
 * still starting is not started again.  With an extension, its documents
 * of that extension have the same icon. */
static void MakeApp(NSString *dir, NSString *name, NSString *extension)
{
  NSString *app = [dir stringByAppendingPathComponent:
                         [name stringByAppendingPathExtension: @"app"]];
  NSString *exe = [[name componentsSeparatedByString: @" "] componentsJoinedByString: @""];
  NSString *program = [app stringByAppendingPathComponent: exe];
  NSString *types = extension == nil
    ? @""
    : [NSString stringWithFormat: @"NSTypes = ( { NSName = %@Document; NSRole = Viewer;"
                                  @" NSIcon = square.png; NSUnixExtensions = ( %@ ); } );",
                                  exe, extension];

  ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
          [NSString stringWithFormat: @"{ NSExecutable = %@; ApplicationName = %@;"
                                      @" NSIcon = square.png; %@ }", exe, exe, types]);
  [AIFSolidPNG(64, 255, 0, 255, 255)
    writeToFile: [app stringByAppendingPathComponent: @"Resources/square.png"]
     atomically: YES];
  ShWrite(program, @"#!/bin/sh\nexec sleep 2\n");
  ShSh([NSString stringWithFormat: @"chmod +x '%@'", program], NULL);
}

static NSDictionary *WaitItem(WTPClient *client, NSNumber *win, NSString *name)
{
  int i;

  for (i = 0; i < 50 && ShItemNamed(client, win, name) == nil; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return ShItemNamed(client, win, name);
}

/* Selects the items, so the selection is as it will be once the open
 * begins (a window may scroll to show it), and answers the first one's
 * icon as shown. */
static NSRect Ready(WTPClient *client, NSNumber *win, NSArray *names)
{
  [client.app selectItems: names inWindow: win];
  [client waitUntilIdle: 20.0];
  ShX(@"mousemove 400 10");
  [NSThread sleepForTimeInterval: 0.6];
  return ShownIcon(WaitItem(client, win, [names objectAtIndex: 0]));
}

static NSString *Bundle(NSString *name)
{
  return [name stringByAppendingPathExtension: @"app"];
}

/* Moves the window titled like the last part of path. */
/* Drags the window of path by its title bar by dx, dy, as a user moves
 * a window, and waits until the application knows where it is. */
static void MoveWindow(WTPClient *client, NSString *path, int dx, int dy)
{
  NSString *before = [ShViewerFor(client, path, 1) objectForKey: WTPWindowFrame];
  NSRect frame = TopLeft(NSRectFromString(before));
  int x = (int)NSMidX(frame), y = (int)NSMinY(frame) + 8, i;

  ShX([NSString stringWithFormat: @"mousemove %d %d mousedown 1", x, y]);
  for (i = 1; i <= 10; i++)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d", x + dx * i / 10, y + dy * i / 10]);
      [NSThread sleepForTimeInterval: 0.05];
    }
  ShX(@"mouseup 1");
  for (i = 0; i < 50; i++)
    {
      NSString *now = [ShViewerFor(client, path, 1) objectForKey: WTPWindowFrame];
      if (![now isEqual: before])
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the open grows from the icon opened")
    NSString *root, *first, *second, *many, *desktop, *why = nil;
    NSString *wrap = @"A square with a long name that wraps";
    NSArray *tiles;
    NSNumber *win, *mwin, *desk;
    NSUInteger t;
    CGFloat bounce = 0;
    NSRect docked = NSZeroRect;
    int i;
    __block NSRect icon;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    X = XOpenDisplay([ShDisplay() UTF8String]);
    if (X == NULL)
      {
        SKIP("the display of the application cannot be opened")
      }
    XSetErrorHandler(IgnoreErrors);
    SW = DisplayWidth(X, DefaultScreen(X));
    SH = DisplayHeight(X, DefaultScreen(X));
    tiles = ShTiles(client);
    for (t = 0; t < [tiles count]; t++)
      {
        NSRect r = TopLeft(NSRectFromString([[tiles objectAtIndex: t]
                                               objectForKey: WTPTileFrame]));

        /* Only tiles on the screen: one off it can report any frame. */
        if (NSContainsRect(NSMakeRect(0, 0, SW, SH), r) && NSHeight(r) < SH / 4)
          {
            docked = NSIsEmptyRect(docked) ? r : NSUnionRect(docked, r);
            bounce = MAX(bounce, NSHeight(r) / 2);
          }
      }
    /* The tile of a program the test starts joins the row at its end, so
     * the zone runs the whole length of the screen's side. */
    if (NSIsEmptyRect(docked))
      {
        DockZone = NSZeroRect;
      }
    else if (SH - NSMaxY(docked) <= MIN(NSMinX(docked), SW - NSMaxX(docked))
             || NSMinY(docked) <= MIN(NSMinX(docked), SW - NSMaxX(docked)))
      {
        /* Along the bottom (or the top) of the screen. */
        DockZone = NSMakeRect(0, NSMinY(docked) - bounce, SW, NSHeight(docked) + 2 * bounce);
      }
    else
      {
        DockZone = NSMakeRect(NSMinX(docked) - bounce, 0, NSWidth(docked) + 2 * bounce, SH);
      }

    /* Documents of an application that gives them its icon, registered
     * first so the application under test knows them when it shows them. */
    MakeApp([ShHome() stringByAppendingPathComponent: @"Applications"], @"SquareDoc", @"sqd");
    ShSh(@"make_services >/dev/null 2>&1", NULL);
    [[NSWorkspace sharedWorkspace] findApplications];
    [[NSWorkspace sharedWorkspace] setBestApp: @"SquareDoc.app" inRole: nil forExtension: @"sqd"];

    /* Few items in each folder, so all show in two rows even with a scale
     * factor, whether a window scrolls to its selection or not. */
    root = ShFixture(@"openanim");
    first = [root stringByAppendingPathComponent: @"icons"];
    for (i = 1; i <= 4; i++)
      {
        MakeApp(first, [NSString stringWithFormat: @"Sq%d", i], nil);
      }
    [client.app openFolder: first newBrowser: NO];
    win = [ShViewerFor(client, first, 20.0) objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer of the folder opens")
    [client waitUntilIdle: 20.0];
    WaitItem(client, win, @"Sq4.app");
    [NSThread sleepForTimeInterval: 1.0];

    /* A double click in an icon view. */
    icon = Ready(client, win, [NSArray arrayWithObject: @"Sq1.app"]);
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 a double click grows the item from its icon (%s)", WTPStr(why))
    GROWN("a double click,");

    /* File > Open, the command Command-O gives. */
    icon = Ready(client, win, [NSArray arrayWithObject: @"Sq2.app"]);
    PASS(WatchOne(icon, ^{ [client.app performMenuItem: @"File > Open"]; }, &why),
         "S-PLAT-311 File > Open grows the selected item from its icon (%s)", WTPStr(why))
    GROWN("File > Open,");

    /* Two items selected: both are opened, each from its own icon. */
    {
      NSArray *names = [NSArray arrayWithObjects: @"Sq3.app", @"Sq4.app", nil];
      NSRect other;
      NSArray *ok;

      icon = Ready(client, win, names);
      other = ShownIcon(WaitItem(client, win, @"Sq4.app"));
      ok = Watch([NSArray arrayWithObjects: [NSValue valueWithRect: icon],
                          [NSValue valueWithRect: other], nil],
                 ^{ DoubleClick(icon); }, &why);
      /* The old application grows only the item clicked. */
      WTP_PASS_FIXED([[ok objectAtIndex: 0] boolValue] && [[ok objectAtIndex: 1] boolValue],
                     "S-PLAT-311", "a double click on one of two selected items grows each"
                     " from its own icon (%s)", WTPStr(why));
    }
    /* The first has long finished starting. */
    icon = Ready(client, win, [NSArray arrayWithObject: @"Sq1.app"]);
    PASS(WatchOne(icon, ^{ XSoon(@"key alt+Down"); }, &why),
         "S-PLAT-311 Command-Down grows the selected item from its icon (%s)", WTPStr(why))
    GROWN("Command-Down,");
    ShCloseViewersUnder(client, root);

    second = [root stringByAppendingPathComponent: @"places"];
    for (i = 6; i <= 7; i++)
      {
        MakeApp(second, [NSString stringWithFormat: @"Sq%d", i], nil);
      }
    MakeApp(second, wrap, nil);
    ShWrite([second stringByAppendingPathComponent: @"Zd8.sqd"], @"8");
    ShWrite([second stringByAppendingPathComponent: @"Zd9.sqd"], @"9");
    [client.app openFolder: second newBrowser: NO];
    win = [ShViewerFor(client, second, 20.0) objectForKey: WTPWindowNumber];
    [client waitUntilIdle: 20.0];
    WaitItem(client, win, Bundle(wrap));
    [NSThread sleepForTimeInterval: 1.0];

    /* A name long enough to wrap leaves the icon where it is. */
    icon = Ready(client, win, [NSArray arrayWithObject: Bundle(wrap)]);
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 an item whose name wraps grows from its icon (%s)", WTPStr(why))
    GROWN("an item whose name wraps,");

    /* File > Open With, the document's own application chosen there. */
    {
      __block NSString *choice = nil;
      NSArray *entries;
      NSUInteger e;

      icon = Ready(client, win, [NSArray arrayWithObject: @"Zd8.sqd"]);
      entries = ShPlain([client.app menuItemsUnder: @"File > Open With"]);
      for (e = 0; e < [entries count] && choice == nil; e++)
        {
          NSString *title = [[entries objectAtIndex: e] objectForKey: WTPMenuTitle];

          if ([title rangeOfString: @"SquareDoc"].location != NSNotFound)
            {
              choice = [@"File > Open With > " stringByAppendingString: title];
            }
        }
      PASS(choice != nil && WatchOne(icon, ^{ [client.app performMenuItem: choice]; }, &why),
           "S-PLAT-311 File > Open With grows the document from its icon (%s)", WTPStr(why))
    }

    /* The window moved since it opened, then partly off the screen. */
    MoveWindow(client, second, 60, 50);
    icon = Ready(client, win, [NSArray arrayWithObject: @"Sq6.app"]);
    /* The window cuts the picture off both across and up, with a scale
     * factor: how far it grows is not seen whole here. */
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 in a window that was moved, the item grows from its icon (%s)", WTPStr(why))
    /* Up as well, so the picture has room above the Dock. */
    MoveWindow(client, second, -210, -40);
    icon = Ready(client, win, [NSArray arrayWithObject: @"Sq7.app"]);
    PASS(NSMinX(icon) > 0 && WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 in a window partly off the screen, the item grows from its icon (%s)",
         WTPStr(why))
    GROWN("in a window partly off the screen,");
    MoveWindow(client, second, 150, -10);

    /* The small icon of a list row and of a column cell. */
    [client.app setViewType: WTPViewTypeList ofWindow: win];
    [client waitUntilIdle: 20.0];
    icon = Ready(client, win, [NSArray arrayWithObject: @"Zd8.sqd"]);
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 in a list the item grows from the icon of its row (%s)", WTPStr(why))
    GROWN("in a list,");
    [client.app setViewType: WTPViewTypeColumn ofWindow: win];
    [client waitUntilIdle: 20.0];
    icon = Ready(client, win, [NSArray arrayWithObject: @"Zd9.sqd"]);
    if (NSIsEmptyRect(icon))
      {
        /* The old application scrolls a narrow window to the preview of
         * the file selected, and the cell is no longer seen: nothing can
         * be double-clicked there. */
        WTP_PASS_FIXED(NO, "Q-A-0213", "in columns the cell selected stays in view, so the"
                       " item can grow from the icon of its cell");
      }
    else
      {
        PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
             "S-PLAT-311 in columns the item grows from the icon of its cell (%s)",
             WTPStr(why))
        GROWN("in columns,");
      }
    [client.app setViewType: WTPViewTypeIcon ofWindow: win];
    ShCloseViewersUnder(client, root);

    /* A window scrolled to its end. */
    many = [root stringByAppendingPathComponent: @"many"];
    for (i = 0; i < 40; i++)
      {
        ShWrite([many stringByAppendingPathComponent:
                        [NSString stringWithFormat: @"f%02d.txt", i]], @"x");
      }
    MakeApp(many, @"zz", nil);
    [client.app openFolder: many newBrowser: NO];
    mwin = [ShViewerFor(client, many, 20.0) objectForKey: WTPWindowNumber];
    [client waitUntilIdle: 20.0];
    WaitItem(client, mwin, @"zz.app");
    /* Its bottom well above the Dock, so the picture of the last row has
     * room to grow below it. */
    {
      NSRect frame = NSRectFromString([ShViewerFor(client, many, 1) objectForKey: WTPWindowFrame]);
      CGFloat cut = MIN(150, NSHeight(frame) / 3);

      frame.origin.y += cut;
      frame.size.height -= cut;
      [client.app setFrame: NSStringFromRect(frame) ofWindow: mwin];
      [client waitUntilIdle: 20.0];
    }
    [client.app scrollWindow: mwin toOffset: @"{0, 10000}"];
    [client waitUntilIdle: 20.0];
    icon = Ready(client, mwin, [NSArray arrayWithObject: @"zz.app"]);
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 in a scrolled window the item grows from its icon (%s)", WTPStr(why))
    GROWN("in a scrolled window,");
    ShCloseViewersUnder(client, root);

    /* The Desktop, whose icon view is flipped. */
    desktop = [[ShHome() stringByAppendingPathComponent: @"Desktop"]
                stringByAppendingPathComponent: @"DeskSquare.app"];
    MakeApp([desktop stringByDeletingLastPathComponent], @"DeskSquare", nil);
    desk = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex: 0]
             objectForKey: WTPWindowNumber];
    WaitItem(client, desk, @"DeskSquare.app");
    icon = Ready(client, desk, [NSArray arrayWithObject: @"DeskSquare.app"]);
    /* The first click on the Desktop, after a folder window had the
     * focus, may only bring it forward. */
    ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)NSMidX(icon),
                                    (int)NSMidY(icon)]);
    [NSThread sleepForTimeInterval: 1.0];
    ShX(@"mousemove 400 10");
    [NSThread sleepForTimeInterval: 0.6];
    PASS(WatchOne(icon, ^{ DoubleClick(icon); }, &why),
         "S-PLAT-311 on the Desktop the item grows from its icon (%s)", WTPStr(why))
    GROWN("on the Desktop,");

    XCloseDisplay(X);
    [[NSFileManager defaultManager] removeItemAtPath: desktop error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
    [[NSFileManager defaultManager]
      removeItemAtPath: [ShHome() stringByAppendingPathComponent: @"Applications/SquareDoc.app"]
                 error: NULL];
  END_SET("the open grows from the icon opened")

  [pool release];
  return 0;
}

