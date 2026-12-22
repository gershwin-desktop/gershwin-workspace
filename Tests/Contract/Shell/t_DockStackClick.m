/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockStackClick.m - a press outside an open Dock stack puts the stack
 * away and goes no further (S-DOCK-047); when it falls on the empty
 * desktop it still clears the desktop's selection, as a press there does
 * with no stack open, and on a folder window it leaves that selection
 * alone (S-DESK-005).  The stack holds the pointer, so only real X events
 * show this: the clicks are sent with xdotool, one chain per gesture. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static NSString *InDesktop(NSString *name)
{
  return [[ShHome() stringByAppendingPathComponent: @"Desktop"]
      stringByAppendingPathComponent: name];
}

static NSNumber *DesktopNumber(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);

  return [d count] > 0 ? [[d objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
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

static NSArray *DesktopSelection(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);
  NSArray *paths = [d count] > 0
      ? [[d objectAtIndex: 0] objectForKey: WTPWindowSelectedPaths] : nil;

  return paths != nil ? paths : [NSArray array];
}

static NSRect TileFrame(WTPClient *c, NSString *name)
{
  return NSRectFromString([ShTileNamed(c, name) objectForKey: WTPTileFrame]);
}

static void Settle(WTPClient *c)
{
  [NSThread sleepForTimeInterval: 0.8];
  [c waitUntilIdle: 10.0];
}

/* A click at the point (bottom left origin, height high), in one chain. */
static void ClickAt(WTPClient *c, NSPoint p, int height)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d sleep 0.4 click 1",
                                  (int)p.x, height - (int)p.y]);
  Settle(c);
}

/* Clicks the folder tile low on the Dock, where it stays under the pointer
 * while it grows. */
static void ClickTile(WTPClient *c, NSString *name, int height)
{
  NSRect tile = TileFrame(c, name);

  ShX([NSString stringWithFormat: @"mousemove %d %d sleep 0.8 click 1",
                                  (int)NSMidX(tile), height - 8]);
  [NSThread sleepForTimeInterval: 1.0];
}

/* The numbers of the windows the protocol lists. */
static NSSet *WindowNumbers(WTPClient *c)
{
  return [NSSet setWithArray: [ShWindows(c) valueForKey: WTPWindowNumber]];
}

/* The window of a stack, or nil when none is on the screen: a window that
 * was not there before the tile was clicked, neither a folder window nor
 * the name label a tile shows under the pointer, which is lower than a row
 * of the stack.  The applications name it differently. */
static NSDictionary *StackWindow(WTPClient *c, NSSet *before)
{
  NSArray *all = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSString *kind = [w objectForKey: WTPWindowKind];

      if (![before containsObject: [w objectForKey: WTPWindowNumber]]
          && ![kind isEqual: WTPKindViewer] && ![kind isEqual: WTPKindDesktop]
          && ![kind isEqual: WTPKindDock]
          && [[w objectForKey: WTPWindowVisible] boolValue]
          && NSHeight(NSRectFromString([w objectForKey: WTPWindowFrame])) > 50)
        {
          return w;
        }
    }
  return nil;
}

/* A point of the desktop clear of its icons, of every window the protocol
 * lists but the desktop, and of avoid. */
