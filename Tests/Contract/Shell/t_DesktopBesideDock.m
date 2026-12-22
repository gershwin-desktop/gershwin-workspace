/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopBesideDock.m - the Dock's window is larger than its bar, to
 * leave room for magnification; beside the bar that window is not there for
 * the user, so a file dropped there lands on the desktop and a press there
 * reaches the desktop (S-DOCK-005).  Real X events, sent with
 * xdotool, one chain per gesture. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

static BOOL Exists(NSString *path)
{
  return [[NSFileManager defaultManager] fileExistsAtPath: path];
}

static BOOL WaitExists(NSString *path, BOOL wanted)
{
  int i;

  for (i = 0; i < 50 && Exists(path) != wanted; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return Exists(path) == wanted;
}

static NSNumber *DesktopNumber(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);

  return [d count] > 0 ? [[d objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
}

static NSArray *DesktopSelection(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);
  NSArray *paths = [d count] > 0
      ? [[d objectAtIndex: 0] objectForKey: WTPWindowSelectedPaths] : nil;

  return paths != nil ? paths : [NSArray array];
}

static NSDictionary *DesktopItem(WTPClient *c, NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSNumber *dn = DesktopNumber(c);
      NSDictionary *item = dn != nil ? ShItemNamed(c, dn, name) : nil;

      if (item != nil)
        {
          return item;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* The point the report names, 120 points up from the bottom at the right,
 * beside every tile: within the Dock's window where that window reaches
 * so far.  inWindow tells whether it does. */
static BOOL BesideBar(WTPClient *c, NSPoint *point, BOOL *inWindow)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDock);
  NSArray *tiles = ShTiles(c);
  NSRect bar = NSZeroRect;
  NSUInteger i;
  NSPoint p = NSMakePoint(700, 120);

  for (i = 0; i < [tiles count]; i++)
    {
      NSRect r = NSRectFromString([[tiles objectAtIndex: i] objectForKey: WTPTileFrame]);

      bar = NSIsEmptyRect(bar) ? r : NSUnionRect(bar, r);
    }
  *point = p;
  *inWindow = [d count] > 0
      && NSPointInRect(p, NSRectFromString([[d objectAtIndex: 0] objectForKey: WTPWindowFrame]));
  return !NSPointInRect(p, NSInsetRect(bar, -10, -10));
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the desktop beside the Dock's bar")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *source = [ShHome() stringByAppendingPathComponent: @"bd-source"];
    NSString *file = [source stringByAppendingPathComponent: @"bd-moved.txt"];
    NSString *desk = [ShHome() stringByAppendingPathComponent: @"Desktop"];
    NSString *picked = [desk stringByAppendingPathComponent: @"bd-picked.txt"];
    NSString *geometry;
    NSDictionary *viewer, *item;
    NSPoint beside;
    BOOL inWindow;
    NSRect icon;
    int height, x1, y1, x2, y2, i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([geometry length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    [fm createDirectoryAtPath: source withIntermediateDirectories: YES attributes: nil
                        error: NULL];
    ShWrite(file, @"moved\n");
    ShWrite(picked, @"picked\n");
    [client waitUntilIdle: 20.0];
    ShX(@"mousemove 400 300");
    [NSThread sleepForTimeInterval: 0.8];
    PASS(DesktopItem(client, @"bd-picked.txt", 20.0) != nil, "the desktop shows the fixture")
    PASS(BesideBar(client, &beside, &inWindow), "the point is beside the Dock's bar (%s, %s)",
         WTPStr(NSStringFromPoint(beside)),
         inWindow ? "in the Dock's window" : "beside the Dock's window")

    /* A press there reaches the desktop: it clears the desktop's selection. */
    icon = NSRectFromString([DesktopItem(client, @"bd-picked.txt", 5.0)
                                objectForKey: WTPItemIconFrame]);
    ShX([NSString stringWithFormat: @"mousemove %d %d sleep 0.4 click 1",
                                    (int)NSMidX(icon), height - (int)NSMidY(icon)]);
    [NSThread sleepForTimeInterval: 0.8];
    [client waitUntilIdle: 10.0];
    PASS([DesktopSelection(client) isEqual: [NSArray arrayWithObject: picked]],
         "a click on a desktop icon selects it (%s)", WTPStr(DesktopSelection(client)))
    ShX([NSString stringWithFormat: @"mousemove %d %d sleep 0.4 click 1",
                                    (int)beside.x, height - (int)beside.y]);
    [NSThread sleepForTimeInterval: 0.8];
    [client waitUntilIdle: 10.0];
    PASS([DesktopSelection(client) count] == 0,
         "S-DOCK-005 a click beside the Dock's bar reaches the desktop and clears its "
         "selection (%s)", WTPStr(DesktopSelection(client)))
    ShX(@"mousemove 400 300");
    [NSThread sleepForTimeInterval: 0.8];

    /* A file dragged there from a folder window is moved onto the desktop. */
    [client.app openFolder: source newBrowser: NO];
    viewer = ShViewerFor(client, source, 10.0);
    PASS(viewer != nil, "a folder window opened")
    if (viewer == nil)
      {
        SKIP("without a folder window there is nothing to drag from")
      }
    [client.app setFrame: NSStringFromRect(NSMakeRect(20, 300, 300, 240))
                ofWindow: [viewer objectForKey: WTPWindowNumber]];
    [client waitUntilIdle: 10.0];
    [NSThread sleepForTimeInterval: 0.5];
    item = ShItemNamed(client, [viewer objectForKey: WTPWindowNumber], @"bd-moved.txt");
    PASS(item != nil, "the folder window shows the file")
    icon = NSRectFromString([item objectForKey: WTPItemIconFrame]);
    x1 = (int)NSMidX(icon);
    y1 = height - (int)NSMidY(icon);
    x2 = (int)beside.x;
    y2 = height - (int)beside.y;
    {
      NSMutableString *chain = [NSMutableString stringWithFormat:
          @"mousemove %d %d sleep 0.4 mousedown 1 sleep 0.2", x1, y1];

      for (i = 1; i <= 16; i++)
        {
          [chain appendFormat: @" mousemove %d %d sleep 0.06",
                 x1 + (x2 - x1) * i / 16, y1 + (y2 - y1) * i / 16];
        }
      [chain appendString: @" sleep 0.8 mouseup 1 sleep 0.6 mousemove 400 300"];
      ShX(chain);
    }
    [NSThread sleepForTimeInterval: 0.8];
    [client waitUntilIdle: 10.0];
    PASS(WaitExists([desk stringByAppendingPathComponent: @"bd-moved.txt"], YES)
             && WaitExists(file, NO),
         "S-DOCK-005 a file dropped beside the Dock's bar is moved onto the desktop")
    PASS(DesktopItem(client, @"bd-moved.txt", 10.0) != nil, "and the desktop shows it")

    ShCloseViewersUnder(client, source);
    [fm removeItemAtPath: source error: NULL];
    [fm removeItemAtPath: picked error: NULL];
    [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"bd-moved.txt"] error: NULL];
    [client waitUntilIdle: 10.0];
  END_SET("the desktop beside the Dock's bar")

  [pool release];
  return 0;
}
