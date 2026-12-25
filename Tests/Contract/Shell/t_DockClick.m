/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockClick.m - Dock tiles answer a real click of the pointer
 * (S-DOCK-031, S-DOCK-014).  The test protocol could open a tile without
 * the pointer, which would miss what a user's click does: the tiles grow
 * under a pointer that has just arrived, and the click comes at once.  So
 * every click here is an X pointer event sent with xdotool, one chain per
 * gesture, and the result is read from the X side: the process that runs
 * and the window that is shown and active. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

/* What a GNUstep application answers on the name it serves. */
@protocol DCApplication
- (void)hide:(id)sender;
@end

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The windows of the process pid titled title that are on the screen: a
 * minimized window stays mapped under some window managers, so the state
 * the window manager gives it decides. */
static NSArray *ShownWindows(int pid, NSString *title)
{
  NSMutableArray *shown = [NSMutableArray array];
  NSString *out;
  NSArray *ids;
  NSUInteger i;

  if (pid <= 0)
    {
      return shown;
    }
  out = Trim(ShX([NSString stringWithFormat: @"search --onlyvisible --pid %d --name '%@'",
                                             pid, title]));
  ids = [out length] > 0 ? [out componentsSeparatedByString: @"\n"] : [NSArray array];
  for (i = 0; i < [ids count]; i++)
    {
      NSString *state = ShSh([NSString stringWithFormat:
                                         @"DISPLAY=%@ xprop -id %@ WM_STATE _NET_WM_STATE",
                                         ShDisplay(), [ids objectAtIndex: i]], NULL);

      if ([state rangeOfString: @"Normal"].location != NSNotFound
          && [state rangeOfString: @"_NET_WM_STATE_HIDDEN"].location == NSNotFound)
        {
          [shown addObject: [ids objectAtIndex: i]];
        }
    }
  return shown;
}

static BOOL ShowsWindow(int pid, NSString *title)
{
  return [ShownWindows(pid, title) count] > 0;
}

/* Whether, within timeout seconds, name runs and shows a window titled
 * title. */
