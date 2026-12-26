/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockHide.m - Hide is not minimize (S-DOCK-061, S-DOCK-014).  TextEdit
 * shows three documents, the first minimized; it hides itself, as its Hide
 * command does.  The windows Hide took away get no miniature in the Dock,
 * and a real click on its tile brings back exactly those, in their order,
 * the one that was key on top, while the window minimized before stays
 * minimized.  Then TextEdit hides again, an xterm is minimized, and the
 * application is restarted: the new Dock shows the minimized windows as
 * miniatures and still knows which windows Hide put away (S-DOCK-071).
 * Everything is read from the X side: the window manager's states and
 * stacking order and the Dock's answers to it. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"
#import "WTPRestart.h"
#include <signal.h>

/* What a GNUstep application answers on the name it serves. */
@protocol DHApplication
- (void)hide:(id)sender;
@end

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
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

static NSString *XProp(NSString *window, NSString *properties)
{
  return ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -id %@ %@ 2>/dev/null",
                                          ShDisplay(), window, properties], NULL);
}

/* The client window of program whose title holds name, nil when none. */
static NSString *WindowOf(NSString *program, NSString *name)
{
  NSArray *ids = [Trim(ShX([NSString stringWithFormat: @"search --all --pid %d --name '%@'",
                                                       ShPidOf(program), name]))
                   componentsSeparatedByString: @"\n"];

  return [[ids lastObject] length] > 0 ? [ids lastObject] : nil;
}

static NSString *DocumentWindow(NSString *name)
{
  return WindowOf(@"TextEdit", name);
}

/* Whether the window manager shows the window: a minimized window stays
 * mapped while it is a live miniature, so its state decides. */
static BOOL Shown(NSString *window)
{
  NSString *state = XProp(window, @"WM_STATE _NET_WM_STATE");

  return window != nil && [state rangeOfString: @"Normal"].location != NSNotFound
    && [state rangeOfString: @"_NET_WM_STATE_HIDDEN"].location == NSNotFound;
}

static BOOL Minimized(NSString *window)
{
  return window != nil && [XProp(window, @"WM_STATE") rangeOfString: @"Iconic"].location
                            != NSNotFound;
}

/* Whether the Dock answered the window manager for the window: it made a
 * live miniature tile for it. */
static BOOL HasMiniature(NSString *window)
{
  return [XProp(window, @"_WINDOW_LIVE_MINIATURE") rangeOfString: @"window id"].location
    != NSNotFound;
}

static unsigned long WindowNumber(NSString *window)
{
  return window != nil ? strtoul([window UTF8String], NULL, 0) : 0;
}

static unsigned long ActiveWindow(void)
{
  return strtoul([Trim(ShX(@"getactivewindow")) UTF8String], NULL, 0);
}

/* The window's place in the window manager's stacking order, bottom
 * first; NSNotFound when it is not there. */
static NSUInteger StackingIndex(NSString *window)
{
  NSString *out = ShSh([NSString stringWithFormat:
                                   @"DISPLAY=%@ xprop -root _NET_CLIENT_LIST_STACKING",
                                   ShDisplay()], NULL);
  NSRange hash = [out rangeOfString: @"#"];
  NSArray *ids;
  NSUInteger i;

  if (hash.location == NSNotFound)
    {
      return NSNotFound;
    }
  ids = [[out substringFromIndex: NSMaxRange(hash)] componentsSeparatedByString: @","];
  for (i = 0; i < [ids count]; i++)
    {
      if (strtoul([Trim([ids objectAtIndex: i]) UTF8String], NULL, 16)
          == WindowNumber(window))
        {
          return i;
        }
    }
  return NSNotFound;
}

/* The tile whose name starts with name, nil when there is none: the old
 * application names a running program's tile with more than its name. */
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

/* The tile whose name holds part, nil when there is none. */
static NSDictionary *TileHolding(WTPClient *c, NSString *part)
{
  NSArray *tiles = ShTiles(c);
  NSUInteger i;

  for (i = 0; i < [tiles count]; i++)
    {
      if ([[[tiles objectAtIndex: i] objectForKey: WTPTileName] rangeOfString: part].location
          != NSNotFound)
        {
          return [tiles objectAtIndex: i];
        }
    }
  return nil;
}

/* The place of the tile whose name holds part, NSNotFound when none. */
static NSUInteger TileIndex(WTPClient *c, NSString *part)
{
  NSDictionary *tile = TileHolding(c, part);

  return tile != nil ? [ShTiles(c) indexOfObject: tile] : NSNotFound;
}

