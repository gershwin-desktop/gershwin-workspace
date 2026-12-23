/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledShell.m - the desktop and the Dock at a scale factor of 1.5
 * (the suite's AppArguments start the application with it).  Window frames
 * are device pixels and only the windows' contents are points, so the
 * desktop window covers the screen exactly and the Dock's window stands at
 * the screen's edge with every tile in it, at the left, the right and the
 * bottom, at rest and magnified.  Judged from the X server: the geometry
 * xwininfo reports and the window types xprop reports, against the screen
 * xdotool reports, and the tiles the application says it draws. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

/* The suite's scale and the menu bar's height in points. */
static const double Scale = 1.5;
static const double MenuBar = 22;

static int ScreenWidth, ScreenHeight;

/* Runs an X tool with the session's display. */
static NSString *XTool(NSString *command)
{
  return ShSh([NSString stringWithFormat: @"DISPLAY=%@ %@", ShDisplay(), command], NULL);
}

/* The line xwininfo lists for the window named name, among all windows or
 * only the root's own children; nil when there is none. */
static NSString *XLineNamed(NSString *name, BOOL topLevelOnly)
{
  NSString *out = XTool(topLevelOnly ? @"xwininfo -root -children" : @"xwininfo -root -tree");
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSString *marker = [NSString stringWithFormat: @"\"%@\": (", name];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      if ([[lines objectAtIndex: i] rangeOfString: marker].location != NSNotFound)
        {
          return [[lines objectAtIndex: i]
              stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
        }
    }
  return nil;
}

/* The id and the geometry on the screen (Y up, from the bottom) of the
 * window named name; empty when there is none. */
static NSRect XWindowNamed(NSString *name, NSString **windowId)
{
  NSMutableArray *words = [NSMutableArray arrayWithArray:
      [XLineNamed(name, NO) componentsSeparatedByString: @" "]];
  int w, h, x, y, ax, ay;
  NSUInteger j;

  [words removeObject: @""];
  /* The size, then the place in its parent, then on the screen. */
  for (j = 1; j < [words count]; j++)
    {
      if (sscanf([[words objectAtIndex: j - 1] UTF8String], "%dx%d+%d+%d", &w, &h, &x, &y) == 4
          && sscanf([[words objectAtIndex: j] UTF8String], "+%d+%d", &ax, &ay) == 2)
        {
          if (windowId != NULL)
            {
              *windowId = [words objectAtIndex: 0];
            }
          return NSMakeRect(ax, ScreenHeight - ay - h, w, h);
        }
    }
  return NSZeroRect;
}

/* A window the window manager framed, which draws a border or a shadow
 * round it, is a child of its frame and not of the root. */
static BOOL XUnframed(NSString *name)
{
  return XLineNamed(name, YES) != nil;
}

static NSString *XProperty(NSString *windowId, NSString *property)
{
  return XTool([NSString stringWithFormat: @"xprop -id %@ %@", windowId, property]);
}

/* The twelve values of the Dock's partial strut, none when it has none. */
static NSArray *Strut(NSString *windowId)
{
  NSString *out = XProperty(windowId, @"_NET_WM_STRUT_PARTIAL");
  NSRange eq = [out rangeOfString: @"="];
  NSMutableArray *values = [NSMutableArray array];
  NSArray *parts;
  NSUInteger i;

  if (eq.location == NSNotFound)
    {
      return values;
    }
  parts = [[out substringFromIndex: NSMaxRange(eq)] componentsSeparatedByString: @","];
  for (i = 0; i < [parts count]; i++)
    {
      [values addObject: [NSNumber numberWithInt: [[parts objectAtIndex: i] intValue]]];
    }
  return values;
}

static NSArray *TileFrames(WTPClient *c)
{
  NSArray *tiles = ShTiles(c);
  NSMutableArray *frames = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      [frames addObject: [NSValue valueWithRect:
                NSRectFromString([[tiles objectAtIndex: i] objectForKey: WTPTileFrame])]];
    }
  return frames;
}