static BOOL WaitShown(NSString *name, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (ShowsWindow(ShPidOf(name), title))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The process whose window is the active one, 0 when none is. */
static int ActivePid(void)
{
  return [Trim(ShX(@"getactivewindow getwindowpid")) intValue];
}

static BOOL WaitActive(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      int pid = ShPidOf(name);

      if (pid > 0 && ActivePid() == pid)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* name hides itself, as its Hide command does. */
static BOOL HideItself(NSString *name)
{
  BOOL done = NO;

  NS_DURING
    {
      id app = [NSConnection rootProxyForConnectionWithRegisteredName: name host: @""];

      [app setProtocolForProxy: @protocol(DCApplication)];
      [(id<DCApplication>)app hide: nil];
      done = (app != nil);
    }
  NS_HANDLER
    done = NO;
  NS_ENDHANDLER
  return done;
}

static BOOL WaitHidden(int pid, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (!ShowsWindow(pid, title))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The tile whose name starts with name, nil when there is none. */
static NSDictionary *TileStarting(WTPClient *c, NSString *name)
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

static NSNumber *DockNumber(WTPClient *c)
{
  return [[ShWindowsOfKind(c, WTPKindDock) lastObject] objectForKey: WTPWindowNumber];
}

/* The frame of the tile called name once the Dock rests: it is still
 * shrinking back from the last click for a moment after the pointer left
 * it, and a frame read then can put the point on the tile beside it.
 * NSZeroRect when there is no such tile. */
static NSRect SettledFrame(WTPClient *c, NSString *name)
{
  NSRect r = NSZeroRect, was;
  int i;

  for (i = 0; i < 20; i++)
    {
      was = r;
      /* The old application names the tile of a running program with
       * more than its name. */
      if (TileStarting(c, name) == nil)
        {
          return NSZeroRect;
        }
      r = NSRectFromString([TileStarting(c, name) objectForKey: WTPTileFrame]);
      if (i > 0 && NSEqualRects(r, was))
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  return r;
}

static NSString *TileCentre(WTPClient *c, NSString *name)
{
  NSRect r = SettledFrame(c, name);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

/* The titles of the menu of the tile called name. */
static NSArray *TileMenu(WTPClient *c, NSString *name)
{
  NSArray *items = ShPlain([c.app contextMenuItemsAtPoint: TileCentre(c, name)
                                                 inWindow: DockNumber(c)]);
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      id title = [[items objectAtIndex: i] objectForKey: WTPMenuTitle];

      if (title != nil)
        {
          [titles addObject: title];
        }
    }
  return titles;
}

static BOOL ChooseInTileMenu(WTPClient *c, NSString *name, NSString *item)
{
  return [WTPClient succeeded: [c.app performContextMenuItem: item
                                                     atPoint: TileCentre(c, name)
                                                    inWindow: DockNumber(c)]];
}

/* A click on the tile called name as a user makes it: the pointer comes
 * from the middle of the screen onto the tile and presses at once, while
 * the Dock still grows under it. */
static BOOL ClickTile(WTPClient *c, NSString *name, int height)
{
  NSRect r;

  /* The tile is found where it rests. */
  ShX(@"mousemove 400 300");
  [NSThread sleepForTimeInterval: 1.0];
  r = SettledFrame(c, name);
  if (NSIsEmptyRect(r))
    {
      return NO;
    }
  ShX([NSString stringWithFormat:
                  @"mousemove %d %d mousedown 1 sleep 0.1 mouseup 1",
                  (int)NSMidX(r), height - (int)NSMidY(r)]);
  [NSThread sleepForTimeInterval: 0.5];
  ShX(@"mousemove 400 300");
  return YES;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Dock tiles answer a real click")
    NSString *geometry;
    int height;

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

    /* S-DOCK-031: one click starts a program that does not run. */
    PASS(ClickTile(client, @"TextEdit", height) && WaitShown(@"TextEdit", @"UNTITLED", 30.0),
         "S-DOCK-031 one real click on the tile of TextEdit starts it and shows its window")
    PASS(ClickTile(client, @"Terminal", height) && WaitShown(@"Terminal", @"Terminal", 30.0),
         "S-DOCK-031 so does one click on the tile of Terminal")
    PASS(WaitActive(@"Terminal", 10.0), "the program started last is the active one")
    [NSThread sleepForTimeInterval: 1.0];
    PASS([ShLivePids(@"TextEdit") count] == 1,
         "S-DOCK-014 the clicks started one copy of each program")

    /* S-DOCK-014: a click on the tile of a running program brings it
     * forward and starts no second copy. */
    PASS(ClickTile(client, @"TextEdit", height) && WaitActive(@"TextEdit", 10.0),
         "S-DOCK-014 a click on the tile of the running TextEdit makes it the active program")
    PASS(ClickTile(client, @"Terminal", height) && WaitActive(@"Terminal", 10.0),
         "S-DOCK-014 and a click on the tile of Terminal brings Terminal back")

    /* A program that hid itself shows its windows again. */
    {
      int pid = ShPidOf(@"TextEdit");

      PASS(HideItself(@"TextEdit") && WaitHidden(pid, @"UNTITLED", 10.0),
           "TextEdit hides itself")
      ClickTile(client, @"TextEdit", height);
      PASS(WaitShown(@"TextEdit", @"UNTITLED", 10.0) && WaitActive(@"TextEdit", 10.0),
           "S-DOCK-031 a click on the tile of a hidden program unhides it and makes it active")
    }

    /* A program whose only window is minimized gets it back. */
    {
      int pid = ShPidOf(@"TextEdit");
      NSArray *shown = ShownWindows(pid, @"UNTITLED");
      int i;

      /* Just after it was unhidden the window manager can still be giving
       * the window its state back; it is minimized once it is shown. */
      for (i = 0; i < 30 && [shown count] == 0; i++)
        {
          [NSThread sleepForTimeInterval: 0.3];
          shown = ShownWindows(pid, @"UNTITLED");
        }
      if ([shown count] > 0)
        {
          ShX([NSString stringWithFormat: @"windowminimize %@", [shown objectAtIndex: 0]]);
        }
      PASS([shown count] > 0 && WaitHidden(pid, @"UNTITLED", 10.0),
           "the window of TextEdit is minimized")
      ClickTile(client, @"Terminal", height);
      WaitActive(@"Terminal", 10.0);
      ClickTile(client, @"TextEdit", height);
      WTP_PASS_FIXED(WaitShown(@"TextEdit", @"UNTITLED", 10.0) && WaitActive(@"TextEdit", 10.0),
                     "S-DOCK-031",
                     "a click on the tile of a program with only minimized windows restores one");
    }

    /* S-DOCK-032: Hide, Show and Quit of the tile's menu reach the
     * program. */
    {
      int pid = ShPidOf(@"TextEdit");
      NSDate *deadline;
      BOOL shown, chosen;

      /* The old application's Hide does not always take away the windows of
       * a program here. */
      /* Just restored, the window can be out of the list of shown ones
       * for a moment (Debian at 0de4963c, 60 ms after it was found). */
      shown = WaitShown(@"TextEdit", @"UNTITLED", 5.0);
      chosen = shown && ChooseInTileMenu(client, @"TextEdit", @"Hide");
      WTP_PASS_FIXED(chosen && WaitHidden(pid, @"UNTITLED", 10.0),
                     "S-DOCK-032", "Hide in the tile's menu hides TextEdit (shown %d, chosen %d)",
                     shown, chosen);
      [client waitUntilIdle: 10.0];
      WTP_PASS_FIXED([TileMenu(client, @"TextEdit") containsObject: @"Show"],
                     "S-DOCK-032", "the menu of the hidden program offers Show (%s)",
                     WTPStr(TileMenu(client, @"TextEdit")));
      WTP_PASS_FIXED(ChooseInTileMenu(client, @"TextEdit", @"Show")
                       && WaitShown(@"TextEdit", @"UNTITLED", 10.0),
                     "S-DOCK-032", "Show shows its window again");
      [client waitUntilIdle: 10.0];
      PASS(ChooseInTileMenu(client, @"TextEdit", @"Quit"),
           "S-DOCK-032 Quit is chosen in the tile's menu")
      deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
      while (ShPidOf(@"TextEdit") == pid && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.3];
        }
      PASS(ShPidOf(@"TextEdit") != pid, "S-DOCK-032 TextEdit quits")
    }

    ShStopProgram(@"TextEdit", 10.0);
    ShStopProgram(@"Terminal", 10.0);
    [client waitUntilIdle: 10.0];
  END_SET("Dock tiles answer a real click")

  [pool release];
  return 0;
}