static BOOL EmptyDesktopPoint(WTPClient *c, NSRect avoid, NSPoint *point)
{
  NSPoint candidates[] = { {400, 330}, {250, 330}, {550, 330}, {400, 220}, {250, 450},
                           {550, 450}, {150, 250}, {650, 250} };
  NSArray *items = ShItems(c, DesktopNumber(c));
  NSArray *windows = ShWindows(c);
  NSUInteger k, i;

  for (k = 0; k < sizeof(candidates) / sizeof(candidates[0]); k++)
    {
      NSPoint p = candidates[k];
      BOOL clear = !NSPointInRect(p, NSInsetRect(avoid, -10, -10));

      for (i = 0; clear && i < [items count]; i++)
        {
          NSRect r = NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemFrame]);

          clear = !NSPointInRect(p, NSInsetRect(r, -10, -10));
        }
      for (i = 0; clear && i < [windows count]; i++)
        {
          NSDictionary *w = [windows objectAtIndex: i];

          if (![[w objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
            {
              clear = !NSPointInRect(p, NSRectFromString([w objectForKey: WTPWindowFrame]));
            }
        }
      if (clear)
        {
          *point = p;
          return YES;
        }
    }
  return NO;
}

/* Selects the file on the desktop with a click on its icon. */
static BOOL SelectOnDesktop(WTPClient *c, NSString *name, int height)
{
  NSRect icon = NSRectFromString([DesktopItem(c, name, 10.0) objectForKey: WTPItemIconFrame]);

  ClickAt(c, NSMakePoint(NSMidX(icon), NSMidY(icon)), height);
  return [DesktopSelection(c) isEqual: [NSArray arrayWithObject: InDesktop(name)]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("a press that puts a Dock stack away")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *folder = InDesktop(@"sc-stack");
    NSString *picked = InDesktop(@"sc-picked.txt");
    NSString *elsewhere = [ShHome() stringByAppendingPathComponent: @"sc-viewer"];
    NSString *geometry;
    NSSet *before;
    NSDictionary *viewer;
    NSRect stack = NSZeroRect, frame;
    NSPoint empty;
    int height, i;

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
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil
                        error: NULL];
    ShWrite([folder stringByAppendingPathComponent: @"inside.txt"], @"inside\n");
    ShWrite(picked, @"picked\n");
    [fm createDirectoryAtPath: elsewhere withIntermediateDirectories: YES attributes: nil
                        error: NULL];
    [client waitUntilIdle: 20.0];
    ShX(@"mousemove 400 300");
    PASS(DesktopItem(client, @"sc-stack", 20.0) != nil
             && DesktopItem(client, @"sc-picked.txt", 20.0) != nil,
         "the desktop shows the fixtures")

    /* The folder is kept in the Dock by a drag beside the Trash. */
    if (ShTileNamed(client, @"sc-stack") == nil)
      {
        NSRect from = NSRectFromString([DesktopItem(client, @"sc-stack", 10.0)
                                           objectForKey: WTPItemIconFrame]);
        NSRect trash = TileFrame(client, @"Trash");
        int x1 = (int)NSMidX(from), y1 = height - (int)NSMidY(from);
        int x2 = (int)NSMinX(trash) - 6, y2 = height - (int)NSMidY(trash);
        NSMutableString *chain = [NSMutableString stringWithFormat:
            @"mousemove %d %d sleep 0.4 mousedown 1 sleep 0.2", x1, y1];

        for (i = 1; i <= 16; i++)
          {
            [chain appendFormat: @" mousemove %d %d sleep 0.06",
                   i <= 8 ? x1 + (x2 - x1) * i / 8 : x2,
                   i <= 8 ? y1 + (300 - y1) * i / 8 : 300 + (y2 - 300) * (i - 8) / 8];
          }
        [chain appendString: @" sleep 0.6 mouseup 1 sleep 0.6 mousemove 400 300"];
        ShX(chain);
        Settle(client);
        for (i = 0; i < 25 && ShTileNamed(client, @"sc-stack") == nil; i++)
          {
            [NSThread sleepForTimeInterval: 0.2];
          }
      }
    PASS(ShTileNamed(client, @"sc-stack") != nil, "the folder has a tile in the Dock")
    if (ShTileNamed(client, @"sc-stack") == nil)
      {
        SKIP("without a folder tile there is no stack to open")
      }

    /* S-DESK-005: a press on the empty desktop clears its selection with
     * the stack open as it does without. */
    PASS(SelectOnDesktop(client, @"sc-picked.txt", height),
         "a click on a desktop icon selects it (%s)", WTPStr(DesktopSelection(client)))
    before = WindowNumbers(client);
    ClickTile(client, @"sc-stack", height);
    PASS(StackWindow(client, before) != nil,
         "S-DOCK-045 a click on the folder tile opens its stack")
    stack = NSRectFromString([StackWindow(client, before) objectForKey: WTPWindowFrame]);
    PASS(EmptyDesktopPoint(client, stack, &empty), "the desktop has an empty point to click")
    ClickAt(client, empty, height);
    PASS(StackWindow(client, before) == nil,
         "S-DOCK-047 a click on the empty desktop puts the stack away and does not reopen it")
    /* The old app puts the stack away and keeps the desktop's selection. */
    WTP_PASS_FIXED([DesktopSelection(client) count] == 0, "S-DESK-005",
                   "and clears the desktop's selection (%s)", WTPStr(DesktopSelection(client)));
    PASS(ShViewerFor(client, folder, 0.5) == nil, "S-DOCK-047 the click opens nothing")

    /* A click on a folder window puts the stack away and goes no further:
     * the desktop keeps its selection. */
    [client.app openFolder: elsewhere newBrowser: NO];
    viewer = ShViewerFor(client, elsewhere, 10.0);
    PASS(viewer != nil, "a folder window opened")
    if (viewer == nil)
      {
        SKIP("without a folder window there is nothing to click on")
      }
    [client.app setFrame: NSStringFromRect(NSMakeRect(20, 300, 260, 220))
                ofWindow: [viewer objectForKey: WTPWindowNumber]];
    Settle(client);
    frame = NSRectFromString([ShViewerFor(client, elsewhere, 5.0) objectForKey: WTPWindowFrame]);
    PASS(SelectOnDesktop(client, @"sc-picked.txt", height),
         "a click on the desktop icon selects it again (%s)", WTPStr(DesktopSelection(client)))
    before = WindowNumbers(client);
    ClickTile(client, @"sc-stack", height);
    PASS(StackWindow(client, before) != nil, "S-DOCK-045 the stack opens again")
    ClickAt(client, NSMakePoint(NSMidX(frame), NSMidY(frame) - 20), height);
    PASS(StackWindow(client, before) == nil,
         "S-DOCK-047 a click on a folder window puts the stack away")
    PASS([DesktopSelection(client) isEqual: [NSArray arrayWithObject: picked]],
         "S-DESK-005 and leaves the desktop's selection alone (%s)",
         WTPStr(DesktopSelection(client)))

    /* A click on a desktop icon puts the stack away and does not select
     * the icon. */
    before = WindowNumbers(client);
    ClickTile(client, @"sc-stack", height);
    PASS(StackWindow(client, before) != nil, "S-DOCK-045 the stack opens once more")
    {
      NSRect icon = NSRectFromString([DesktopItem(client, @"sc-stack", 5.0)
                                         objectForKey: WTPItemIconFrame]);

      ClickAt(client, NSMakePoint(NSMidX(icon), NSMidY(icon)), height);
    }
    PASS(StackWindow(client, before) == nil,
         "S-DOCK-047 a click on a desktop icon puts the stack away")
    PASS([DesktopSelection(client) isEqual: [NSArray arrayWithObject: picked]],
         "S-DESK-005 and neither selects the icon nor clears the selection (%s)",
         WTPStr(DesktopSelection(client)))

    ShCloseViewersUnder(client, elsewhere);
    ShCloseViewersUnder(client, folder);
    [fm removeItemAtPath: folder error: NULL];
    [fm removeItemAtPath: picked error: NULL];
    [fm removeItemAtPath: elsewhere error: NULL];
    [client waitUntilIdle: 10.0];
  END_SET("a press that puts a Dock stack away")

  [pool release];
  return 0;
}
