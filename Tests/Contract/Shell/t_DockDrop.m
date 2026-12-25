/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockDrop.m - files and folders dragged from the desktop onto the Dock
 * with the real pointer (S-DOCK-001, S-DOCK-039, S-DOCK-040, S-DOCK-041):
 * a folder held beside the Trash opens a place and is kept there, a file
 * dropped on a folder tile goes into it and one dropped on the Trash is
 * trashed.  A drop the toolkit never delivers fails here, unlike a call of
 * the drop methods. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

static NSString *InDesktop(NSString *name)
{
  return [[ShHome() stringByAppendingPathComponent: @"Desktop"]
      stringByAppendingPathComponent: name];
}

static BOOL Exists(NSString *path)
{
  return [[NSFileManager defaultManager] fileExistsAtPath: path];
}

static NSRect TileFrame(WTPClient *c, NSString *name)
{
  return NSRectFromString([ShTileNamed(c, name) objectForKey: WTPTileFrame]);
}

static NSDictionary *DesktopItem(WTPClient *c, NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);
      NSDictionary *item = [d count] > 0
          ? ShItemNamed(c, [[d objectAtIndex: 0] objectForKey: WTPWindowNumber], name) : nil;

      if (item != nil)
        {
          return item;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Carries the desktop item to the point (bottom left origin, 600 high) and
 * keeps the button down there. */
static void CarryTo(WTPClient *c, NSString *name, NSPoint to)
{
  NSRect from = NSRectFromString([DesktopItem(c, name, 10.0) objectForKey: WTPItemIconFrame]);
  int x1 = (int)NSMidX(from), y1 = 600 - (int)NSMidY(from);
  int x2 = (int)to.x, y2 = 600 - (int)to.y;
  int i;

  ShX([NSString stringWithFormat: @"mousemove %d %d", x1, y1]);
  [NSThread sleepForTimeInterval: 0.4];
  ShX(@"mousedown 1");
  [NSThread sleepForTimeInterval: 0.2];
  /* Across to above the place and then straight down, so the drag comes
   * onto the Dock where it is meant and on no other tile first. */
  for (i = 1; i <= 16; i++)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d",
                                      i <= 8 ? x1 + (x2 - x1) * i / 8 : x2,
                                      i <= 8 ? y1 + (300 - y1) * i / 8
                                             : 300 + (y2 - 300) * (i - 8) / 8]);
      [NSThread sleepForTimeInterval: 0.06];
    }
  [NSThread sleepForTimeInterval: 0.6];
}

static void Release(WTPClient *c)
{
  ShX(@"mouseup 1");
  [NSThread sleepForTimeInterval: 0.6];
  ShX(@"mousemove 300 200");
  [NSThread sleepForTimeInterval: 0.8];
  [c waitUntilIdle: 10.0];
}

