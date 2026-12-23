/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Dock.m - the Dock as the user sees it: window and magnification
 * (Q-B-0135, Q-B-0136), saved settings (Q-B-0137, Q-B-0143, Q-B-0149),
 * layout (Q-B-0144), tiles of running applications (Q-B-0164, Q-B-0167,
 * Q-B-0184, Q-B-0232, Q-B-0237, Q-B-0238, Q-B-0109), reactivation
 * (Q-B-0207) and drops (Q-B-0197).  Pointer and key events are real X
 * events, sent with xdotool. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *PlistPath(void)
{
  return [ShHome() stringByAppendingPathComponent: @"Library/Preferences/org.gnustep.Workspace.plist"];
}

static NSDictionary *TileWithPrefix(WTPClient *c, NSString *prefix)
{
  NSArray *t = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [t count]; i++)
    {
      if ([[[t objectAtIndex: i] objectForKey: WTPTileName] hasPrefix: prefix])
        {
          return [t objectAtIndex: i];
        }
    }
  return nil;
}

static BOOL Running(NSDictionary *tile)
{
  return [[tile objectForKey: WTPTileRunning] boolValue];
}

static NSDictionary *DockWindow(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDock);

  return [d count] > 0 ? [d objectAtIndex: 0] : nil;
}

static NSRect FrameOf(NSDictionary *d, NSString *key)
{
  return NSRectFromString([d objectForKey: key]);
}

static void PointerAway(void)
{
  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 0.8];
}

/* Moves the pointer onto the tile's centre and clicks.  The tile moves
 * while it grows under the pointer, so aim again after a pause. */
static void ClickTile(WTPClient *c, NSString *prefix)
{
  int round;
  int x = 0, y = 0;

  for (round = 0; round < 3; round++)
    {
      NSDictionary *t = TileWithPrefix(c, prefix);
      NSRect r = FrameOf(t, WTPTileFrame);

      x = (int)NSMidX(r);
      y = 600 - (int)(NSHeight(r) / 2);
      ShX([NSString stringWithFormat: @"mousemove %d %d", x, y]);
      [NSThread sleepForTimeInterval: 0.5];
    }
  ShX(@"click 1");
}

static NSUInteger ProcessCount(NSString *name)
{
  NSString *out = ShSh([NSString stringWithFormat: @"pgrep -u $(id -u) -x %@ | wc -l", name], NULL);

  return (NSUInteger)[[out stringByTrimmingCharactersInSet:
                               [NSCharacterSet whitespaceAndNewlineCharacterSet]] integerValue];
}

static BOOL WaitTile(WTPClient *c, NSString *prefix, BOOL wantRunning, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSDictionary *t = TileWithPrefix(c, prefix);

      if (wantRunning ? (t != nil && Running(t)) : (t == nil || !Running(t)))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.25];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

static BOOL WaitGone(WTPClient *c, NSString *prefix, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (TileWithPrefix(c, prefix) == nil)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.25];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The saved settings once they have stopped changing.  The application
 * writes changed settings at its own pace, some seconds after the step that
 * changed them (the old one more than ten seconds later), so a write left
 * over from earlier steps can land at any time unless the file has been
 * quiet for a while first. */
static NSData *SettledSettings(NSTimeInterval quiet, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSData *last = [NSData dataWithContentsOfFile: PlistPath()];
  NSDate *since = [NSDate date];

  while ([since timeIntervalSinceNow] > -quiet && [deadline timeIntervalSinceNow] > 0)
    {
      NSData *now;

      [NSThread sleepForTimeInterval: 0.25];
      now = [NSData dataWithContentsOfFile: PlistPath()];
      if (!((now == nil && last == nil) || [now isEqualToData: last]))
        {
          last = now;
          since = [NSDate date];
        }
    }
  return last;
}

/* The Dock's own settings in DATA, a saved defaults file.  The file holds
 * the whole domain, and other parts of the application (recent folders,
 * the network host cache, viewer state) may save it at any time, so a
 * check that the Dock wrote nothing compares these keys only. */
static NSDictionary *DockSettingsIn(NSData *data)
{
  NSArray *keys = [NSArray arrayWithObjects: @"applications", @"dockposition", @"dockstyle",
                                             @"hidedock", @"dockmagnification",
                                             @"docklargesize", nil];
  NSDictionary *all = nil;
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  NSUInteger i;

  if (data != nil)
    {
      all = [NSPropertyListSerialization propertyListWithData: data
                                                      options: NSPropertyListImmutable
                                                       format: NULL
                                                        error: NULL];
    }
  for (i = 0; i < [keys count]; i++)
    {
      id value = [all objectForKey: [keys objectAtIndex: i]];

      if (value != nil)
        {
          [out setObject: value forKey: [keys objectAtIndex: i]];
        }
    }
  return out;
}

