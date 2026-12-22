/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockMenuLabel.m - S-DOCK-056: the name label of a Dock tile goes away when a menu begins, so
 * it never hangs over the tile's context menu.  Every tile with a menu is tried: the Trash tile,
 * the pinned tiles and the miniature of a viewer window.  The label is the window that appears
 * while the pointer rests on a tile; the test follows that window through the opening of the
 * menu. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "../Shell/ShellHelpers.h"

static NSSet *VisibleIds(void)
{
  /* Every visible window: the label need not carry the application's process id. */
  NSString *out = ShX(@"search --onlyvisible --name ''");

  return [NSSet setWithArray: [out componentsSeparatedByString: @"\n"]];
}

/* Rests the pointer on the tile named name, opens its menu and leaves again. */
static void CheckTile(WTPClient *client, NSString *name)
{
  NSRect r;
  int x, y, round;
  NSSet *away, *during;
  NSMutableSet *label;

  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 1.0];
  away = VisibleIds();
  /* The Dock magnifies under the pointer, so the tile is aimed at again where it now is. */
  for (round = 0; round < 3; round++)
    {
      r = NSRectFromString([ShTileNamed(client, name) objectForKey: WTPTileFrame]);
      x = (int)NSMidX(r);
      y = 600 - (int)(NSHeight(r) / 2);
      ShX([NSString stringWithFormat: @"mousemove %d %d", x, y]);
      [NSThread sleepForTimeInterval: 0.5];
    }
  /* A loaded machine can take a moment to bring the label up. */
  for (round = 0; round < 15; round++)
    {
      [NSThread sleepForTimeInterval: 0.3];
      label = [NSMutableSet setWithSet: VisibleIds()];
      [label minusSet: away];
      if ([label count] > 0)
        {
          break;
        }
      /* A pointer move inside the tile asks for the label again. */
      ShX([NSString stringWithFormat: @"mousemove %d %d", x + (round % 2 ? 1 : -1), y]);
    }
  PASS([label count] == 1, "S-DOCK-056 resting on %s shows its label (%lu windows)", WTPStr(name),
       (unsigned long)[label count])

  ShX(@"click 3");
  [NSThread sleepForTimeInterval: 1.2];
  during = VisibleIds();
  PASS(![label intersectsSet: during], "S-DOCK-056 the label of %s is gone while its menu is open",
       WTPStr(name))
  ShX(@"key Escape");
  [NSThread sleepForTimeInterval: 0.5];
  /* A click on the empty screen ends whatever tracking is left. */
  ShX(@"mousemove 400 200");
  ShX(@"click 1");
  [NSThread sleepForTimeInterval: 0.7];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Misc: dock label over a menu")
    NSString *root, *name;
    NSArray *tiles;
    NSUInteger i, menus = 0;
    NSNumber *w;
    int round;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* A minimized viewer window gives the Dock a miniature tile. */
    root = ShFixture(@"docklabel");
    w = [[client.app openFolder: root newBrowser: YES] objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 10.0];
    ShX([NSString stringWithFormat: @"search --name %@ windowminimize",
                                    [root lastPathComponent]]);
    [NSThread sleepForTimeInterval: 1.5];

    tiles = ShTiles(client);
    for (i = 0; i < [tiles count]; i++)
      {
        name = [[tiles objectAtIndex: i] objectForKey: WTPTileName];
        /* The application's own tile has no menu. */
        if ([name isEqual: @"Workspace"])
          {
            continue;
          }
        NSLog(@"tile %@", name);
        CheckTile(client, name);
        menus++;
      }
    PASS(menus >= 2, "a miniature and the Trash tile at least were tried (%lu tiles)",
         (unsigned long)menus)
    ShX(@"mousemove 400 200");
    /* The minimized window's tile stands beside the Trash; later tests find the Dock as it was. */
    [client.app closeWindow: w];
    [client waitUntilIdle: 10.0];
    for (round = 0; round < 25 && ShTileNamed(client, [root lastPathComponent]) != nil; round++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(ShTileNamed(client, [root lastPathComponent]) == nil,
         "closing the minimized window takes its tile out of the Dock")
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Misc: dock label over a menu")

  [pool release];
  return 0;
}
