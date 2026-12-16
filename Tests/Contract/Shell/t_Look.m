/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Look.m - what the empty desktop shows (T-039): the menu bar's titles
 * and the Tools and Help menus (S-DESK-047, S-DESK-048), the Dock's tiles
 * and their pitch (S-DOCK-012, S-DOCK-011, S-DOCK-008) and the system
 * disk's icon on the desktop (S-DESK-019, S-DESK-024). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* Titles of the items under path, separators left out. */
static NSArray *Titles(WTPClient *c, NSString *path)
{
  NSArray *items = ShMenu(c, path);
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *title = [[items objectAtIndex: i] objectForKey: WTPMenuTitle];

      if ([title length] > 0 && ![title isEqualToString: @"-"])
        {
          [titles addObject: title];
        }
    }
  return titles;
}

/* The application asks for no Dock tile in its bundle's information. */
static BOOL SuppressesTile(NSString *bundle)
{
  NSString *info = [bundle stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"];
  NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile: info];

  return [[[d objectForKey: @"GSSuppressAppIcon"] description] boolValue];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("menu bar")
    NSArray *expected;
    NSDictionary *run;
    NSUInteger mods;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    expected = [NSArray arrayWithObjects: @"Workspace", @"File", @"Edit", @"View", @"Go",
                        @"Tools", @"Window", @"Help", nil];
    PASS_EQUAL(Titles(client, @""), expected,
               "S-DESK-047 the menu bar reads Workspace, File, Edit, View, Go, Tools, Window, Help")
    run = ShMenuItem(client, @"Tools > Run...");
    mods = [[run objectForKey: WTPMenuModifiers] unsignedIntegerValue];
    PASS(run != nil && [[[run objectForKey: WTPMenuKey] lowercaseString] isEqualToString: @"r"]
           && (mods & (1 << 20)) != 0
           && ((mods & (1 << 17)) != 0 || [[run objectForKey: WTPMenuKey] isEqualToString: @"R"]),
         "S-DESK-048 Tools has Run... on Command-Shift-R")
    expected = [NSArray arrayWithObjects: @"Workspace Help", @"Gershwin Help", @"Feedback",
                        @"Legal & Regulatory", nil];
    PASS_EQUAL(Titles(client, @"Help"), expected,
               "S-DESK-048 Help has Workspace Help, Gershwin Help, Feedback, Legal & Regulatory")
  END_SET("menu bar")

  START_SET("dock tiles")
    NSArray *tiles;
    NSDictionary *first;
    NSUInteger i;
    BOOL none = YES, equal = YES;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    ShX(@"mousemove 400 200");
    [NSThread sleepForTimeInterval: 0.8];
    [client waitUntilIdle: 20.0];
    tiles = ShTiles(client);
    first = [tiles count] > 0 ? [tiles objectAtIndex: 0] : nil;
    NSLog(@"first tile %@", first);
    PASS([[first objectForKey: WTPTileName] isEqualToString: @"Workspace"],
         "S-DOCK-011 the first tile is Workspace's own")
    WTP_PASS_FIXED([[first objectForKey: WTPTileRunning] boolValue], "S-DOCK-011",
                   "the Workspace tile shows that it runs (the old app draws the dot but "
                   "reports the tile as not running)");
    for (i = 0; i < [tiles count]; i++)
      {
        NSDictionary *t = [tiles objectAtIndex: i];
        NSString *path = [t objectForKey: WTPTilePath];

        if (i > 0 && [[path pathExtension] isEqualToString: @"app"] && SuppressesTile(path))
          {
            NSLog(@"tile of an application that asks for none: %@", path);
            none = NO;
          }
        if (fabs(NSWidth(NSRectFromString([t objectForKey: WTPTileFrame])) - 64) > 0.5)
          {
            NSLog(@"tile %@ is %@", [t objectForKey: WTPTileName], [t objectForKey: WTPTileFrame]);
            equal = NO;
          }
      }
    PASS(none, "S-DOCK-012 an application whose bundle sets GSSuppressAppIcon has no tile")
    PASS([tiles count] > 0 && equal, "S-DOCK-008 at rest every tile is 64 points along the Dock")
  END_SET("dock tiles")

  START_SET("system disk on the desktop")
    NSArray *desks;
    NSArray *items;
    NSDictionary *disk = nil;
    NSRect icon, label;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    desks = ShWindowsOfKind(client, WTPKindDesktop);
    items = [desks count] > 0
                ? ShItems(client, [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber])
                : nil;
    for (i = 0; i < [items count]; i++)
      {
        if ([[[items objectAtIndex: i] objectForKey: WTPItemPath] isEqualToString: @"/"])
          {
            disk = [items objectAtIndex: i];
          }
      }
    if (disk == nil)
      {
        SKIP("the desktop lists no system disk")
      }
    icon = NSRectFromString([disk objectForKey: WTPItemIconFrame]);
    label = NSRectFromString([disk objectForKey: WTPItemLabelFrame]);
    NSLog(@"system disk icon %@ label %@", NSStringFromRect(icon), NSStringFromRect(label));
    PASS(NSWidth(icon) == 48 && NSHeight(icon) == 48,
         "S-DESK-024 with no stored view options the desktop's icons are 48 points")
    /* Screen coordinates: y grows upwards, the screen is 600 high, the menu
     * bar 22 and the top margin 12. */
    PASS(fabs(NSMaxY(icon) - (600 - 22 - 12)) <= 1,
         "S-DESK-019 the first icon's top is 12 points below the menu bar")
    PASS(NSMaxY(label) <= NSMinY(icon) + 0.5 && NSMinY(icon) - NSMaxY(label) <= 6,
         "S-DESK-019 the name starts just below the icon")
  END_SET("system disk on the desktop")

  [pool release];
  return 0;
}