/* Names in the saved list of kept applications, in saved order. */
static NSArray *SavedApps(void)
{
  NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile: PlistPath()];
  NSDictionary *apps = [p objectForKey: @"applications"];
  NSArray *keys = [[apps allKeys] sortedArrayUsingComparator:
      ^NSComparisonResult(id a, id b) { return [@([a integerValue]) compare: @([b integerValue])]; }];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [keys count]; i++)
    {
      [out addObject: [apps objectForKey: [keys objectAtIndex: i]]];
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("dock")
    NSDictionary *dock0, *dock1;
    NSArray *tiles;
    NSData *before, *after;
    NSUInteger i;
    BOOL inside, ordered;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    [client waitUntilIdle: 20.0];
    PointerAway();
    dock0 = DockWindow(client);
    PASS(dock0 != nil, "the Dock has a window")
    tiles = ShTiles(client);

    /* Q-B-0184 */
    for (i = 0, inside = YES; i < [tiles count]; i++)
      {
        if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] rangeOfString: @"WindowManager"]
                .location != NSNotFound)
          {
            inside = NO;
          }
      }
    PASS(inside, "Q-B-0184 the window manager has no Dock tile")

    /* Q-B-0144: tiles at rest are laid out in one row, without overlap. */
    {
      NSArray *sorted = [tiles sortedArrayUsingComparator:
          ^NSComparisonResult(id a, id b) {
            return [@(FrameOf(a, WTPTileFrame).origin.x) compare: @(FrameOf(b, WTPTileFrame).origin.x)];
          }];

      ordered = [sorted count] > 1;
      for (i = 1; i < [sorted count]; i++)
        {
          NSRect p = FrameOf([sorted objectAtIndex: i - 1], WTPTileFrame);
          NSRect q = FrameOf([sorted objectAtIndex: i], WTPTileFrame);

          if (NSMaxX(p) > NSMinX(q) + 0.5 || fabs(p.origin.y - q.origin.y) > 0.5
              || fabs(p.size.width - q.size.width) > 0.5)
            {
              ordered = NO;
            }
        }
      PASS(ordered, "Q-B-0144 at rest the tiles form one row of equal, non-overlapping icons")
    }
    PASS([ShTiles(client) isEqual: tiles], "Q-B-0144 asking again gives the same layout")

    /* Q-B-0135, Q-B-0136, Q-B-0137: settings earlier steps changed are on
     * disk once the application is idle. */
    [client waitUntilIdle: 10.0];
    before = SettledSettings(20.0, 45.0);
    {
      NSDictionary *tile = [tiles objectAtIndex: 0];
      NSRect r = FrameOf(tile, WTPTileFrame);
      BOOL grew, stayed = YES, framed = YES;

      ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(r), 590]);
      [NSThread sleepForTimeInterval: 0.3];
      ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(r) + 30, 592]);
      [NSThread sleepForTimeInterval: 0.6];
      dock1 = DockWindow(client);
      grew = FrameOf([[ShTiles(client) objectAtIndex: 1] copy], WTPTileFrame).size.width
             > FrameOf([tiles objectAtIndex: 1], WTPTileFrame).size.width + 1.0;
      if (!NSEqualRects(FrameOf(dock1, WTPWindowFrame), FrameOf(dock0, WTPWindowFrame)))
        {
          stayed = NO;
        }
      {
        NSArray *magnified = ShTiles(client);

        for (i = 0; i < [magnified count]; i++)
          {
            NSRect t = FrameOf([magnified objectAtIndex: i], WTPTileFrame);

            if (!NSContainsRect(NSInsetRect(FrameOf(dock1, WTPWindowFrame), -1, -1), t))
              {
                framed = NO;
              }
          }
      }
      PASS(grew, "Q-B-0135 pointing at the Dock magnifies the tiles")
      PASS(stayed, "Q-B-0135 the Dock window keeps its frame while the tiles grow")
      PASS(framed, "Q-B-0136 the enlarged tiles stay inside the Dock window")
      PASS(NSContainsRect(NSMakeRect(0, 0, 800, 600), FrameOf(dock1, WTPWindowFrame)),
           "Q-B-0136 the Dock window lies within the screen")
      PointerAway();
      PASS(NSEqualRects(FrameOf(DockWindow(client), WTPWindowFrame), FrameOf(dock0, WTPWindowFrame)),
           "Q-B-0135 after the pointer leaves, the window frame is unchanged")
      PASS([ShTiles(client) isEqual: tiles], "Q-B-0144 the tiles return to the same layout")
    }
    after = [NSData dataWithContentsOfFile: PlistPath()];
    {
      NSDictionary *was = DockSettingsIn(before), *is = DockSettingsIn(after);

      PASS([was isEqualToDictionary: is], "Q-B-0137 magnifying and leaving writes no settings")
      if (![was isEqualToDictionary: is])
        {
          NSLog(@"Dock settings before %@ after %@", was, is);
        }
    }

    /* Q-B-0143, Q-B-0149: drag the first kept application behind the last. */
    {
      NSArray *pinned = [ShTiles(client) sortedArrayUsingComparator:
          ^NSComparisonResult(id a, id b) {
            return [@(FrameOf(a, WTPTileFrame).origin.x) compare: @(FrameOf(b, WTPTileFrame).origin.x)];
          }];
      NSMutableArray *apps = [NSMutableArray array];
      NSString *moved, *lastName;
      NSRect r1, r3;
      int x1, y1, x3, k;
      NSArray *saved;
      NSDictionary *entry;

      for (i = 0; i < [pinned count]; i++)
        {
          NSString *nm = [[pinned objectAtIndex: i] objectForKey: WTPTileName];

          if (![nm isEqual: @"Workspace"] && ![nm isEqual: @"Trash"])
            {
              [apps addObject: nm];
            }
        }
      /* Reordering needs two kept applications; the session's defaults keep
       * several, a bare system may have fewer. */
      PASS([apps count] >= 2, "the Dock keeps at least two applications to reorder (%s)", WTPStr(apps))
      if ([apps count] >= 2)
        {
          moved = [apps objectAtIndex: 0];
          lastName = [apps lastObject];
          r1 = FrameOf(TileWithPrefix(client, moved), WTPTileFrame);
          r3 = FrameOf(TileWithPrefix(client, lastName), WTPTileFrame);
          x1 = (int)NSMidX(r1);
          y1 = 600 - (int)(NSHeight(r1) / 2);
          x3 = (int)NSMidX(r3) + 20;
          ShX([NSString stringWithFormat: @"mousemove %d %d", x1, y1]);
          [NSThread sleepForTimeInterval: 0.4];
          ShX(@"mousedown 1");
          for (k = 1; k <= 10; k++)
            {
              ShX([NSString stringWithFormat: @"mousemove %d %d", x1 + (x3 - x1) * k / 10, y1]);
              [NSThread sleepForTimeInterval: 0.08];
            }
          [NSThread sleepForTimeInterval: 0.6];
          PASS(NSMinX(FrameOf(TileWithPrefix(client, moved), WTPTileFrame))
                   > NSMinX(FrameOf(TileWithPrefix(client, lastName), WTPTileFrame)),
               "S-DOCK-036 the tiles make room while the dragged one is still held")
          ShX(@"mouseup 1");
          [NSThread sleepForTimeInterval: 0.6];
          saved = SavedApps();
          PASS([saved count] == [apps count]
                   && [[[saved lastObject] objectForKey: @"name"] isEqual: moved],
               "Q-B-0143 the new Dock order is on disk right after the drag")
          entry = [saved count] > 0 ? [saved objectAtIndex: 0] : nil;
          PASS([entry isKindOfClass: [NSDictionary class]] && [[entry objectForKey: @"name"] length] > 0
                   && [[[entry objectForKey: @"path"] description] hasSuffix: @".app"],
               "Q-B-0149 a kept application is saved with both name and path")
          PointerAway();

          /* put it back in front */
          r1 = FrameOf(TileWithPrefix(client, moved), WTPTileFrame);
          r3 = FrameOf(TileWithPrefix(client, [apps objectAtIndex: 1]), WTPTileFrame);
          x1 = (int)NSMidX(r1);
          x3 = (int)NSMinX(r3) - 5;
          ShX([NSString stringWithFormat: @"mousemove %d %d", x1, y1]);
          [NSThread sleepForTimeInterval: 0.4];
          ShX(@"mousedown 1");
          for (k = 1; k <= 10; k++)
            {
              ShX([NSString stringWithFormat: @"mousemove %d %d", x1 + (x3 - x1) * k / 10, y1]);
              [NSThread sleepForTimeInterval: 0.08];
            }
          ShX(@"mouseup 1");
          [NSThread sleepForTimeInterval: 0.6];
          PointerAway();
        }
    }

    /* Applications: launched from outside, as a command line would. */
    {
      int pid = ShSpawn([NSArray arrayWithObjects: @"openapp", @"TextEdit", nil]);
      NSDate *t0 = [NSDate date];
      BOOL responsive;

      PASS(pid > 0, "TextEdit is started from outside Workspace")
      PASS(WaitTile(client, @"TextEdit", YES, 20.0),
           "Q-B-0238 an application started outside Workspace shows as running in the Dock")
      responsive = [client waitUntilIdle: 10.0] && -[t0 timeIntervalSinceNow] < 40.0;
      PASS(responsive, "Q-B-0238 Workspace stays responsive while it registers the application")
      PASS(WaitTile(client, @"TextEdit", YES, 5.0) && ProcessCount(@"TextEdit") == 1,
           "Q-B-0237 the launched application is kept in the Dock as one running entry")
      {
        NSString *xw = ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@",
                                     [ShSh(@"pgrep -u $(id -u) -x TextEdit | head -n 1", NULL)
                                         stringByTrimmingCharactersInSet:
                                             [NSCharacterSet whitespaceAndNewlineCharacterSet]]]);

        if ([[xw stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
          {
            PASS(Running(TileWithPrefix(client, @"TextEdit")),
                 "Q-B-0164 an application without windows keeps its running dot")
          }
        else
          {
            PASS(Running(TileWithPrefix(client, @"TextEdit")),
                 "Q-B-0164 a running application shows its running dot")
          }
      }

      /* A click on the running tile activates it instead of starting a second copy. */
      ClickTile(client, @"TextEdit");
      [NSThread sleepForTimeInterval: 2.0];
      PASS(ProcessCount(@"TextEdit") == 1,
           "Q-B-0237 clicking the tile of a running application starts no second copy")
      PointerAway();

      /* Dies: the pinned tile stays, not running. */
      ShSh(@"pkill -9 -u $(id -u) -x TextEdit", NULL);
      PASS(WaitTile(client, @"TextEdit", NO, 15.0) && TileWithPrefix(client, @"TextEdit") != nil,
           "Q-B-0232 a killed application is noticed and its pinned tile stays, not running")
      PASS([client waitUntilIdle: 10.0], "Q-B-0232 the application is not blocked by the dead peer")
      ClickTile(client, @"TextEdit");
      PASS(WaitTile(client, @"TextEdit", YES, 20.0) && ProcessCount(@"TextEdit") == 1,
           "Q-B-0167 clicking a dead pinned tile launches it again")
      PointerAway();
      ShSh(@"pkill -9 -u $(id -u) -x TextEdit", NULL);
      WaitTile(client, @"TextEdit", NO, 15.0);
    }

    /* Q-B-0167: an unpinned entry goes when its application dies. */
    {
      int pid = ShSpawn([NSArray arrayWithObjects: @"openapp", @"Todo", nil]);

      if (pid > 0 && WaitTile(client, @"Todo", YES, 20.0))
        {
          ShSh(@"pkill -9 -u $(id -u) -x Todo", NULL);
          PASS(WaitGone(client, @"Todo", 15.0),
               "Q-B-0167 the tile of an unpinned application is removed when it dies")
          PASS(WaitGone(client, @"Todo", 1.0) && TileWithPrefix(client, @"TextEdit") != nil,
               "Q-B-0232 each termination is handled once and other tiles stay")
        }
      else
        {
          SKIP("Todo.app does not start in this session")
        }
    }

    /* Q-B-0109: tiles for applications that are not GNUstep applications. */
    /* Q-B-0109 is not testable here: the isolated session adopts no
     * X11-only client into the Dock, so there is no tile to watch. */

    /* Q-B-0207: after the application was deactivated, activating shows the Dock. */
    {
      NSString *rootId = [ShSh([NSString stringWithFormat:
          @"DISPLAY=%@; export DISPLAY; xwininfo -root | awk '/Window id/ {print $4}'", ShDisplay()],
          NULL) stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];

      ShX([NSString stringWithFormat: @"windowfocus %@", rootId]);
      [NSThread sleepForTimeInterval: 0.6];
      ShX(@"search --onlyvisible --name ^Desktop$ windowactivate");
      [NSThread sleepForTimeInterval: 0.8];
      [client waitUntilIdle: 10.0];
      PASS([[DockWindow(client) objectForKey: WTPWindowVisible] boolValue],
           "Q-B-0207 the Dock is shown after the application is activated again")
    }

    ShSh(@"pkill -9 -u $(id -u) -x TextEdit; pkill -9 -u $(id -u) -x Todo", NULL);
  END_SET("dock")

  [pool release];
  return 0;
}
