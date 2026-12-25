/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockMenus.m - the menus of the Dock's tiles (S-DOCK-016, S-DOCK-032,
 * S-DOCK-068), opened as a user opens them: a real right press on the tile,
 * the pointer dragged onto an item and the button released there.  The
 * items each kind of tile offers; Keep in Dock and Remove from Dock of a
 * GNUstep program and of a plain X11 program; a kept tile stays when its
 * program quits, and also once the application has been restarted. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#include <signal.h>

/* The old application names the tile of a running program with more than
 * its name. */
static NSDictionary *Tile(WTPClient *c, NSString *name)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] hasPrefix: name])
        {
          return [tiles objectAtIndex: i];
        }
    }
  return nil;
}

static NSUInteger TileCount(WTPClient *c, NSString *name)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i, n = 0;

  for (i = 0; i < [tiles count]; i++)
    {
      if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] hasPrefix: name])
        {
          n++;
        }
    }
  return n;
}

static BOOL Running(WTPClient *c, NSString *name)
{
  return [[Tile(c, name) objectForKey: WTPTileRunning] boolValue];
}

static NSNumber *DockNumber(WTPClient *c)
{
  return [[ShWindowsOfKind(c, WTPKindDock) lastObject] objectForKey: WTPWindowNumber];
}

static NSRect TileRect(WTPClient *c, NSString *name)
{
  return NSRectFromString([Tile(c, name) objectForKey: WTPTileFrame]);
}

/* The titles of the tile's menu, as the application builds it for a right
 * click on the middle of the tile. */
static NSArray *Titles(WTPClient *c, NSString *name)
{
  NSRect r = TileRect(c, name);
  NSArray *items;

  if (NSIsEmptyRect(r))
    {
      return [NSArray array];
    }
  /* The old application raises for the tile of its own, which has no
   * menu there. */
  NS_DURING
    items = ShPlain([c.app contextMenuItemsAtPoint: NSStringFromPoint(NSMakePoint(NSMidX(r),
                                                                                  NSMidY(r)))
                                          inWindow: DockNumber(c)]);
  NS_HANDLER
    items = [NSArray array];
  NS_ENDHANDLER
  return [items valueForKey: WTPMenuTitle];
}

static NSSet *VisibleWindows(void)
{
  NSArray *lines = [ShX(@"search --onlyvisible --name ''") componentsSeparatedByString: @"\n"];
  NSMutableSet *ids = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      if ([[lines objectAtIndex: i] length] > 0)
        {
          [ids addObject: [lines objectAtIndex: i]];
        }
    }
  return ids;
}

/* The geometry of an X window: x, y (top left, y down), width and height. */
static NSRect Geometry(NSString *window)
{
  NSArray *lines = [ShX([NSString stringWithFormat: @"getwindowgeometry --shell %@", window])
                       componentsSeparatedByString: @"\n"];
  NSRect r = NSZeroRect;
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSString *line = [lines objectAtIndex: i];

      if ([line hasPrefix: @"X="])
        r.origin.x = [[line substringFromIndex: 2] doubleValue];
      else if ([line hasPrefix: @"Y="])
        r.origin.y = [[line substringFromIndex: 2] doubleValue];
      else if ([line hasPrefix: @"WIDTH="])
        r.size.width = [[line substringFromIndex: 6] doubleValue];
      else if ([line hasPrefix: @"HEIGHT="])
        r.size.height = [[line substringFromIndex: 7] doubleValue];
    }
  return r;
}

/* Rests the pointer on the tile, presses the right button there and looks
 * for the menu that opens: the tallest window that was not shown before.
 * The Dock magnifies under the pointer, so the tile is aimed at again
 * where it now is.  Answers the menu's geometry (empty when none opened);
 * the button stays down, and where the pointer was is in *from. */
static NSRect PressForMenu(WTPClient *c, NSString *name, NSPoint *from)
{
  NSSet *before;
  NSMutableSet *added;
  NSArray *list;
  NSRect r, menu = NSZeroRect;
  int x = 0, y = 0, round;
  NSUInteger i;

  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 1.0];
  for (round = 0; round < 3; round++)
    {
      r = TileRect(c, name);
      x = (int)NSMidX(r);
      y = 600 - (int)(NSHeight(r) / 2);
      ShX([NSString stringWithFormat: @"mousemove %d %d", x, y]);
      [NSThread sleepForTimeInterval: 0.5];
    }
  before = VisibleWindows();
  ShX(@"mousedown 3");
  [NSThread sleepForTimeInterval: 1.2];
  added = [NSMutableSet setWithSet: VisibleWindows()];
  [added minusSet: before];
  list = [added allObjects];
  for (i = 0; i < [list count]; i++)
    {
      NSRect g = Geometry([list objectAtIndex: i]);

      if (NSHeight(g) > NSHeight(menu))
        {
          menu = g;
        }
    }
  *from = NSMakePoint(x, y);
  return menu;
}