static BOOL WaitExists(NSString *path, BOOL wanted)
{
  int i;

  for (i = 0; i < 50 && Exists(path) != wanted; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return Exists(path) == wanted;
}

/* The colour of one screen pixel (top left origin). */
static void Pixel(int x, int y, int rgb[3])
{
  NSString *out = ShSh([NSString stringWithFormat:
      @"DISPLAY=%@ import -window root -depth 8 -crop 1x1+%d+%d txt:- | tail -n 1", ShDisplay(), x, y],
      NULL);
  NSRange open = [out rangeOfString: @"("];

  rgb[0] = rgb[1] = rgb[2] = -1;
  if (open.location != NSNotFound)
    {
      NSArray *parts = [[out substringFromIndex: NSMaxRange(open)]
          componentsSeparatedByString: @","];
      int i;

      for (i = 0; i < 3 && i < (int)[parts count]; i++)
        {
          rgb[i] = [[parts objectAtIndex: i] intValue];
        }
    }
}

static void Move(int x, int y)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d", x, y]);
  [NSThread sleepForTimeInterval: 1.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("files dragged onto the Dock")
    NSString *folder, *into, *trashed, *trash, *type;
    NSRect before, held;
    int i;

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
    folder = InDesktop(@"dd-folder");
    into = InDesktop(@"dd-into.txt");
    trashed = InDesktop(@"dd-gone.txt");
    [[NSFileManager defaultManager] createDirectoryAtPath: folder
                              withIntermediateDirectories: YES attributes: nil error: NULL];
    ShWrite(into, @"into\n");
    ShWrite(trashed, @"gone\n");
    [client waitUntilIdle: 10.0];
    ShX(@"mousemove 300 200");
    [NSThread sleepForTimeInterval: 0.8];

    type = ShSh([NSString stringWithFormat: @"export DISPLAY=%@; for w in $(xdotool search "
                           "--onlyvisible --name '^Dock$'); do xprop -id $w _NET_WM_WINDOW_TYPE; done",
                           ShDisplay()], NULL);
    PASS([type rangeOfString: @"_NET_WM_WINDOW_TYPE_DOCK"].location != NSNotFound,
         "S-DOCK-001 the Dock's window is of the dock type (%s)", WTPStr(type))
    /* A drag is offered to a window wherever in it the pointer is, clear
     * or not. */
    {
      NSArray *dock = ShWindowsOfKind(client, WTPKindDock);
      NSRect frame = [dock count] > 0
          ? NSRectFromString([[dock objectAtIndex: 0] objectForKey: WTPWindowFrame]) : NSZeroRect;

      PASS(NSWidth(frame) > 0 && NSMinX(frame) >= 40 && NSMaxX(frame) <= 760,
           "S-DOCK-001 the Dock's window leaves the screen beside it to the desktop (%s)",
           WTPStr(NSStringFromRect(frame)))
    }
    PASS(DesktopItem(client, @"dd-folder", 20.0) != nil
             && DesktopItem(client, @"dd-into.txt", 20.0) != nil
             && DesktopItem(client, @"dd-gone.txt", 20.0) != nil,
         "the desktop shows the fixtures")

    /* With the pointer on the third tile, the one two places off grows by
     * half as much as that one. */
    {
      NSRect third = TileFrame(client, @"Terminal");
      CGFloat next, after;

      Move((int)NSMidX(third), 600 - 8);
      /* The effect eases in; wait until it has stopped growing. */
      {
        CGFloat was = 0, now = NSWidth(TileFrame(client, @"TextEdit"));
        int k;

        for (k = 0; k < 20 && now != was; k++)
          {
            [NSThread sleepForTimeInterval: 0.3];
            was = now;
            now = NSWidth(TileFrame(client, @"TextEdit"));
          }
      }
      next = NSWidth(TileFrame(client, @"TextEdit"));
      after = NSWidth(TileFrame(client, @"Workspace"));
      Move(300, 200);
      PASS(fabs(next - 119) <= 3 && fabs(after - 96) <= 3,
           "S-DOCK-049 the effect reaches about four tiles (%g and %g of 128)", next, after)
    }

    /* Just before the Trash, where the divider is. */
    before = TileFrame(client, @"Trash");
    CarryTo(client, @"dd-folder", NSMakePoint(NSMinX(before) - 6, NSMidY(before)));
    held = TileFrame(client, @"Trash");
    PASS(fabs(NSWidth(held) - NSWidth(before)) < 1,
         "S-DOCK-039 the tiles keep their size under a dragged folder (%g, %g)",
         NSWidth(before), NSWidth(held))
    PASS(fabs(NSMinX(held) - NSMinX(before) - NSWidth(before) / 2) <= 3,
         "S-DOCK-039 a tile's room opens where the folder would be kept (%g, %g)",
         NSMinX(before), NSMinX(held))
    Release(client);
    for (i = 0; i < 25 && ShTileNamed(client, @"dd-folder") == nil; i++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(ShTileNamed(client, @"dd-folder") != nil && Exists(folder),
         "S-DOCK-039 a folder dragged beside the Trash is kept in the Dock")

    before = TileFrame(client, @"dd-folder");
    CarryTo(client, @"dd-into.txt", NSMakePoint(NSMidX(before), NSMidY(before)));
    /* Long enough for the folder to spring open. */
    [NSThread sleepForTimeInterval: 2.0];
    PASS([ShX(@"search --onlyvisible --name '^dd-folder$'") length] > 0,
         "S-DOCK-043 a file resting on a folder tile opens the folder")
    Release(client);
    PASS(WaitExists([folder stringByAppendingPathComponent: @"dd-into.txt"], YES)
             && WaitExists(into, NO),
         "S-DOCK-041 a file dropped on a folder tile goes into the folder")
    PASS(ShViewerFor(client, folder, 1.0) == nil,
         "S-DOCK-040 the window the drag opened closes with the drop")

    trash = [ShTileNamed(client, @"Trash") objectForKey: WTPTilePath];
    before = TileFrame(client, @"Trash");
    CarryTo(client, @"dd-gone.txt", NSMakePoint(NSMidX(before), NSMidY(before)));
    Release(client);
    PASS(WaitExists(trashed, NO)
             && WaitExists([trash stringByAppendingPathComponent: @"dd-gone.txt"], YES),
         "S-DOCK-040 a file dropped on the Trash tile is trashed (%s)", WTPStr(trash))

    /* A held tile's square is shaded; sampled in its upper corner, where
     * no art is. */
    {
      NSRect tile;
      int up[3], down[3], x, y, round;

      tile = TileFrame(client, @"Trash");
      Move((int)NSMidX(tile), 600 - 20);
      tile = TileFrame(client, @"Trash");
      x = (int)NSMinX(tile) + 3;
      y = 600 - (int)NSMaxY(tile) + 3;
      Pixel(x, y, up);
      ShX(@"mousedown 1");
      /* A loaded machine can draw the shade late (Arch at 175b3f44, Debian
       * at 0016ec25): the corner is read again for up to 3 s. */
      for (round = 0; round < 15; round++)
        {
          [NSThread sleepForTimeInterval: 0.2];
          Pixel(x, y, down);
          if (abs(down[0] - up[0]) + abs(down[1] - up[1]) + abs(down[2] - up[2]) > 30)
            {
              break;
            }
        }
      Move(300, 200);
      ShX(@"mouseup 1");
      [NSThread sleepForTimeInterval: 0.8];
      PASS(abs(down[0] - up[0]) + abs(down[1] - up[1]) + abs(down[2] - up[2]) > 30,
           "a pressed tile is shaded while the button is down (%d %d %d, %d %d %d)",
           up[0], up[1], up[2], down[0], down[1], down[2])
    }

    /* The folder holds one file: the fan is that file and, farther from
     * the tile, the way into the folder, in rows 56 points apart. */
    {
      NSRect tile, fan = NSZeroRect;
      NSString *before, *after;
      int plain[3], lit[3], x, y, round;

      tile = TileFrame(client, @"dd-folder");
      Move((int)NSMidX(tile), 600 - 20);
      tile = TileFrame(client, @"dd-folder");
      before = ShX(@"search --onlyvisible --name '.'");
      Move((int)NSMidX(tile), 600 - 20);
      ShX(@"click 1");
      [NSThread sleepForTimeInterval: 1.0];
      after = ShX(@"search --onlyvisible --name '.'");
      for (round = 0; round < (int)[[after componentsSeparatedByString: @"\n"] count]; round++)
        {
          NSString *w = [[after componentsSeparatedByString: @"\n"] objectAtIndex: round];
          NSString *geometry;
          NSArray *lines;

          if ([w length] == 0
              || [[before componentsSeparatedByString: @"\n"] containsObject: w])
            {
              continue;
            }
          geometry = ShX([NSString stringWithFormat: @"getwindowgeometry --shell %@", w]);
          lines = [geometry componentsSeparatedByString: @"\n"];
          if ([lines count] > 4)
            {
              NSMutableDictionary *value = [NSMutableDictionary dictionary];
              NSUInteger i;

              for (i = 0; i < [lines count]; i++)
                {
                  NSArray *pair = [[lines objectAtIndex: i] componentsSeparatedByString: @"="];

                  if ([pair count] == 2)
                    {
                      [value setObject: [pair objectAtIndex: 1] forKey: [pair objectAtIndex: 0]];
                    }
                }
              if ([[value objectForKey: @"HEIGHT"] intValue] > 80)
                {
                  fan = NSMakeRect([[value objectForKey: @"X"] intValue],
                                   [[value objectForKey: @"Y"] intValue],
                                   [[value objectForKey: @"WIDTH"] intValue],
                                   [[value objectForKey: @"HEIGHT"] intValue]);
                }
            }
        }
      PASS(NSHeight(fan) == 2 * 56, "S-DOCK-045 a fan has a row of 56 points for the file and one "
           "for opening the folder (%g)", NSHeight(fan))
      /* Just inside the right end of the name's plate in the row at the
       * tile: left of the icon, which stands over the tile. */
      x = (int)NSMidX(tile) - 24 - 7 - 4;
      y = (int)NSMaxY(fan) - 28;
      Move(300, 200);
      Pixel(x, y, plain);
      Move(x, y);
      for (round = 0; round < 15; round++)
        {
          Pixel(x, y, lit);
          if (lit[2] > lit[0] + 100)
            {
              break;
            }
          [NSThread sleepForTimeInterval: 0.2];
        }
      PASS(abs(plain[0] - 51) < 6 && abs(plain[1] - 51) < 6 && abs(plain[2] - 51) < 6,
           "S-DOCK-045 a fan's names stand on dark plates beside icons of 48 points (%d %d %d)",
           plain[0], plain[1], plain[2])
      PASS(lit[2] > lit[0] + 100,
           "S-DOCK-045 the plate under the pointer lights up (%d %d %d)", lit[0], lit[1], lit[2])
      Move(300, 200);
      ShX(@"click 1");
      [NSThread sleepForTimeInterval: 0.8];
    }

    /* A kept folder that is gone leaves the Dock, so later tests find it
     * as before. */
    [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
    [[NSFileManager defaultManager]
        removeItemAtPath: [trash stringByAppendingPathComponent: @"dd-gone.txt"] error: NULL];
    for (i = 0; i < 50 && ShTileNamed(client, @"dd-folder") != nil; i++)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(ShTileNamed(client, @"dd-folder") == nil,
         "S-DOCK-015 the tile of a removed folder leaves the Dock")
    /* The old application opens the Trash on the way (the drop on its tile
     * or the press on it); later tests need the desktop uncovered. */
    if (trash != nil)
      {
        ShCloseViewersUnder(client, [trash stringByResolvingSymlinksInPath]);
      }

  END_SET("files dragged onto the Dock")

  [pool release];
  return 0;
}
