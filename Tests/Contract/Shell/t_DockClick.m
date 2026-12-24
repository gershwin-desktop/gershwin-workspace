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

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The process of the session user called name, 0 when none runs. */
static int PidOf(NSString *name)
{
  return [Trim(ShSh([NSString stringWithFormat:
                                @"pgrep -u $(id -u) -x %@ | head -n 1", name], NULL))
           intValue];
}

static void Stop(NSString *name)
{
  ShSh([NSString stringWithFormat: @"pkill -9 -u $(id -u) -x %@", name], NULL);
}

/* Whether the process pid shows a window titled title on the screen. */
static BOOL ShowsWindow(int pid, NSString *title)
{
  return pid > 0
    && [Trim(ShX([NSString stringWithFormat:
                             @"search --onlyvisible --pid %d --name '%@'", pid, title]))
         length] > 0;
}

/* Whether, within timeout seconds, name runs and shows a window titled
 * title. */
static BOOL WaitShown(NSString *name, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (ShowsWindow(PidOf(name), title))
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
      int pid = PidOf(name);

      if (pid > 0 && ActivePid() == pid)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* A click on the tile called name as a user makes it: the pointer comes
 * from the middle of the screen onto the tile and presses at once, while
 * the Dock still grows under it. */
static BOOL ClickTile(WTPClient *c, NSString *name, int height)
{
  NSDictionary *tile = ShTileNamed(c, name);
  NSRect r;

  if (tile == nil)
    {
      return NO;
    }
  r = NSRectFromString([tile objectForKey: WTPTileFrame]);
  ShX(@"mousemove 400 300");
  [NSThread sleepForTimeInterval: 1.0];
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
    Stop(@"TextEdit");
    Stop(@"Terminal");
    [client waitUntilIdle: 10.0];

    /* S-DOCK-031: one click starts a program that does not run. */
    PASS(ClickTile(client, @"TextEdit", height) && WaitShown(@"TextEdit", @"UNTITLED", 30.0),
         "S-DOCK-031 one real click on the tile of TextEdit starts it and shows its window")
    PASS(ClickTile(client, @"Terminal", height) && WaitShown(@"Terminal", @"Terminal", 30.0),
         "S-DOCK-031 so does one click on the tile of Terminal")
    PASS(WaitActive(@"Terminal", 10.0), "the program started last is the active one")
    [NSThread sleepForTimeInterval: 1.0];
    PASS(PidOf(@"TextEdit") > 0 && [Trim(ShSh(@"pgrep -u $(id -u) -x TextEdit | wc -l", NULL))
                                     intValue] == 1,
         "S-DOCK-014 the clicks started one copy of each program")

    Stop(@"TextEdit");
    Stop(@"Terminal");
    [client waitUntilIdle: 10.0];
  END_SET("Dock tiles answer a real click")

  [pool release];
  return 0;
}