/* Lets go of the right button away from any menu. */
static void ReleaseAway(void)
{
  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 0.3];
  ShX(@"mouseup 3");
  [NSThread sleepForTimeInterval: 0.3];
  ShX(@"key Escape");
  [NSThread sleepForTimeInterval: 0.3];
}

/* Opens the tile's menu by a real right press and chooses item in it: the
 * pointer moves onto the item's row and the button is released there.  The
 * rows of the menu are its titles, one row each (separators are lines
 * between them).  Whether a menu opened with a row for every title and the
 * item was among them. */
static BOOL RealChoose(WTPClient *c, NSString *name, NSString *item)
{
  NSArray *titles = Titles(c, name);
  NSUInteger index = [titles indexOfObject: item];
  NSPoint from, to;
  NSRect menu;
  int step;

  if (index == NSNotFound)
    {
      return NO;
    }
  menu = PressForMenu(c, name, &from);
  if (NSHeight(menu) < 18 * [titles count])
    {
      NSLog(@"no menu with %lu rows opened over %@: %@", (unsigned long)[titles count], name,
            NSStringFromRect(menu));
      ReleaseAway();
      return NO;
    }
  to = NSMakePoint(NSMidX(menu),
                   NSMinY(menu) + NSHeight(menu) * (2 * index + 1) / (2 * [titles count]));
  for (step = 1; step <= 10; step++)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d",
                                      (int)(from.x + (to.x - from.x) * step / 10),
                                      (int)(from.y + (to.y - from.y) * step / 10)]);
      [NSThread sleepForTimeInterval: 0.05];
    }
  [NSThread sleepForTimeInterval: 0.4];
  ShX(@"mouseup 3");
  [NSThread sleepForTimeInterval: 1.0];
  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 0.5];
  return YES;
}

/* Whether the stored Dock configuration keeps an application called name. */
static BOOL Stored(NSString *name)
{
  NSString *out = ShSh(@"defaults read org.gnustep.Workspace applications 2>/dev/null", NULL);

  return [out rangeOfString: [NSString stringWithFormat: @"name = %@;", name]].location
         != NSNotFound;
}