static NSRect UnionOf(NSArray *frames)
{
  NSRect all = NSZeroRect;
  NSUInteger i;

  for (i = 0; i < [frames count]; i++)
    {
      NSRect r = [[frames objectAtIndex: i] rectValue];

      all = NSIsEmptyRect(all) ? r : NSUnionRect(all, r);
    }
  return all;
}

/* Whether every frame lies inside rect, a pixel of rounding allowed. */
static BOOL AllInside(NSArray *frames, NSRect rect)
{
  NSRect loose = NSInsetRect(rect, -1, -1);
  NSUInteger i;

  for (i = 0; i < [frames count]; i++)
    {
      if (!NSContainsRect(loose, [[frames objectAtIndex: i] rectValue]))
        {
          return NO;
        }
    }
  return [frames count] > 0;
}

/* 0 left, 1 right, 2 bottom: whether the Dock's window stands at that
 * edge, slack pixels allowed. */
static BOOL AtEdge(NSRect window, int edge, double slack)
{
  switch (edge)
    {
      case 0: return fabs(NSMinX(window)) <= slack;
      case 1: return fabs(NSMaxX(window) - ScreenWidth) <= slack;
      default: return fabs(NSMinY(window)) <= slack;
    }
}

/* Until the Dock lies along edge, nearly at it; the exact place is
 * checked on its own. */