/* A real click on the tile whose name holds part once the Dock rests. */
static BOOL ClickTile(WTPClient *c, NSString *part, int height)
{
  NSRect r = NSZeroRect, was;
  int i;

  ShX(@"mousemove 400 300");
  for (i = 0; i < 20; i++)
    {
      was = r;
      if (TileHolding(c, part) == nil)
        {
          return NO;
        }
      r = NSRectFromString([TileHolding(c, part) objectForKey: WTPTileFrame]);
      if (i > 0 && NSEqualRects(r, was))
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  ShX([NSString stringWithFormat: @"mousemove %d %d mousedown 1 sleep 0.1 mouseup 1",
                                  (int)NSMidX(r), height - (int)NSMidY(r)]);
  [NSThread sleepForTimeInterval: 0.5];
  ShX(@"mousemove 400 300");
  return YES;
}

/* name hides itself, as its Hide command does. */
static BOOL HideItself(NSString *name)
{
  BOOL done = NO;

  NS_DURING
    {
      id app = [NSConnection rootProxyForConnectionWithRegisteredName: name host: @""];

      [app setProtocolForProxy: @protocol(DHApplication)];
      [(id<DHApplication>)app hide: nil];
      done = (app != nil);
    }
  NS_HANDLER
    done = NO;
  NS_ENDHANDLER
  return done;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  int term = 0;

  START_SET("Dock: Hide is not minimize")
    NSString *geometry, *supported, *a, *b, *c;
    __block NSString *foundA = nil, *foundB = nil, *foundC = nil;
    NSArray *names = [NSArray arrayWithObjects: @"wtphidea", @"wtphideb", @"wtphidec", nil];
    NSMutableArray *argv = [NSMutableArray arrayWithObjects: @"openapp", @"TextEdit", nil];
    NSUInteger i;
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
    supported = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -root _NET_SUPPORTED",
                                                 ShDisplay()], NULL);
    if ([supported rangeOfString: @"_WINDOW_LIVE_MINIATURE"].location == NSNotFound)
      {
        SKIP("the window manager has no live miniatures")
      }
    [client waitUntilIdle: 20.0];
    if (TileStarting(client, @"TextEdit") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit tile")
      }
    ShStopProgram(@"TextEdit", 10.0);
    for (i = 0; i < [names count]; i++)
      {
        NSString *path = [[ShHome() stringByAppendingPathComponent: [names objectAtIndex: i]]
                           stringByAppendingPathExtension: @"txt"];

        ShWrite(path, @"text\n");
        [argv addObject: path];
      }
    ShSpawn(argv);
    /* The windows are kept from the lookup that saw them shown: a later
     * search can come back empty while the window manager or the Dock
     * changes windows (xdotool gives up on a window that goes away under
     * it), and a lost window made every later check about it fail. */
    PASS(WaitFor(^BOOL { foundA = DocumentWindow(@"wtphidea");
                         foundB = DocumentWindow(@"wtphideb");
                         foundC = DocumentWindow(@"wtphidec");
                         return Shown(foundA) && Shown(foundB) && Shown(foundC); },
                 30.0),
         "TextEdit shows three documents")
    a = foundA;
    b = foundB;
    c = foundC;
    if (a == nil || b == nil || c == nil)
      {
        SKIP("TextEdit did not show its documents")
      }

    /* The first is minimized, the third is key. */
    ShX([NSString stringWithFormat: @"windowminimize %@", a]);
    PASS(WaitFor(^BOOL { return Minimized(a); }, 10.0), "the first document is minimized")
    ShX([NSString stringWithFormat: @"windowactivate %@", b]);
    [NSThread sleepForTimeInterval: 0.5];
    ShX([NSString stringWithFormat: @"windowactivate %@", c]);
    PASS(WaitFor(^BOOL { return ActiveWindow() == WindowNumber(c); }, 10.0),
         "the third document is the active window")
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED(HasMiniature(a) && TileHolding(client, @"wtphidea") != nil, "S-DOCK-060",
                   "the minimized document has its miniature tile");

    /* Hide. */
    PASS(HideItself(@"TextEdit")
           && WaitFor(^BOOL { return !Shown(b) && !Shown(c); }, 10.0),
         "TextEdit hides itself")
    /* The window manager's minimize flight ends. */
    [NSThread sleepForTimeInterval: 1.5];
    WTP_PASS_FIXED(!HasMiniature(b) && !HasMiniature(c)
                     && TileHolding(client, @"wtphideb") == nil
                     && TileHolding(client, @"wtphidec") == nil,
                   "S-DOCK-061", "the windows Hide took away get no miniature (%d %d)",
                   HasMiniature(b), HasMiniature(c));
    WTP_PASS_FIXED(HasMiniature(a) && TileHolding(client, @"wtphidea") != nil, "S-DOCK-061",
                   "the window minimized before keeps its miniature");

    /* Show again: a click on the application's tile. */
    PASS(ClickTile(client, @"TextEdit", height)
           && WaitFor(^BOOL { return Shown(b) && Shown(c); }, 10.0),
         "S-DOCK-014 a click on the tile of the hidden TextEdit brings back its two windows")
    PASS(WaitFor(^BOOL { return ActiveWindow() == WindowNumber(c); }, 5.0),
         "S-DOCK-014 the window that was key is active again")
    PASS(StackingIndex(b) != NSNotFound && StackingIndex(c) != NSNotFound
           && StackingIndex(b) < StackingIndex(c),
         "S-DOCK-014 the windows keep their order, the key window on top (%lu below %lu)",
         (unsigned long)StackingIndex(b), (unsigned long)StackingIndex(c));
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED(Minimized(a) && !Shown(a), "S-DOCK-014",
                   "the window minimized before Hide stays minimized");

    /* S-DOCK-071: TextEdit hides again and an xterm is minimized; a new
     * Dock finds them. */
    ShX([NSString stringWithFormat: @"windowactivate %@", c]);
    [NSThread sleepForTimeInterval: 1.0];
    PASS(HideItself(@"TextEdit")
           && WaitFor(^BOOL { return !Shown(b) && !Shown(c); }, 10.0),
         "TextEdit hides itself again")
    [NSThread sleepForTimeInterval: 1.5];
    {
      __block NSString *x = nil;
      NSUInteger ia, ix, trash;

      term = ShSpawn([NSArray arrayWithObjects: @"xterm", @"-title", @"wtphidexterm",
                                                @"-geometry", @"40x8+60+260", nil]);
      PASS(WaitFor(^BOOL { x = WindowOf(@"xterm", @"wtphidexterm");
                           return Shown(x); }, 10.0),
           "an xterm shows its window")
      ShX([NSString stringWithFormat: @"windowminimize %@", x]);
      PASS(WaitFor(^BOOL { return Minimized(x); }, 10.0), "the xterm is minimized")
      [NSThread sleepForTimeInterval: 1.5];
      if ([[[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PIDFILE"] length]
          == 0)
        {
          SKIP("not run by run-contract.sh, which alone can take a restarted application")
        }
      client = WTPRestartApp();
      PASS(client != nil, "the application starts again")
      if (client == nil)
        {
          SKIP("the restarted application does not answer")
        }
      /* The Dock shows its tiles once the running programs are known. */
      WaitFor(^BOOL { return TileStarting(client, @"Trash") != nil; }, 20.0);
      [NSThread sleepForTimeInterval: 3.0];
      ia = TileIndex(client, @"wtphidea");
      ix = TileIndex(client, @"wtphidexterm");
      trash = TileIndex(client, @"Trash");
      WTP_PASS_FIXED(ia != NSNotFound && ix != NSNotFound, "S-DOCK-071",
                     "the windows minimized before the start have miniature tiles (%s)",
                     WTPStr([ShPlain(ShTiles(client)) valueForKey: WTPTileName]));
      WTP_PASS_FIXED(ia != NSNotFound && ix == ia + 1 && trash == ix + 1, "S-DOCK-071",
                     "in the order of the windows, before the Trash (%lu %lu %lu)",
                     (unsigned long)ia, (unsigned long)ix, (unsigned long)trash);
      PASS(TileHolding(client, @"wtphideb") == nil && TileHolding(client, @"wtphidec") == nil
             && !Shown(b) && !Shown(c),
           "S-DOCK-071 the windows Hide put away get none and stay hidden")
      PASS(ClickTile(client, @"TextEdit", height)
             && WaitFor(^BOOL { return Shown(b) && Shown(c); }, 10.0),
           "S-DOCK-014 a click on the tile of TextEdit brings back the windows it hid "
           "before the restart")
      [NSThread sleepForTimeInterval: 1.0];
      WTP_PASS_FIXED(Minimized(a) && !Shown(a), "S-DOCK-071",
                     "the window minimized before Hide stays minimized after the restart");
      WTP_PASS_FIXED(ClickTile(client, @"wtphidea", height)
                       && WaitFor(^BOOL { return Shown(a); }, 10.0)
                       && WaitFor(^BOOL { return TileHolding(client, @"wtphidea") == nil; },
                                  5.0),
                     "S-DOCK-071", "a click on its miniature restores it and the tile goes");
      if (term > 0)
        {
          kill(term, SIGKILL);
        }
      term = 0;
      PASS(WaitFor(^BOOL { return TileHolding(client, @"wtphidexterm") == nil; }, 10.0),
           "S-DOCK-071 the miniature goes with its window")
    }

    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
  END_SET("Dock: Hide is not minimize")

  if (term > 0)
    {
      kill(term, SIGKILL);
    }
  ShX(@"mousemove 400 200");
  [pool release];
  return 0;
}
