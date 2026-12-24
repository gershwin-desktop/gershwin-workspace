/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Extensions.m - the installed extensions as the user meets them
 * (Extensions.md S-EXT-003, S-EXT-020, S-EXT-101, S-EXT-102, S-EXT-105,
 * S-EXT-201, S-EXT-209) and the Dock's tiles of minimized windows (Desktop.md
 * S-DOCK-060, S-DOCK-061, S-DOCK-064).  Git runs only locally; no remote
 * and no network is used.  Cloud Storage is turned on with settings that
 * name no user, so no daemon is ever started. */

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

/* The X window a property of type WINDOW names, or nil. */
static NSString *WindowProperty(NSString *xid, NSString *property)
{
  NSString *out = ShSh([NSString stringWithFormat:@"DISPLAY=%@ xprop -id %@ %@ 2>/dev/null",
                                                  ShDisplay(), xid, property],
                       NULL);
  NSRange hash = [out rangeOfString:@"# "];
  if (hash.location == NSNotFound) {
    return nil;
  }
  return [[out substringFromIndex:NSMaxRange(hash)]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The numbers after the "=" of a CARDINAL property, or nil. */
static NSArray *CardinalProperty(NSString *xid, NSString *property)
{
  NSString *out = ShSh([NSString stringWithFormat:@"DISPLAY=%@ xprop -id %@ %@ 2>/dev/null",
                                                  ShDisplay(), xid, property],
                       NULL);
  NSRange equal = [out rangeOfString:@"="];
  if (equal.location == NSNotFound) {
    return nil;
  }
  return [[[out substringFromIndex:NSMaxRange(equal)] stringByReplacingOccurrencesOfString:@" "
                                                                                withString:@""]
      componentsSeparatedByString:@","];
}

/* The name and root rectangle of an X window from xwininfo. */
static NSString *WindowInfo(NSString *xid, NSRect *frame)
{
  NSString *out =
      ShSh([NSString stringWithFormat:@"DISPLAY=%@ xwininfo -id %@ 2>/dev/null", ShDisplay(), xid],
           NULL);
  NSArray *lines = [out componentsSeparatedByString:@"\n"];
  NSString *name = nil;
  *frame = NSZeroRect;
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSString *line = [[lines objectAtIndex:i]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSRange colon = [line rangeOfString:@":" options:NSBackwardsSearch];
    double value = colon.location == NSNotFound
                       ? 0.0
                       : [[line substringFromIndex:NSMaxRange(colon)] doubleValue];
    if ([line hasPrefix:@"xwininfo: Window id:"]) {
      NSRange quote = [line rangeOfString:@"\""];
      if (quote.location != NSNotFound) {
        name = [line substringFromIndex:quote.location];
      }
    }
    else if ([line hasPrefix:@"Absolute upper-left X:"]) {
      frame->origin.x = value;
    }
    else if ([line hasPrefix:@"Absolute upper-left Y:"]) {
      frame->origin.y = value;
    }
    else if ([line hasPrefix:@"Width:"]) {
      frame->size.width = value;
    }
    else if ([line hasPrefix:@"Height:"]) {
      frame->size.height = value;
    }
  }
  return name;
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
  /* The old application lists no tile for the window in the test
   * protocol, although it answers the window manager below. */
  WTP_PASS_FIXED(tile != nil, "S-DOCK-060",
                 "a minimized window gets a tile of its own in the Dock");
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
  /* The Dock's answer: the window names the Dock's window, and the
   * rectangle the window manager paints it at lies inside it. */
  NSString *answer = WindowProperty(xid, @"_WINDOW_LIVE_MINIATURE");
  NSArray *geometry = CardinalProperty(xid, @"_NET_WM_ICON_GEOMETRY");
  NSRect dockFrame = NSZeroRect;
  NSString *answerName = answer != nil ? WindowInfo(answer, &dockFrame) : nil;
  PASS(answer != nil && [answerName isEqualToString:@"\"Dock\""],
       "S-DOCK-061 the Dock answers the window manager for the window (%s %s)", WTPStr(answer),
       WTPStr(answerName))
  NSRect target = NSZeroRect;
  if ([geometry count] == 4) {
    target = NSMakeRect(
        [[geometry objectAtIndex:0] doubleValue], [[geometry objectAtIndex:1] doubleValue],
        [[geometry objectAtIndex:2] doubleValue], [[geometry objectAtIndex:3] doubleValue]);
  }
  PASS(target.size.width > 0 && NSContainsRect(dockFrame, target),
       "S-DOCK-061 the window is painted inside the Dock (%s in %s)",
       [NSStringFromRect(target) UTF8String], [NSStringFromRect(dockFrame) UTF8String])
  NSArray *tiles = [ShPlain(ShTiles(client)) valueForKey:WTPTileName];
  WTP_PASS_FIXED([tiles count] >= 2 && [tiles indexOfObject:title] == [tiles count] - 2,
                 "S-DOCK-064", "the tile stands before the Trash (%s)", WTPStr(tiles));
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
  /* The old application offers its Git submenu on any folder; outside a
   * working tree it holds Initialize Repository Here and Clone (S-EXT-110). */
  PASS([titles containsObject:@"Git"], "S-EXT-110 a plain folder has the Git submenu too (%s)",
       WTPStr(titles))
  PASS(![titles containsObject:@"Cloud"],
       "S-EXT-201 without Cloud Storage turned on there is no Cloud submenu (%s)", WTPStr(titles))

  /* A Git command runs in the background and shows its output.  The old
   * application's test server cannot choose an item of a submenu. */
  NSRect r = NSRectFromString([ShItemNamed(client, w, @"repo") objectForKey:WTPItemFrame]);
  NSString *point = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  WTP_PASS_FIXED([WTPClient succeeded:[client.app performContextMenuItem:@"Status"
                                                                 atPoint:point
                                                                inWindow:w]],
                 "S-EXT-102", "Git > Status can be chosen");
  NSDictionary *output = nil;
  for (int i = 0; i < 50 && output == nil; i++) {
    [client waitUntilIdle:5.0];
    output = WindowTitled(client, @"Git Status - repo");
    if (output == nil) {
      [NSThread sleepForTimeInterval:0.1];
    }
  }
  WTP_PASS_FIXED(output != nil, "S-EXT-105",
                 "the output of git status is shown in a window titled \"Git Status - repo\"");
  if (output != nil) {
    [client.app closeWindow:[output objectForKey:WTPWindowNumber]];
  }

  /* S-EXT-110: Initialize Repository Here runs git init in the folder and
   * shows its output in a window of its own, titled "Git Init". */
  r = NSRectFromString([ShItemNamed(client, w, @"plain") objectForKey:WTPItemFrame]);
  point = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
  WTP_PASS_FIXED(
      [WTPClient succeeded:[client.app performContextMenuItem:@"Initialize Repository Here"
                                                      atPoint:point
                                                     inWindow:w]],
      "S-EXT-110", "Git > Initialize Repository Here can be chosen");
  output = nil;
  for (int i = 0; i < 50 && output == nil; i++) {
    [client waitUntilIdle:5.0];
    output = WindowTitled(client, @"Git Init");
    if (output == nil) {
      [NSThread sleepForTimeInterval:0.1];
    }
  }
  WTP_PASS_FIXED(output != nil, "S-EXT-110", "its output is shown in a window titled \"Git Init\"");
  WTP_PASS_FIXED([fm fileExistsAtPath:[[root stringByAppendingPathComponent:@"plain"]
                                          stringByAppendingPathComponent:@".git"]],
                 "S-EXT-110", "and the folder has a .git folder afterwards");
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
    /* Only extension items follow the first of them. */
    NSArray *extensionTitles = [NSArray arrayWithObjects:@"Cloud", @"Git", nil];
    NSUInteger first = [titles indexOfObject:@"Cloud"];
    BOOL after = first != NSNotFound && first > 0;
    for (NSUInteger i = first; after && i < [titles count]; i++) {
      after = [extensionTitles containsObject:[titles objectAtIndex:i]];
    }
    PASS(after, "S-EXT-020 extension items follow the application's own (%s)", WTPStr(titles))
    titles = MenuTitlesAt(client, w, @"repo");
    NSUInteger cloud = [titles indexOfObject:@"Cloud"];
    NSUInteger git = [titles indexOfObject:@"Git"];
    /* The old app loads bundles in the order the folder lists them, which
     * differs between file systems. */
    WTP_PASS_FIXED(cloud != NSNotFound && git == cloud + 1 && git == [titles count] - 1, "S-EXT-003",
                   "extensions add their items in the order of their names (%s)", WTPStr(titles));
    /* The system's Sharing preferences turn Cloud Storage off and on while
     * Workspace runs, by removing and writing the settings file. */
    [fm removeItemAtPath:settings error:NULL];
    titles = MenuTitlesAt(client, w, @"plain");
    PASS(![titles containsObject:@"Cloud"],
         "S-EXT-209 turned off while running, the Cloud submenu goes without a restart (%s)",
         WTPStr(titles))
    [[NSDictionary dictionaryWithObjectsAndKeys:@"http://127.0.0.1:9/", @"URL", @"", @"User", @"",
                                                @"Password", nil] writeToFile:settings
                                                                   atomically:YES];
    titles = MenuTitlesAt(client, w, @"plain");
    PASS([titles containsObject:@"Cloud"],
         "S-EXT-209 turned on again, the Cloud submenu is back without a restart (%s)",
         WTPStr(titles))
    [fm removeItemAtPath:settings error:NULL];
  }
  [client.app closeWindow:w];
  [client waitUntilIdle:10.0];
  END_SET("extensions: Git and Cloud menus")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
