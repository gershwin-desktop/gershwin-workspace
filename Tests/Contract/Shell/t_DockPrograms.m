/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockPrograms.m - plain X11 programs in the Dock (S-DOCK-068): one tile
 * for each window class, its name and picture, dialogs, the menu with the
 * window list, Quit and Force Quit (with Option), and the application icon on a window
 * miniature (S-DOCK-069).  Real X11 programs are started and ended. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#include <signal.h>

/* A 64 pixel square of pure red, the picture of the desktop entry. */
static NSString *const RedPNG = @"iVBORw0KGgoAAAANSUhEUgAAAEAAAABAAQMAAACQp+OdAAAAIGNIUk0AAHomAACAhAAA+gAAAIDoAAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGUExURf8AAP///0EdNBEAAAABYktHRAH/Ai3eAAAAB3RJTUUH6gwWBB8i1LqQoAAAAA9JREFUKM9jYBgFo4B8AAACQAABjMWrdwAAACV0RVh0ZGF0ZTpjcmVhdGUAMjAyNi0xMi0yMlQwNDozMTozNCswMDowMPB78DgAAAAldEVYdGRhdGU6bW9kaWZ5ADIwMjYtMTItMjJUMDQ6MzE6MzQrMDA6MDCBJkiEAAAAKHRFWHRkYXRlOnRpbWVzdGFtcAAyMDI2LTEyLTIyVDA0OjMxOjM0KzAwOjAw1jNpWwAAAABJRU5ErkJggg==";

static NSMutableArray *Spawned;

static int Start(NSArray *argv)
{
  int pid = ShSpawn(argv);

  [Spawned addObject: [NSNumber numberWithInt: pid]];
  return pid;
}

static BOOL Alive(int pid)
{
  return pid > 0 && kill(pid, 0) == 0 &&
         [ShSh([NSString stringWithFormat: @"cat /proc/%d/stat 2>/dev/null", pid], NULL)
             rangeOfString: @") Z "].location == NSNotFound;
}

/* Signals only a program this file started: a program that could not be
 * started has no pid, and kill() with 0 would signal this whole process
 * group, the test runner included. */
static void Signal(int pid, int sig)
{
  if (pid > 0)
    {
      kill(pid, sig);
    }
}

static void End(int pid)
{
  Signal(pid, SIGKILL);
}

static NSArray *Named(WTPClient *c, NSString *name)
{
  NSMutableArray *found = [NSMutableArray array];
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] isEqual: name])
        {
          [found addObject: [tiles objectAtIndex: i]];
        }
    }
  return found;
}