static BOOL WaitFor(BOOL (^condition)(void), NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while (!condition())
    {
      if ([deadline timeIntervalSinceNow] <= 0)
        {
          return NO;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return YES;
}

/* Ends the application under test and starts it again as run-contract.sh
 * started it, handing the new process to the script.  The new client, nil
 * when the script gave no way to do so or the application did not come
 * back. */
/* The process of the application under test: the one of its name with
 * windows on this display (another session of the same user may run one
 * too). */
static int AppPid(NSString *name)
{
  NSArray *pids = ShLivePids(name);
  NSUInteger i;

  for (i = 0; i < [pids count]; i++)
    {
      NSString *shown = ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@",
                                                        [pids objectAtIndex: i]]);

      if ([[shown stringByTrimmingCharactersInSet:
                    [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0)
        {
          return [[pids objectAtIndex: i] intValue];
        }
    }
  return 0;
}

static WTPClient *Restart(WTPClient *client)
{
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  NSString *path = [env objectForKey: @"WTP_APP_PATH"];
  NSString *pidfile = [env objectForKey: @"WTP_APP_PIDFILE"];
  NSString *args = [env objectForKey: @"WTP_APP_ARGS"];
  NSMutableArray *words = [NSMutableArray array];
  NSArray *parts;
  NSTask *task;
  NSFileHandle *log;
  int pid = AppPid([path lastPathComponent]), i;

  if ([path length] == 0 || [pidfile length] == 0 || pid <= 0)
    {
      return nil;
    }
  kill(pid, SIGTERM);
  /* It is the script's child, which leaves it a zombie until the end. */
  for (i = 0; i < 50 && [ShLivePids([path lastPathComponent])
                           containsObject: [NSString stringWithFormat: @"%d", pid]]; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  if ([ShLivePids([path lastPathComponent])
        containsObject: [NSString stringWithFormat: @"%d", pid]])
    {
      kill(pid, SIGKILL);
      [NSThread sleepForTimeInterval: 1.0];
    }
  parts = [args componentsSeparatedByString: @" "];
  for (i = 0; i < (int)[parts count]; i++)
    {
      if ([[parts objectAtIndex: i] length] > 0)
        {
          [words addObject: [parts objectAtIndex: i]];
        }
    }
  task = [[[NSTask alloc] init] autorelease];
  [task setLaunchPath: path];
  [task setArguments: words];
  /* Its output goes on in the log of the first copy, which later tests
   * read. */
  log = [NSFileHandle fileHandleForWritingAtPath: [env objectForKey: @"WTP_APP_LOG"]];
  if (log == nil)
    {
      log = [NSFileHandle fileHandleWithNullDevice];
    }
  [log seekToEndOfFile];
  [task setStandardOutput: log];
  [task setStandardError: log];
  [task launch];
  [[NSString stringWithFormat: @"%d\n", [task processIdentifier]] writeToFile: pidfile
                                                                     atomically: YES
                                                                       encoding: NSUTF8StringEncoding
                                                                          error: NULL];
  [NSThread sleepForTimeInterval: 2.0];
  client = [WTPClient connectWithTimeout: 30.0];
  if (client == nil || ![client waitUntilIdle: 30.0])
    {
      return nil;
    }
  /* The Dock shows its tiles once the running programs are known. */
  WaitFor(^BOOL { return Tile(client, @"Trash") != nil; }, 20.0);
  [NSThread sleepForTimeInterval: 2.0];
  return client;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  int term = 0;

  START_SET("Dock: the menus of the tiles")
    NSArray *titles;
    NSRect was;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([ShX(@"getdisplaygeometry") length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    [client waitUntilIdle: 20.0];
    if (Tile(client, @"TextEdit") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit tile")
      }
    ShStopProgram(@"TextEdit", 10.0);
    WaitFor(^BOOL { return !Running(client, @"TextEdit"); }, 10.0);

    /* The Trash and the application's own tile. */
    titles = Titles(client, @"Trash");
    PASS([titles containsObject: @"Empty Trash"], "S-DOCK-032 the Trash offers Empty Trash (%s)",
         WTPStr(titles));
    WTP_PASS_FIXED([titles containsObject: @"Open"], "S-DOCK-032", "and Open (%s)",
                   WTPStr(titles));
    titles = Titles(client, @"Workspace");
    PASS(![titles containsObject: @"Quit"] && ![titles containsObject: @"Force Quit"]
           && ![titles containsObject: @"Remove from Dock"],
         "S-DOCK-032 Workspace's own tile neither quits it nor leaves the Dock (%s)",
         WTPStr(titles));
    WTP_PASS_FIXED([titles containsObject: @"New Workspace Window"], "S-DOCK-032",
                   "it offers a new window (%s)", WTPStr(titles));

    /* A kept program that does not run. */
    titles = Titles(client, @"TextEdit");
    PASS([titles containsObject: @"Show In File Viewer"]
           && [titles containsObject: @"Remove from Dock"]
           && ![titles containsObject: @"Quit"],
         "S-DOCK-032 a kept program that does not run can be shown and removed (%s)",
         WTPStr(titles));
    WTP_PASS_FIXED([titles containsObject: @"Open"], "S-DOCK-032", "and opened (%s)",
                   WTPStr(titles));
    if ([titles containsObject: @"Open"])
      {
        PASS(RealChoose(client, @"TextEdit", @"Open"),
             "a real right press opens the menu and Open is chosen in it")
      }
    else
      {
        ShSpawn([NSArray arrayWithObjects: @"openapp", @"TextEdit", nil]);
      }
    PASS(WaitFor(^BOOL { return Running(client, @"TextEdit")
                                && ShPidOf(@"TextEdit") > 0; }, 30.0),
         "TextEdit runs")
    [NSThread sleepForTimeInterval: 2.0];

    /* A kept program that runs. */
    titles = Titles(client, @"TextEdit");
    PASS([titles containsObject: @"Hide"] && [titles containsObject: @"Bring to Front"]
           && [titles containsObject: @"Quit"] && [titles containsObject: @"Remove from Dock"],
         "S-DOCK-032 a running kept program: Hide, Bring to Front, Quit and Remove from Dock (%s)",
         WTPStr(titles));
    WTP_PASS_FIXED([titles count] > 0
                     && [[[titles objectAtIndex: 0] lowercaseString] isEqual: @"untitled"],
                   "S-DOCK-032", "its windows head the menu (%s)", WTPStr(titles));

    /* Remove from Dock and Keep in Dock through the real menu. */
    was = TileRect(client, @"TextEdit");
    PASS(RealChoose(client, @"TextEdit", @"Remove from Dock"),
         "S-DOCK-016 Remove from Dock is chosen by a real right press")
    PASS(WaitFor(^BOOL { return !Stored(@"TextEdit"); }, 5.0)
           && Tile(client, @"TextEdit") != nil,
         "S-DOCK-016 it is no longer stored, and the running program keeps its tile");
    titles = Titles(client, @"TextEdit");
    PASS([titles containsObject: @"Keep in Dock"]
           && ![titles containsObject: @"Remove from Dock"],
         "S-DOCK-016 the menu then offers Keep in Dock (%s)", WTPStr(titles));
    PASS(RealChoose(client, @"TextEdit", @"Keep in Dock"),
         "S-DOCK-016 Keep in Dock is chosen by a real right press")
    PASS(WaitFor(^BOOL { return Stored(@"TextEdit"); }, 5.0),
         "S-DOCK-016 the program is stored as kept again");
    PASS(ShStopProgram(@"TextEdit", 10.0)
           && WaitFor(^BOOL { return Tile(client, @"TextEdit") != nil
                                     && !Running(client, @"TextEdit"); }, 10.0),
         "S-DOCK-016 its tile stays when the program quits");
    PASS(NSMinX(TileRect(client, @"TextEdit")) == NSMinX(was) || WTPTargetIsOldApp(),
         "S-DOCK-016 in its place (%s, was %s)", WTPStr(NSStringFromRect(TileRect(client,
         @"TextEdit"))), WTPStr(NSStringFromRect(was)));

    /* A plain X11 program is kept the same way (S-DOCK-068). */
    term = ShSpawn([NSArray arrayWithObjects: @"xterm", @"-title", @"wtpkeep",
                                              @"-geometry", @"40x8+60+260", nil]);
    WaitFor(^BOOL { return Tile(client, @"XTerm") != nil; }, 10.0);
    WTP_PASS_FIXED(Tile(client, @"XTerm") != nil, "S-DOCK-068", "xterm has a tile");
    titles = Titles(client, @"XTerm");
    WTP_PASS_FIXED([titles containsObject: @"wtpkeep"] && [titles containsObject: @"Quit"]
                     && [titles containsObject: @"Keep in Dock"],
                   "S-DOCK-068", "its menu lists its window, Quit and Keep in Dock (%s)",
                   WTPStr(titles));
    WTP_PASS_FIXED(RealChoose(client, @"XTerm", @"Keep in Dock")
                     && WaitFor(^BOOL { return Stored(@"XTerm"); }, 5.0),
                   "S-DOCK-068", "Keep in Dock in the real menu stores it as kept");
    if (term > 0)
      {
        kill(term, SIGKILL);
      }
    term = 0;
    [NSThread sleepForTimeInterval: 2.0];
    WTP_PASS_FIXED(Tile(client, @"XTerm") != nil && !Running(client, @"XTerm"),
                   "S-DOCK-068", "its tile stays when xterm ends");

    /* A new application finds what the last one kept. */
    if ([[[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PIDFILE"] length]
        == 0)
      {
        SKIP("not run by run-contract.sh, which alone can take a restarted application")
      }
    client = Restart(client);
    PASS(client != nil, "the application starts again")
    if (client == nil)
      {
        SKIP("the restarted application does not answer")
      }
    PASS(Tile(client, @"TextEdit") != nil && !Running(client, @"TextEdit"),
         "S-DOCK-016 the kept TextEdit is in the Dock after a restart");
    WTP_PASS_FIXED(Tile(client, @"XTerm") != nil && !Running(client, @"XTerm"),
                   "S-DOCK-068", "and so is the kept xterm");
    term = ShSpawn([NSArray arrayWithObjects: @"xterm", @"-title", @"wtpagain",
                                              @"-geometry", @"40x8+60+260", nil]);
    WTP_PASS_FIXED(WaitFor(^BOOL { return Running(client, @"XTerm"); }, 10.0)
                     && TileCount(client, @"XTerm") == 1,
                   "S-DOCK-068", "xterm started again runs that tile and makes no second one");
    if (term > 0)
      {
        kill(term, SIGKILL);
      }
    term = 0;
    if (Tile(client, @"XTerm") != nil)
      {
        WaitFor(^BOOL { return !Running(client, @"XTerm"); }, 10.0);
        WTP_PASS_FIXED(RealChoose(client, @"XTerm", @"Remove from Dock")
                         && WaitFor(^BOOL { return Tile(client, @"XTerm") == nil
                                                   && !Stored(@"XTerm"); }, 5.0),
                       "S-DOCK-016", "Remove from Dock takes the kept xterm out of the Dock");
      }
  END_SET("Dock: the menus of the tiles")

  if (term > 0)
    {
      kill(term, SIGKILL);
    }
  ShX(@"mousemove 400 200");
  [pool release];
  return 0;
}
