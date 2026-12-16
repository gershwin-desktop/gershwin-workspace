/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Extensions.m - the installed extensions as the user meets them
 * (Extensions.md S-EXT-020, S-EXT-101, S-EXT-102, S-EXT-201, S-EXT-202)
 * and the Dock's tiles of minimized windows (Desktop.md S-DOCK-060,
 * S-DOCK-064).  Git runs only locally; no remote and no network is used.
 * Cloud Storage is turned on with settings that name no user, so no
 * daemon is ever started. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static NSArray *MenuTitlesAt(WTPClient *c, NSNumber *w, NSString *name)
{
  NSRect r = NSRectFromString([ShItemNamed(c, w, name) objectForKey:WTPItemFrame]);
  NSString *point = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  return [ShPlain([c.app contextMenuItemsAtPoint:point inWindow:w]) valueForKey:WTPMenuTitle];
}

static NSDictionary *WindowTitled(WTPClient *c, NSString *prefix)
{
  NSArray *all = ShWindows(c);
  for (NSUInteger i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowTitle] hasPrefix:prefix]) {
      return [all objectAtIndex:i];
    }
  }
  return nil;
}

static NSDictionary *TileNamed(WTPClient *c, NSString *name, BOOL present, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
  NSDictionary *tile;
  do {
    tile = ShTileNamed(c, name);
    if ((tile != nil) == present) {
      return tile;
    }
    [NSThread sleepForTimeInterval:0.2];
  } while ([deadline timeIntervalSinceNow] > 0);
  return tile;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout:10.0];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"wtp-ext-%d", (int)getpid()]]
      stringByResolvingSymlinksInPath];

  START_SET("Dock: tiles of minimized windows")
  if (client == nil) {
    SKIP("no application answers the test protocol")
  }
  NSString *supported = ShSh(
      [NSString stringWithFormat:@"DISPLAY=%@ xprop -root _NET_SUPPORTED 2>/dev/null", ShDisplay()],
      NULL);
  if ([supported rangeOfString:@"_WINDOW_LIVE_MINIATURE"].location == NSNotFound) {
    SKIP("the window manager has no live miniatures")
  }
  NSString *name = [NSString stringWithFormat:@"mini-%d", (int)getpid()];
  NSString *folder = [root stringByAppendingPathComponent:name];
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  NSNumber *mw = [[client.app openFolder:folder newBrowser:YES] objectForKey:WTPKeyWindow];
  [client waitUntilIdle:10.0];
  NSString *title = [[client windowNumbered:mw] objectForKey:WTPWindowTitle];
  NSString *xid = [ShX([NSString stringWithFormat:@"search --name '^%@$'", title])
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  xid = [[xid componentsSeparatedByString:@"\n"] lastObject];
  ShX([NSString stringWithFormat:@"windowminimize %@", xid]);
  NSDictionary *tile = TileNamed(client, title, YES, 5.0);
  NSString *listed =
      ShSh([NSString stringWithFormat:@"DISPLAY=%@ xprop -root _WINDOW_LIVE_MINIATURES 2>/dev/null",
                                      ShDisplay()],
           NULL);
  if (tile == nil && [listed rangeOfString:@"0x"].location == NSNotFound) {
    ShX([NSString stringWithFormat:@"windowactivate %@", xid]);
    [client.app closeWindow:mw];
    [fm removeItemAtPath:root error:NULL];
    SKIP("the window manager minimizes without live miniatures here (no compositor)")
  }
  PASS(tile != nil, "S-DOCK-060 a minimized window gets a tile of its own in the Dock")
  /* The tile comes as the minimize starts; a restore is taken once the
   * window is minimized. */
  for (int i = 0; i < 50; i++) {
    NSString *state =
        ShSh([NSString stringWithFormat:@"DISPLAY=%@ xprop -id %@ WM_STATE 2>/dev/null",
                                        ShDisplay(), xid],
             NULL);
    if ([state rangeOfString:@"Iconic"].location != NSNotFound) {
      break;
    }
    [NSThread sleepForTimeInterval:0.1];
  }
  NSArray *tiles = [ShPlain(ShTiles(client)) valueForKey:WTPTileName];
  PASS([tiles indexOfObject:title] == [tiles count] - 2,
       "S-DOCK-064 the tile stands before the Trash (%s)", WTPStr(tiles))
  ShX([NSString stringWithFormat:@"windowactivate %@", xid]);
  PASS(TileNamed(client, title, NO, 5.0) == nil,
       "S-DOCK-060 the tile goes when the window is restored")
  [client.app closeWindow:mw];
  [client waitUntilIdle:10.0];
  END_SET("Dock: tiles of minimized windows")

  START_SET("extensions: Git and Cloud menus")
  if (client == nil) {
    SKIP("no application answers the test protocol")
  }
  int status = -1;
  NSString *repo = [root stringByAppendingPathComponent:@"repo"];
  [fm createDirectoryAtPath:repo withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"plain"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  ShWrite([repo stringByAppendingPathComponent:@"notes.txt"], @"notes");
  ShRun([NSArray arrayWithObjects:@"git", @"init", @"-q", repo, nil], &status);
  if (status != 0) {
    [fm removeItemAtPath:root error:NULL];
    SKIP("git is not installed")
  }
  NSDictionary *a = [client.app openFolder:root newBrowser:YES];
  NSNumber *w = [a objectForKey:WTPKeyWindow];
  [client.app setViewType:WTPViewTypeIcon ofWindow:w];
  [client waitUntilIdle:10.0];

  NSArray *titles = MenuTitlesAt(client, w, @"repo");
  PASS([titles containsObject:@"Git"],
       "S-EXT-101 a folder that is a git working tree has the Git submenu (%s)", WTPStr(titles))
  titles = MenuTitlesAt(client, w, @"plain");
  PASS(![titles containsObject:@"Git"], "S-EXT-101 a plain folder has none (%s)", WTPStr(titles))
  PASS(![titles containsObject:@"Cloud"],
       "S-EXT-201 without Cloud Storage turned on there is no Cloud submenu (%s)", WTPStr(titles))

  /* A Git command runs in the background and shows its output. */
  NSRect r = NSRectFromString([ShItemNamed(client, w, @"repo") objectForKey:WTPItemFrame]);
  NSString *point = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  PASS([WTPClient succeeded:[client.app performContextMenuItem:@"Status" atPoint:point inWindow:w]],
       "S-EXT-102 Git > Status can be chosen")
  NSDictionary *output = nil;
  for (int i = 0; i < 50 && output == nil; i++) {
    [client waitUntilIdle:5.0];
    output = WindowTitled(client, @"Git Status - repo");
    if (output == nil) {
      [NSThread sleepForTimeInterval:0.1];
    }
  }
  PASS(output != nil, "S-EXT-103 the output of git status is shown in a window of its own")
  if (output != nil) {
    [client.app closeWindow:[output objectForKey:WTPWindowNumber]];
  }

  /* Cloud Storage on: settings with no user start no daemon. */
  NSString *settings =
      [ShHome() stringByAppendingPathComponent:@".config/rclone/gershwin-rc.plist"];
  if (![fm fileExistsAtPath:settings]) {
    [fm createDirectoryAtPath:[settings stringByDeletingLastPathComponent]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [[NSDictionary dictionaryWithObjectsAndKeys:@"http://127.0.0.1:9/", @"URL", @"", @"User", @"",
                                                @"Password", nil] writeToFile:settings
                                                                   atomically:YES];
    titles = MenuTitlesAt(client, w, @"plain");
    PASS([titles containsObject:@"Cloud"],
         "S-EXT-201 with Cloud Storage turned on the selection has the Cloud submenu (%s)",
         WTPStr(titles))
    PASS([titles indexOfObject:@"Cloud"] == [titles count] - 1,
         "S-EXT-020 extension items follow the application's own (%s)", WTPStr(titles))
    [fm removeItemAtPath:settings error:NULL];
  }
  [client.app closeWindow:w];
  [client waitUntilIdle:10.0];
  END_SET("extensions: Git and Cloud menus")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
