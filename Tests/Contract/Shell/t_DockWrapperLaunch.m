/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockWrapperLaunch.m - S-DOCK-070: a program started from its kept
 * Dock tile through a wrapper is that tile's, and no second tile appears.
 * The program is made as many packaged programs are: a launcher (desktop
 * entry) runs a script, the script forks a program file of another name
 * whose window class names neither and ends at once; the program takes two
 * seconds to show its window.  A click on the kept tile must make that
 * tile bounce, stop once the window shows, and show its running dot for as
 * long as the program runs, with the Dock keeping one tile for the
 * program. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "DockSupport.h"
#import "BounceSupport.h"

/* The tile whose file is path, nil when there is none. */
static NSDictionary *TileOfPath(WTPClient *c, NSString *path)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      NSDictionary *tile = [tiles objectAtIndex: i];

      if ([[[tile objectForKey: WTPTilePath] stringByResolvingSymlinksInPath]
            isEqual: [path stringByResolvingSymlinksInPath]])
        {
          return tile;
        }
    }
  return nil;
}

static NSNumber *DesktopNumber(WTPClient *c)
{
  return [[ShWindowsOfKind(c, WTPKindDesktop) lastObject] objectForKey: WTPWindowNumber];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-070 a kept program started through a wrapper keeps one tile")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    NSString *home = ShHome();
    NSString *folder = [home stringByAppendingPathComponent: @"wtp-wrapper"];
    NSString *program = [folder stringByAppendingPathComponent: @"zebra-bin"];
    NSString *script = [folder stringByAppendingPathComponent: @"start-zebra.sh"];
    NSString *name = @"launcher-wtp.desktop";
    NSString *entry = [[home stringByAppendingPathComponent: @"Desktop"]
                        stringByAppendingPathComponent: name];
    NSString *xterm = [ShSh(@"command -v xterm", NULL)
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *geometry;
    NSDictionary *tile;
    NSRect frame;
    NSUInteger count;
    LBRegion r;
    NSData *rest;
    Display *d;
    int height, size, during = 0, after = 0;
    BOOL kept, watched;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([xterm length] == 0)
      {
        SKIP("xterm is not installed")
      }
    geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    d = XOpenDisplay([ShDisplay() UTF8String]);
    if (d == NULL || height <= 0)
      {
        SKIP("the display of the application cannot be read")
      }
    XSetErrorHandler(LBIgnoreErrors);

    /* The program file has a name of its own, and its windows a class
     * that names neither the launcher nor the script.  It is slow to show
     * its window, as a large program is, so the tile hops several times:
     * of the single hop of a window that shows at once, a loaded machine
     * drew as little as the first and the last frame (5 pixels up on Arch
     * at 932c0efc), and what is asked is that the tile bounces until the
     * window shows, not how many frames of one hop a machine draws. */
    ShSh([NSString stringWithFormat: @"mkdir -p '%@' && cp '%@' '%@'", folder, xterm, program], NULL);
    ShWrite(script, [NSString stringWithFormat:
      @"#!/bin/sh\n(sleep 2; exec '%@' -class Quagga -name quagga -title quagga -e sleep 600) &\n"
      @"exit 0\n",
      program]);
    ShWrite(entry, [NSString stringWithFormat:
      @"[Desktop Entry]\nType=Application\nName=Wtp Wrapper\nExec=%@\n", script]);
    ShSh([NSString stringWithFormat: @"chmod 755 '%@' '%@' '%@'", program, script, entry], NULL);
    [client waitUntilIdle: 10.0];

    DKKeepInDock(client, DesktopNumber(client), name);
    kept = TileOfPath(client, entry) != nil;
    WTP_PASS_FIXED(kept, "S-DOCK-070", "the launcher is kept in the Dock");
    if (kept)
      {
        count = [ShTiles(client) count];
        ShX(@"mousemove 400 300");
        [NSThread sleepForTimeInterval: 1.5];
        /* The Dock may still be making room for the tile it just kept: the
         * frame is read until two reads agree (Debian at 388f6723 saw no
         * lift at all, as if it watched a place the tile had left). */
        frame = NSZeroRect;
        for (int i = 0; i < 20; i++)
          {
            NSRect was = frame;

            frame = NSRectFromString([TileOfPath(client, entry) objectForKey: WTPTileFrame]);
            if (i > 0 && NSEqualRects(frame, was))
              {
                break;
              }
            [NSThread sleepForTimeInterval: 0.3];
          }
        rest = LBRestOfFrame(d, frame, height, &r, &size);
        /* The click runs beside the watch, so the bounce is seen from its
         * first hop. */
        ShSh([NSString stringWithFormat: @"DISPLAY=%@ xdotool mousemove %d %d click 1 sleep 0.05 "
                                         @"mousemove 400 300 >/dev/null 2>&1 &",
                                         ShDisplay(), (int)NSMidX(frame),
                                         height - (int)NSMidY(frame)], NULL);
        watched = rest != nil && LBWatch(d, r, size, rest, @"quagga", &during, &after);
        PASS(watched, "a click on the kept tile starts the program through its wrapper")
        /* Only that the tile bounces at all: a loaded machine drew a hop
         * as low as 12 of 17 points (Debian at 0016ec25); its height is
         * t_LaunchBounce's. */
        WTP_PASS_FIXED(watched && during >= size / 8, "S-DOCK-022",
                       "the kept tile bounced (%d pixels up)", during);
        PASS(watched && after <= 1,
             "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)
        [client waitUntilIdle: 10.0];
        [NSThread sleepForTimeInterval: 2.0];
        tile = TileOfPath(client, entry);
        WTP_PASS_FIXED([ShTiles(client) count] == count, "S-DOCK-070",
                       "no second tile appears for the program (%lu tiles, %lu before)",
                       (unsigned long)[ShTiles(client) count], (unsigned long)count);
        /* The program is known by its window's launch, which a loaded
         * machine can take a while to read (no dot after 2 s on Debian at
         * cf64dd28 and Arch at 60efffc9). */
        for (int i = 0; i < 40 && ![[tile objectForKey: WTPTileRunning] boolValue]; i++)
          {
            [NSThread sleepForTimeInterval: 0.25];
            tile = TileOfPath(client, entry);
          }
        WTP_PASS_FIXED([[tile objectForKey: WTPTileRunning] boolValue], "S-DOCK-070",
                       "the kept tile shows the running dot");
        /* The dot is the program's, not the script's that started it and
         * has ended: it stays when the Dock looks at its tiles again, as it
         * does with the pointer on it (the dot went on Debian at d1d46467
         * whenever that look came while the tile still hopped). */
        frame = NSRectFromString([tile objectForKey: WTPTileFrame]);
        ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(frame),
                                        height - (int)NSMidY(frame)]);
        [NSThread sleepForTimeInterval: 2.5];
        ShX(@"mousemove 400 300");
        [client waitUntilIdle: 10.0];
        [NSThread sleepForTimeInterval: 1.0];
        tile = TileOfPath(client, entry);
        WTP_PASS_FIXED([[tile objectForKey: WTPTileRunning] boolValue], "S-DOCK-070",
                       "the dot stays while the program runs, with the script long ended");

        /* The end of the program is an event to the Dock: the dot goes
         * with no pointer near it. */
        ShSh(@"pkill -u $(id -u) -f 'wtp-wrappe[r]/'", NULL);
        for (int i = 0; i < 40 && [[tile objectForKey: WTPTileRunning] boolValue]; i++)
          {
            [NSThread sleepForTimeInterval: 0.25];
            tile = TileOfPath(client, entry);
          }
        WTP_PASS_FIXED(tile != nil && ![[tile objectForKey: WTPTileRunning] boolValue],
                       "S-DOCK-070", "the dot goes when the program ends and the tile stays");
        [NSThread sleepForTimeInterval: 2.0];
        frame = NSRectFromString([TileOfPath(client, entry) objectForKey: WTPTileFrame]);
        [client.app performContextMenuItem: @"Remove from Dock"
                                   atPoint: NSStringFromPoint(NSMakePoint(NSMidX(frame),
                                                                          NSMidY(frame)))
                                  inWindow: [[ShWindowsOfKind(client, WTPKindDock) lastObject]
                                              objectForKey: WTPWindowNumber]];
        [client waitUntilIdle: 10.0];
      }
    ShSh(@"pkill -u $(id -u) -f 'wtp-wrappe[r]/'", NULL);
    [[NSFileManager defaultManager] removeItemAtPath: entry error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: folder error: NULL];
    XCloseDisplay(d);
  END_SET("S-DOCK-070 a kept program started through a wrapper keeps one tile")

  [pool release];
  return 0;
}