static BOOL WaitForEdge(int edge, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSRect dock = XWindowNamed(@"Dock", NULL);

      if (!NSIsEmptyRect(dock) && AtEdge(dock, edge, 2)
          && (edge == 2 ? NSWidth(dock) > NSHeight(dock) : NSHeight(dock) > NSWidth(dock)))
        {
          [NSThread sleepForTimeInterval: 0.5];
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Puts the Dock at edge the way the Dock's preferences do: they write the
 * setting and tell nobody.  The old application reads its defaults again
 * only about every half minute. */
static BOOL MoveDockTo(int edge)
{
  ShSh([NSString stringWithFormat: @"defaults write org.gnustep.Workspace dockposition %d",
                                   edge], NULL);
  return WaitForEdge(edge, 75.0);
}

static void CheckDock(WTPClient *c, int edge)
{
  NSString *names[] = { @"left", @"right", @"bottom" };
  const char *name = [names[edge] UTF8String];
  NSString *dockId = nil;
  NSRect screen = NSMakeRect(0, 0, ScreenWidth, ScreenHeight);
  NSRect dock = XWindowNamed(@"Dock", &dockId);
  NSArray *strut = dockId != nil ? Strut(dockId) : nil;
  NSArray *tiles = TileFrames(c);
  NSRect bar = UnionOf(tiles);
  double reserved = 0, thickness;
  NSPoint middle;

  PASS(XUnframed(@"Dock"), "%s: the window manager frames the Dock's window with nothing",
       name)
  WTP_PASS_FIXED(!NSIsEmptyRect(dock) && AtEdge(dock, edge, 0) && NSContainsRect(screen, dock),
                 "Q-B-0199", "%s: the Dock's window is on the screen at its edge (%s)", name,
                 WTPStr(NSStringFromRect(dock)));
  if ([strut count] == 12)
    {
      reserved = [[strut objectAtIndex: edge == 0 ? 0 : (edge == 1 ? 1 : 3)] doubleValue];
    }
  thickness = edge == 2 ? NSHeight(bar) : NSWidth(bar);
  PASS(reserved > 0 && fabs(reserved - thickness) <= 1,
       "%s: the strut reserves the bar's own thickness in device pixels (%g for %g)",
       name, reserved, thickness)
  PASS(fabs(thickness - 64 * Scale) <= 1,
       "%s: a tile at rest is 64 points, %g pixels at %g (%g)", name, 64 * Scale, Scale,
       thickness)
  PASS(AllInside(tiles, dock) && AllInside(tiles, screen),
       "%s: every tile is whole on the screen and inside the Dock's window (%s in %s)",
       name, WTPStr(NSStringFromRect(bar)), WTPStr(NSStringFromRect(dock)))
  PASS(edge == 0   ? NSMinX(bar) <= 1
       : edge == 1 ? NSMaxX(bar) >= ScreenWidth - 1
                   : NSMinY(bar) <= 1,
       "%s: the tiles stand on the screen edge (%s)", name, WTPStr(NSStringFromRect(bar)))
  if (edge != 2)
    {
      PASS(NSMaxY(bar) <= ScreenHeight - MenuBar * Scale + 1,
           "%s: the bar stays below the menu bar (%s)", name, WTPStr(NSStringFromRect(bar)))
    }

  /* Magnified about its middle tile, the bar keeps on the screen, inside its
   * window and, at the sides, below the menu bar. */
  middle = NSMakePoint(NSMidX(bar), NSMidY(bar));
  ShX([NSString stringWithFormat: @"mousemove %d %d", (int)middle.x,
                                  ScreenHeight - (int)middle.y]);
  [NSThread sleepForTimeInterval: 1.5];
  tiles = TileFrames(c);
  bar = UnionOf(tiles);
  PASS(AllInside(tiles, dock) && AllInside(tiles, screen),
       "%s: magnified, every tile stays on the screen and in the window (%s in %s)",
       name, WTPStr(NSStringFromRect(bar)), WTPStr(NSStringFromRect(dock)))
  if (edge != 2)
    {
      PASS(NSMaxY(bar) <= ScreenHeight - MenuBar * Scale + 1,
           "%s: magnified, the bar stays below the menu bar (%s)", name,
           WTPStr(NSStringFromRect(bar)))
    }
  ShX(@"mousemove 400 300");
  [NSThread sleepForTimeInterval: 1.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the desktop and the Dock at a scale of 1.5")
    NSString *geometry, *desktopId = nil, *dockId = nil;
    NSArray *parts;
    NSRect desktop;
    BOOL moved;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    parts = [geometry componentsSeparatedByString: @" "];
    if ([parts count] != 2)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    ScreenWidth = [[parts objectAtIndex: 0] intValue];
    ScreenHeight = [[parts objectAtIndex: 1] intValue];
    [client waitUntilIdle: 20.0];
    ShX(@"mousemove 400 300");
    [NSThread sleepForTimeInterval: 1.0];

    desktop = XWindowNamed(@"Desktop", &desktopId);
    PASS(NSEqualRects(desktop, NSMakeRect(0, 0, ScreenWidth, ScreenHeight)),
         "the desktop window covers exactly the screen (%s on %dx%d)",
         WTPStr(NSStringFromRect(desktop)), ScreenWidth, ScreenHeight)
    PASS(desktopId != nil
         && [XProperty(desktopId, @"_NET_WM_WINDOW_TYPE")
                rangeOfString: @"_NET_WM_WINDOW_TYPE_DESKTOP"].location != NSNotFound,
         "the desktop window is of the desktop type")
    PASS(XUnframed(@"Desktop"), "the window manager frames the desktop window with nothing")
    XWindowNamed(@"Dock", &dockId);
    PASS(dockId != nil
         && [XProperty(dockId, @"_NET_WM_WINDOW_TYPE")
                rangeOfString: @"_NET_WM_WINDOW_TYPE_DOCK"].location != NSNotFound,
         "the Dock's window is of the dock type")

    /* From the edge it starts at, round the other two and back. */
    {
      NSRect dock = XWindowNamed(@"Dock", NULL);
      int start = NSWidth(dock) > NSHeight(dock) ? 2 : (NSMinX(dock) < 2 ? 0 : 1);
      int step;

      PASS(WaitForEdge(start, 5.0), "the Dock stands at an edge (%s)",
           WTPStr(NSStringFromRect(dock)))
      CheckDock(client, start);
      for (step = 1, moved = YES; step <= 3 && moved; step++)
        {
          int next = (start + step) % 3;

          moved = MoveDockTo(next);
          PASS(moved, "a changed setting puts the Dock at edge %d (%s)", next,
               WTPStr(NSStringFromRect(XWindowNamed(@"Dock", NULL))))
          if (moved && next != start)
            {
              CheckDock(client, next);
            }
        }
    }
  END_SET("the desktop and the Dock at a scale of 1.5")

  [pool release];
  return 0;
}
