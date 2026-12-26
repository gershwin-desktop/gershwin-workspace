/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockClickBusy.m - one click on a Dock tile answers at once, whatever
 * happened just before (S-DOCK-031, S-DOCK-014, S-EXT-107): right after
 * the Workspace tile opened a viewer, while a viewer or another program
 * is active, on the tile of a running program and on the Trash.  The
 * pointer comes onto the tile and presses at once, with no rest before,
 * as a user's click does.
 *
 * The viewer the Workspace tile opens shows the top folder of the startup
 * disk.  Where a folder there is a Git working tree (on a Gershwin system
 * /Developer is one), the tree is counted and watched for changes, which
 * visits every folder of it; done on the main thread, that held up the
 * clicks for seconds and the user clicked a second time.
 *
 * A click that comes right after the pointer jumped along the magnified
 * Dock, before the Dock followed it, takes the tile drawn under it, and
 * the click leaves the Dock's window of the dock type (S-DOCK-001).
 *
 * Clicks are X pointer events sent with xdotool and results are read from
 * the X side.  Nothing is asked of the application between a click and
 * the check of what it did, as that would wait for it as the click does. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static int height;

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The frame of the tile whose name starts with name once the Dock rests:
 * it shrinks back for a moment after the pointer left it.  The old
 * application names the tile of a running program with more than its
 * name. */
static NSRect SettledFrame(WTPClient *c, NSString *name)
{
  NSRect r = NSZeroRect, was;
  int i;

  ShX(@"mousemove 400 300");
  for (i = 0; i < 20; i++)
    {
      NSArray *tiles = ShTiles(c);
      NSDictionary *tile = nil;
      NSUInteger j;

      for (j = 0; j < [tiles count] && tile == nil; j++)
        {
          if ([[[tiles objectAtIndex: j] objectForKey: WTPTileName] hasPrefix: name])
            {
              tile = [tiles objectAtIndex: j];
            }
        }
      was = r;
      if (tile == nil)
        {
          return NSZeroRect;
        }
      r = NSRectFromString([tile objectForKey: WTPTileFrame]);
      if (i > 0 && NSEqualRects(r, was))
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  return r;
}

/* One click in the middle of frame, the pointer coming from the middle of
 * the screen where it waited for the Dock to come to rest; NO when there
 * is no such tile.  The pointer goes back there at once. */
static BOOL Click(NSRect frame)
{
  if (NSIsEmptyRect(frame))
    {
      return NO;
    }
  ShX([NSString stringWithFormat: @"mousemove 400 300 sleep 0.6 "
                                  @"mousemove %d %d mousedown 1 sleep 0.05 mouseup 1 "
                                  @"mousemove 400 300",
                                  (int)NSMidX(frame), height - (int)NSMidY(frame)]);
  return YES;
}

/* The frame the tile whose name starts with name has now, NSZeroRect
 * when there is none. */
static NSRect FrameNow(WTPClient *c, NSString *name)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      NSDictionary *tile = [tiles objectAtIndex: i];

      if ([[tile objectForKey: WTPTileName] hasPrefix: name])
        {
          return NSRectFromString([tile objectForKey: WTPTileFrame]);
        }
    }
  return NSZeroRect;
}

/* The name of the tile at point now, @"" when there is none. */
static NSString *TileAt(WTPClient *c, NSPoint point)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      NSDictionary *tile = [tiles objectAtIndex: i];

      if (NSPointInRect(point, NSRectFromString([tile objectForKey: WTPTileFrame])))
        {
          return [tile objectForKey: WTPTileName];
        }
    }
  return @"";
}

/* The window types the Dock's windows have on the X side. */
static NSString *DockType(void)
{
  return ShSh([NSString stringWithFormat: @"export DISPLAY=%@; for w in $(xdotool search "
                         "--onlyvisible --name '^Dock$'); do xprop -id $w _NET_WM_WINDOW_TYPE; done",
                         ShDisplay()], NULL);
}

/* The pointer rests at point, on the screen's own coordinates, until the
 * Dock has grown about it. */