/* The number of tiles named name is wanted within timeout. */
static BOOL WaitCount(WTPClient *c, NSString *name, NSUInteger wanted, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if ([Named(c, name) count] == wanted)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The id of the program's own window titled title, waited for: taken from
 * the client list, as the window manager's frame has the title too. */
static NSString *WindowTitled(NSString *title)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5];
  NSString *script = [NSString stringWithFormat:
      @"export DISPLAY=%@; for w in $(xprop -root _NET_CLIENT_LIST | sed 's/.*# //; s/,//g'); do "
      @"xprop -id $w WM_NAME | grep -qF '= \"%@\"' && echo $w && break; done", ShDisplay(), title];

  do
    {
      NSString *out = [ShSh(script, NULL) stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]];

      if ([out length] > 0)
        {
          return out;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

static void PointerAway(void)
{
  ShX(@"mousemove 400 200");
  [NSThread sleepForTimeInterval: 0.8];
}

static NSRect TileFrame(NSDictionary *tile)
{
  return NSRectFromString([tile objectForKey: WTPTileFrame]);
}

/* The screen centre of a tile, as the test protocol takes points. */
static NSString *Centre(NSDictionary *tile)
{
  NSRect r = TileFrame(tile);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

/* Whether the pixel at the screen point (origin bottom left) is red. */
static BOOL RedAt(CGFloat x, CGFloat y)
{
  NSString *out = ShSh([NSString stringWithFormat:
      @"DISPLAY=%@ import -window root -crop 1x1+%d+%d -depth 8 txt:-", ShDisplay(), (int)x,
      600 - (int)y], NULL);

  return [out rangeOfString: @"#FF0000"].location != NSNotFound;
}

static BOOL WaitRed(CGFloat x, CGFloat y)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 3];

  do
    {
      if (RedAt(x, y))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

static NSNumber *DockNumber(WTPClient *c)
{
  return [[ShWindowsOfKind(c, WTPKindDock) lastObject] objectForKey: WTPWindowNumber];
}

/* The titles of the tile's menu, or none where there is no menu. */
static NSArray *MenuOf(WTPClient *c, NSString *name)
{
  NSDictionary *tile = [Named(c, name) lastObject];

  if (tile == nil)
    {
      return [NSArray array];
    }
  return ShPlain([c.app contextMenuItemsAtPoint: Centre(tile) inWindow: DockNumber(c)]);
}

static BOOL Choose(WTPClient *c, NSString *name, NSString *item)
{
  NSDictionary *tile = [Named(c, name) lastObject];

  return tile != nil &&
         [WTPClient succeeded: [c.app performContextMenuItem: item
                                                     atPoint: Centre(tile)
                                                    inWindow: DockNumber(c)]];
}

/* The same with the Option key down, which turns Quit into Force Quit. */
static BOOL ChooseWithOption(WTPClient *c, NSString *name, NSString *item)
{
  BOOL chosen;

  ShX(@"keydown Alt_R");
  [NSThread sleepForTimeInterval: 0.3];
  chosen = Choose(c, name, item);
  [NSThread sleepForTimeInterval: 0.3];
  ShX(@"keyup Alt_R");
  return chosen;
}

static BOOL WaitDead(int pid, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (!Alive(pid))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  Spawned = [NSMutableArray array];
  START_SET("plain X11 programs in the Dock")
    NSString *local = [ShHome() stringByAppendingPathComponent: @".local/share"];
    NSString *icon = [local stringByAppendingPathComponent: @"wtp-red.png"];
    NSData *red = [[[NSData alloc] initWithBase64EncodedString: RedPNG options: 0] autorelease];
    int clock1, clock2, eyes, term, box, index;
    NSArray *tiles, *menu;
    NSDictionary *tile, *mini;
    NSRect r;
    NSString *window;
    NSUInteger i, marked, count;

    client = [WTPClient connectWithTimeout: 30];
    PASS(client != nil, "connected to the application");
    ShWrite([local stringByAppendingPathComponent: @"applications/wtp-eyes.desktop"],
            [NSString stringWithFormat: @"[Desktop Entry]\nType=Application\nName=WTP Eyes\n"
                                        @"Exec=xeyes\nStartupWMClass=XEyes\nIcon=%@\n", icon]);
    [red writeToFile: icon atomically: YES];
    PointerAway();

    clock1 = Start([NSArray arrayWithObjects: @"xclock", @"-title", @"wtpclockone",
                                              @"-geometry", @"120x120+60+80", nil]);
    WTP_PASS_FIXED(WaitCount(client, @"XClock", 1, 3), "S-DOCK-068",
                   "a plain X11 program gets a tile named for its window class");
    WTP_PASS_FIXED([[[Named(client, @"XClock") lastObject] objectForKey: WTPTileRunning] boolValue],
                   "S-DOCK-068", "with the running dot");
    clock2 = Start([NSArray arrayWithObjects: @"xclock", @"-title", @"wtpclocktwo",
                                              @"-geometry", @"120x120+240+80", nil]);
    PASS(WindowTitled(@"wtpclocktwo") != nil, "the second clock shows its window");
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED([Named(client, @"XClock") count] == 1, "S-DOCK-068",
                   "two programs of one class share one tile");
    tiles = ShTiles(client);
    index = (int)[[tiles valueForKey: WTPTileName] indexOfObject: @"XClock"];
    WTP_PASS_FIXED(index == (int)[tiles count] - 2, "S-DOCK-068",
                   "it is the last application tile, before the Trash");

    eyes = Start([NSArray arrayWithObjects: @"xeyes", @"-title", @"wtpeyes",
                                            @"-geometry", @"120x80+420+80", nil]);
    WTP_PASS_FIXED(WaitCount(client, @"WTP Eyes", 1, 3), "S-DOCK-068",
                   "the desktop entry that declares the class names the tile");
    PointerAway();
    r = TileFrame([Named(client, @"WTP Eyes") lastObject]);
    WTP_PASS_FIXED(WaitRed(NSMidX(r), NSMidY(r)), "S-DOCK-068",
                   "and its Icon is the picture when the window has none");

    /* A dialog: a real program's window, remapped as a dialog. */
    box = Start([NSArray arrayWithObjects: @"xmessage", @"-title", @"wtpdialog", @"hello", nil]);
    window = WindowTitled(@"wtpdialog");
    WTP_PASS_FIXED(window != nil && WaitCount(client, @"Xmessage", 1, 3), "S-DOCK-068",
                   "a message program has a tile while its window is a plain one");
    ShX([NSString stringWithFormat: @"windowunmap --sync %@", window]);
    WTP_PASS_FIXED(WaitCount(client, @"Xmessage", 0, 3), "S-DOCK-068",
                   "the tile goes with its withdrawn window");
    /* The window manager forgets the window only once it has handled the
     * withdrawal. */
    ShSh([NSString stringWithFormat:
        @"for i in 1 2 3 4 5 6 7 8 9 10; do DISPLAY=%@ xprop -root _NET_CLIENT_LIST | "
        @"grep -qw %@ || break; sleep 0.2; done", ShDisplay(), window], NULL);
    ShSh([NSString stringWithFormat:
        @"DISPLAY=%@ xprop -id %@ -f _NET_WM_WINDOW_TYPE 32a -set _NET_WM_WINDOW_TYPE "
        @"_NET_WM_WINDOW_TYPE_DIALOG", ShDisplay(), window], NULL);
    ShX([NSString stringWithFormat: @"windowmap --sync %@", window]);
    [NSThread sleepForTimeInterval: 1.5];
    PASS([Named(client, @"Xmessage") count] == 0, "a dialog adds no tile (S-DOCK-068)");
    End(box);

    /* Click: the program's windows come to the front. */
    window = WindowTitled(@"wtpeyes");
    ShX([NSString stringWithFormat: @"windowactivate %@", window]);
    PointerAway();
    PASS([ShX(@"getactivewindow getwindowname") hasPrefix: @"wtpeyes"],
         "another program's window is in front");
    tile = [Named(client, @"XClock") lastObject];
    if (tile != nil)
      {
        r = TileFrame(tile);
        ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(r), 600 - (int)NSMidY(r)]);
        [NSThread sleepForTimeInterval: 0.8];
        r = TileFrame([Named(client, @"XClock") lastObject]);
        ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)NSMidX(r),
                                        600 - (int)(NSHeight(r) / 2)]);
      }
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED([ShX(@"getactivewindow getwindowname") hasPrefix: @"wtpclock"], "S-DOCK-068",
                   "a click on the tile brings the program's windows to the front");
    PointerAway();

    /* The menu: the window list, the active one marked, then the items of a
     * running application's menu (S-DOCK-032). */
    window = WindowTitled(@"wtpclockone");
    ShX([NSString stringWithFormat: @"windowactivate %@", window]);
    [NSThread sleepForTimeInterval: 0.3];
    menu = MenuOf(client, @"XClock");
    WTP_PASS_FIXED([[menu valueForKey: WTPMenuTitle] isEqual:
                       ([NSArray arrayWithObjects: @"wtpclockone", @"wtpclocktwo",
                                                   @"Show In File Viewer", @"Hide",
                                                   @"Bring to Front", @"Quit", @"Keep in Dock",
                                                   nil])],
                   "S-DOCK-032", "the menu lists the windows, then Show In File Viewer, Hide, "
                   "Bring to Front, Quit and Keep in Dock (%s)",
                   WTPStr([menu valueForKey: WTPMenuTitle]));
    marked = 0;
    for (i = 0; i < [menu count]; i++)
      {
        if ([[[menu objectAtIndex: i] objectForKey: WTPMenuState] integerValue] == 1 &&
            [[[menu objectAtIndex: i] objectForKey: WTPMenuTitle] isEqual: @"wtpclockone"])
          {
            marked++;
          }
        else if ([[[menu objectAtIndex: i] objectForKey: WTPMenuState] integerValue] == 1)
          {
            marked += 10;
          }
      }
    WTP_PASS_FIXED(marked == 1, "S-DOCK-032", "only the active window is marked");

    /* The tile goes with the last window, at once. */
    End(clock1);
    [NSThread sleepForTimeInterval: 0.5];
    WTP_PASS_FIXED([Named(client, @"XClock") count] == 1, "S-DOCK-068",
                   "the tile stays while one of the programs runs");
    End(clock2);
    PASS(WaitCount(client, @"XClock", 0, 1.0), "it goes within a second of the last one ending");

    /* A miniature carries its application's icon. */
    window = WindowTitled(@"wtpeyes");
    PointerAway();
    count = [ShTiles(client) count];
    ShX([NSString stringWithFormat: @"windowminimize %@", window]);
    {
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5];

      while ([ShTiles(client) count] == count && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.1];
        }
    }
    PointerAway();
    tiles = ShTiles(client);
    PASS([tiles count] == count + 1 || WTPTargetIsOldApp(),
         "the minimized window has a miniature tile");
    mini = [tiles objectAtIndex: [tiles count] - 2];
    r = TileFrame(mini);
    WTP_PASS_FIXED(WaitRed(NSMaxX(r) - NSWidth(r) / 4, NSMinY(r) + NSHeight(r) / 4), "S-DOCK-069",
                   "the application's icon is on the miniature's lower right corner");

    /* Quit asks every window to close. */
    WTP_PASS_FIXED(Choose(client, @"WTP Eyes", @"Quit") && WaitDead(eyes, 3), "S-DOCK-068",
                   "Quit ends a program that closes when asked");
    WTP_PASS_FIXED(WaitCount(client, @"WTP Eyes", 0, 2), "S-DOCK-068", "and its tile goes");
    PASS(WaitCount(client, @"wtpeyes", 0, 5), "as does its miniature");

    /* Force Quit ends one that does not answer. */
    term = Start([NSArray arrayWithObjects: @"xterm", @"-title", @"wtpterm",
                                            @"-geometry", @"40x8+60+260", nil]);
    PASS(WindowTitled(@"wtpterm") != nil, "a terminal shows its window");
    WTP_PASS_FIXED(WaitCount(client, @"XTerm", 1, 3), "S-DOCK-068",
                   "named by the desktop entry of its program");
    [NSThread sleepForTimeInterval: 0.5];
    Signal(term, SIGSTOP);
    Choose(client, @"XTerm", @"Quit");
    [NSThread sleepForTimeInterval: 1.5];
    PASS(Alive(term), "a stopped program does not answer Quit");
    WTP_PASS_FIXED(ChooseWithOption(client, @"XTerm", @"Force Quit") && WaitDead(term, 3),
                   "S-DOCK-068", "Force Quit, Quit with the Option key down, kills it");
    WTP_PASS_FIXED(WaitCount(client, @"XTerm", 0, 2), "S-DOCK-068", "and its tile goes");
    Signal(term, SIGCONT);
  END_SET("plain X11 programs in the Dock")

  {
    NSUInteger i;

    for (i = 0; i < [Spawned count]; i++)
      {
        Signal([[Spawned objectAtIndex: i] intValue], SIGCONT);
        End([[Spawned objectAtIndex: i] intValue]);
      }
  }
  [pool release];
  return 0;
}