static void Rest(NSPoint point)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d", (int)point.x, height - (int)point.y]);
  [NSThread sleepForTimeInterval: 0.8];
}

/* Whether name runs within timeout seconds: the launch starts the
 * process at once, while its window can take long to come. */
static BOOL WaitRunning(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (ShPidOf(name) > 0)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The process whose window is the active one, 0 when none is. */
static int ActivePid(void)
{
  return [Trim(ShX(@"getactivewindow getwindowpid")) intValue];
}

static NSString *ActiveName(void)
{
  return Trim(ShX(@"getactivewindow getwindowname"));
}

/* Whether a shown window of name is the active one within timeout
 * seconds: a program starting can be active for a moment before its
 * window comes and takes the focus again. */
static BOOL WaitActive(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      int pid = ShPidOf(name);
      NSString *shown = pid > 0
        ? Trim(ShX([NSString stringWithFormat: @"search --onlyvisible --pid %d --name .", pid]))
        : @"";

      if ([shown length] > 0 && ActivePid() == pid)
        {
          [NSThread sleepForTimeInterval: 0.5];
          return ActivePid() == pid;
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Whether the viewer titled title is active within timeout seconds. */
static BOOL WaitActiveViewer(NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if ([ActiveName() isEqualToString: title])
        {
          [NSThread sleepForTimeInterval: 0.5];
          return [ActiveName() isEqualToString: title];
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("one click on a Dock tile answers at once")
    NSString *geometry, *disk;
    NSArray *tiles;
    NSRect workspace, textEdit, terminal, trash;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = Trim(ShX(@"getdisplaygeometry"));
    if ([geometry length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    if (ShTileNamed(client, @"TextEdit") == nil || ShTileNamed(client, @"Terminal") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit and Terminal tiles")
      }
    ShStopProgram(@"TextEdit", 10.0);
    ShStopProgram(@"Terminal", 10.0);
    [client waitUntilIdle: 10.0];

    /* The tiles are found where they rest, before any click: asking for
     * them later could wait for the application as a click does.  The
     * running mark a launch adds moves no tile. */
    tiles = ShTiles(client);
    workspace = SettledFrame(client, [[tiles objectAtIndex: 0] objectForKey: WTPTileName]);
    textEdit = SettledFrame(client, @"TextEdit");
    terminal = SettledFrame(client, @"Terminal");
    trash = SettledFrame(client, @"Trash");

    /* S-DOCK-031: the first tile opens a viewer of the startup disk. */
    PASS(Click(workspace), "the Workspace tile is clicked")
    [NSThread sleepForTimeInterval: 0.4];

    /* S-DOCK-031, S-EXT-107: a second after, the viewer counts the Git
     * trees it shows; one click on TextEdit starts it all the same. */
    PASS(Click(textEdit) && WaitRunning(@"TextEdit", 1.0),
         "S-DOCK-031 one click on TextEdit a second after a viewer opened starts it at once")
    [client waitUntilIdle: 30.0];
    disk = [[[ShWindowsOfKind(client, WTPKindViewer) lastObject]
              objectForKey: WTPWindowTitle] description];
    PASS(disk != nil, "the Workspace tile opened a viewer (%s)", WTPStr(disk))
    PASS(WaitActive(@"TextEdit", 30.0), "TextEdit comes up and is active")

    /* S-DOCK-031: while a program is active, one click on the Workspace
     * tile brings its viewer forward. */
    PASS(Click(workspace) && WaitActiveViewer(disk, 5.0),
         "S-DOCK-031 one click on the Workspace tile while TextEdit is active "
         "makes the viewer active (%s is)", [ActiveName() UTF8String])

    /* S-DOCK-031: while a viewer is active, one click starts a program. */
    PASS(Click(terminal) && WaitRunning(@"Terminal", 2.0),
         "S-DOCK-031 one click on Terminal while a viewer is active starts it")
    PASS(WaitActive(@"Terminal", 30.0), "Terminal comes up and is active")

    /* S-DOCK-014: one click on the tile of a running program makes it
     * the active one. */
    PASS(Click(textEdit) && WaitActive(@"TextEdit", 5.0),
         "S-DOCK-014 one click on the tile of the running TextEdit makes it active")

    /* S-DOCK-031: one click on the Trash while a program is active opens
     * the Trash. */
    PASS(Click(trash) && WaitActiveViewer(@"Trash", 5.0),
         "S-DOCK-031 one click on the Trash while TextEdit is active opens it (%s is active)",
         [ActiveName() UTF8String])

    /* Later tests find the desktop as it was. */
    ShStopProgram(@"TextEdit", 10.0);
    ShStopProgram(@"Terminal", 10.0);
    [client waitUntilIdle: 30.0];
    ShCloseViewersUnder(client, @"/");
  END_SET("one click on a Dock tile answers at once")

  START_SET("one click right after a fast move along the magnified Dock")
    NSArray *tiles;
    NSRect rest, grown;
    NSPoint target, from = NSZeroPoint;
    NSString *there = @"", *type;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil || height == 0)
      {
        SKIP("no application answers on WorkspaceTestProtocol or no display")
      }
    if (ShTileNamed(client, @"TextEdit") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit tile")
      }
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];

    /* The point is where the TextEdit tile is drawn while the pointer
     * rests on it. */
    rest = SettledFrame(client, @"TextEdit");
    target = NSMakePoint(NSMidX(rest), NSMidY(rest));
    Rest(target);
    grown = FrameNow(client, @"TextEdit");
    if (!NSPointInRect(target, grown))
      {
        target = NSMakePoint(NSMidX(grown), NSMidY(grown));
      }

    /* The pointer starts where the Dock, grown about it, has another tile
     * or none at that point, so a press tested against the layout of the
     * pointer's last place misses. */
    tiles = ShTiles(client);
    for (i = 0; i < [tiles count]; i++)
      {
        NSRect frame = NSRectFromString([[tiles objectAtIndex: i] objectForKey: WTPTileFrame]);
        NSPoint at = NSMakePoint(NSMidX(frame), NSMidY(frame));

        if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] hasPrefix: @"TextEdit"])
          {
            continue;
          }
        Rest(at);
        there = TileAt(client, target);
        from = at;
        if (![there hasPrefix: @"TextEdit"])
          {
            break;
          }
      }
    PASS(!NSEqualPoints(from, NSZeroPoint), "the pointer rests on another tile first")
    Rest(from);

    /* S-DOCK-031: the pointer jumps there and presses at once, before the
     * Dock could follow it. */
    ShX([NSString stringWithFormat: @"mousemove %d %d mousedown 1 sleep 0.05 mouseup 1",
                                    (int)target.x, height - (int)target.y]);
    /* The old application tests the press against the tiles of the last
     * place too and misses it. */
    WTP_PASS_FIXED(WaitRunning(@"TextEdit", 2.0), "S-DOCK-031",
                   "one click on TextEdit right after a jump along the magnified Dock "
                   "starts it (the Dock grown about the last place had '%s' there)",
                   [there UTF8String]);
    /* S-DOCK-001: the press ordered the Dock front while the application
     * was active; it stays the Dock, not a dialog the window manager may
     * decorate or focus. */
    type = DockType();
    PASS([type rangeOfString: @"_NET_WM_WINDOW_TYPE_DOCK"].location != NSNotFound,
         "S-DOCK-001 the Dock's window is still of the dock type after the click (%s)",
         WTPStr(type))
    ShX(@"mousemove 400 300");

    /* Later tests find the desktop as it was.  A click that took the tile
     * the Dock had there before it followed the pointer may have opened a
     * viewer of the startup disk; left open it covers the desktop, and the
     * next test's drags off desktop icons would start in it instead. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 30.0];
    ShCloseViewersUnder(client, @"/");
    PASS([client windowForPath: @"/"] == nil, "the test leaves no viewer of the startup disk open")
  END_SET("one click right after a fast move along the magnified Dock")

  [pool release];
  return 0;
}
