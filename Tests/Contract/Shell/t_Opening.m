/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Opening.m - Q-B-0243: a document package that no application claims
 * is shown as a folder instead of bouncing back to Workspace; Q-B-0197:
 * dropping on the Dock's Trash ends the drag and leaves nothing open. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* Whether a mapped X window of a program answers to the search. */
static BOOL ShWaitWindow(NSString *search, BOOL present, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSString *out = ShX([@"search --onlyvisible " stringByAppendingString: search]);

      if (([out length] > 0) == present)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

#define ShWaitWindowNamed(search, t) ShWaitWindow(search, YES, t)
#define ShWaitNoWindowNamed(search, t) ShWaitWindow(search, NO, t)

static void ShDoubleClick(WTPClient *client, NSNumber *window, NSString *name)
{
  NSRect frame = NSRectFromString([ShItemNamed(client, window, name) objectForKey: WTPItemIconFrame]);

  [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                         @"click", WTPMouseKind,
                         NSStringFromPoint(NSMakePoint(NSMidX(frame), NSMidY(frame))), WTPMousePoint,
                         [NSNumber numberWithInt: 2], WTPMouseClicks, nil]
           inWindow: window];
}

/* Takes the pointer off the Dock and lets the tiles settle back to their
 * resting size.  A pointer left on the Dock keeps it magnified for the
 * tests that run after this one in the same session. */
static void ShPointerOffDock(void)
{
  ShX(@"mousemove 500 300");
  [NSThread sleepForTimeInterval: 1.0];
}

/* Moves onto the tile's centre and clicks; the tile grows under the
 * pointer, so it is aimed at again after a pause.  The pointer leaves the
 * Dock first: tiles magnified around where it was are not where they are
 * once it comes back. */
static void ShClickTile(WTPClient *client, NSString *name)
{
  int round;

  ShPointerOffDock();
  for (round = 0; round < 3; round++)
    {
      NSRect r = NSRectFromString([ShTileNamed(client, name) objectForKey: WTPTileFrame]);

      ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(r), 600 - (int)(NSHeight(r) / 2)]);
      [NSThread sleepForTimeInterval: 0.5];
    }
  ShX(@"click 1");
  ShPointerOffDock();
}

/* A real drag and drop from the viewer's item onto the middle of a tile;
 * the protocol's own drag only reaches viewers and folders. */
static void ShDragOntoTile(WTPClient *client, NSNumber *window, NSString *item, NSString *name)
{
  NSRect from, to;
  int x, y, tx, ty;
  int step, round;

  /* The window of the item must be the key one (a terminal may have just
   * had the focus), or the press only brings it forward.  Moving there
   * also takes the pointer off the Dock, so the frames below are read with
   * the Dock at rest and not magnified under the last drop. */
  [client.app selectItems: [NSArray arrayWithObject: item] inWindow: window];
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", 500, 35]);
  [NSThread sleepForTimeInterval: 1.0];
  from = NSRectFromString([ShItemNamed(client, window, item) objectForKey: WTPItemIconFrame]);
  to = NSRectFromString([ShTileNamed(client, name) objectForKey: WTPTileFrame]);
  x = (int)NSMidX(from);
  y = 600 - (int)NSMidY(from);
  tx = (int)NSMidX(to);
  ty = 600 - (int)(NSHeight(to) / 2);
  ShX([NSString stringWithFormat: @"mousemove %d %d mousedown 1", x, y]);
  for (step = 1; step <= 10; step++)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d", x + (tx - x) * step / 10,
                                     y + (ty - y) * step / 10]);
      [NSThread sleepForTimeInterval: 0.1];
    }
  /* The tiles grow and move apart under the dragged item, so the tile is
   * aimed at again where it is now. */
  for (round = 0; round < 2; round++)
    {
      [NSThread sleepForTimeInterval: 0.5];
      to = NSRectFromString([ShTileNamed(client, name) objectForKey: WTPTileFrame]);
      ShX([NSString stringWithFormat: @"mousemove %d %d", (int)NSMidX(to),
                                     600 - (int)(NSHeight(to) / 2)]);
    }
  [NSThread sleepForTimeInterval: 0.5];
  ShX(@"mouseup 1");
  ShPointerOffDock();
  [client waitUntilIdle: 20.0];
}

static BOOL ShWaitTile(WTPClient *client, NSString *name)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 8.0];

  while (ShTileNamed(client, name) == nil && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return ShTileNamed(client, name) != nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("opening")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSString *pkg;
    NSDictionary *w;
    NSNumber *n;
    NSUInteger viewersBefore;
    NSString *trash = [ShHome() stringByAppendingPathComponent: @".Trash"];
    NSString *dropped;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"opening");
    pkg = [root stringByAppendingPathComponent: @"thing.wtpunclaimed"];
    ShWrite([pkg stringByAppendingPathComponent: @"Contents/data.txt"], @"x");
    ShWrite([root stringByAppendingPathComponent: @"drop-me.txt"], @"drop");

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];
    viewersBefore = [ShWindowsOfKind(client, WTPKindViewer) count];

    /* Q-B-0243 */
    [client.app selectItems: [NSArray arrayWithObject: @"thing.wtpunclaimed"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
      /* a reply that never comes means the answer was an alert: caught by the check below */
    NS_ENDHANDLER
    [NSThread sleepForTimeInterval: 1.0];
    ShSetReplyTimeout(client, 60.0);
    PASS(ShViewerFor(client, pkg, 5.0) != nil,
         "Q-B-0243 opening a package nobody claims shows it as a folder")

    /* Q-B-0197 */
    dropped = [root stringByAppendingPathComponent: @"drop-me.txt"];
    {
      NSDictionary *tile = ShTileNamed(client, @"Trash");
      NSDictionary *a;

      [client.app selectItems: [NSArray arrayWithObject: @"drop-me.txt"] inWindow: n];
      [client waitUntilIdle: 10.0];
      a = ShPlain([client.app dragItems: [NSArray arrayWithObject: @"drop-me.txt"] inWindow: n
                                 toPath: [tile objectForKey: WTPTilePath] modifiers: @""]);
      [client waitUntilIdle: 20.0];
      PASS([WTPClient succeeded: a] && ![fm fileExistsAtPath: dropped]
               && [[fm contentsOfDirectoryAtPath: trash error: NULL] containsObject: @"drop-me.txt"],
           "Q-B-0197 an item dropped on the Trash tile is trashed")
      PASS([ShWindowsOfKind(client, WTPKindViewer) count] == viewersBefore + 1
               && [client waitUntilIdle: 10.0],
           "Q-B-0197 after the drop nothing extra is left open and the application is idle")
      ShSh([NSString stringWithFormat: @"rm -rf '%@/drop-me.txt'", trash], NULL);
    }

    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("opening")

  START_SET("programs")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *binary, *marker, *script, *bare, *plain;
    NSDictionary *w;
    NSNumber *n;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"programs");
    binary = [root stringByAppendingPathComponent: @"wtpbin"];
    marker = [root stringByAppendingPathComponent: @"ran"];
    script = [root stringByAppendingPathComponent: @"wtpscript.sh"];
    bare = [root stringByAppendingPathComponent: @"wtpshell"];
    plain = [root stringByAppendingPathComponent: @"wtpplain.sh"];
    /* A real program under a name of its own, so that its window is told
     * apart by the class name it takes from its file name. */
    ShSh([NSString stringWithFormat: @"cp \"$(command -v xclock)\" '%@' && chmod +x '%@'",
                                     binary, binary], NULL);
    ShWrite(script, [NSString stringWithFormat: @"#!/bin/sh\ntouch '%@'\n", marker]);
    ShWrite(bare, [NSString stringWithFormat: @"#!/bin/sh\ntouch '%@.bare'\n", marker]);
    ShWrite(plain, [NSString stringWithFormat: @"#!/bin/sh\ntouch '%@.plain'\n", marker]);
    ShSh([NSString stringWithFormat: @"chmod +x '%@' '%@'", script, bare], NULL);

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];

    [client.app selectItems: [NSArray arrayWithObject: @"wtpbin"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    PASS(ShWaitWindowNamed(@"--classname wtpbin", 15.0),
         "S-SHELL-108 File > Open on a program runs it and its window maps")
    ShSh(@"pkill -u $(id -u) -x wtpbin", NULL);
    ShWaitNoWindowNamed(@"--classname wtpbin", 10.0);

    ShDoubleClick(client, n, @"wtpbin");
    PASS(ShWaitWindowNamed(@"--classname wtpbin", 15.0),
         "S-SHELL-108 a double click on a program runs it")
    ShSh(@"pkill -u $(id -u) -x wtpbin", NULL);
    ShWaitNoWindowNamed(@"--classname wtpbin", 10.0);

    for (NSString *name in [NSArray arrayWithObjects: @"wtpscript.sh", @"wtpshell", @"wtpplain.sh", nil])
      {
        NSString *suffix = [name isEqualToString: @"wtpshell"] ? @".bare"
                             : [name isEqualToString: @"wtpplain.sh"] ? @".plain" : @"";
        NSString *search = [NSString stringWithFormat: @"--name '%@'", name];

        [client.app selectItems: [NSArray arrayWithObject: name] inWindow: n];
        [client waitUntilIdle: 10.0];
        [client.app performMenuItem: @"File > Open"];
        PASS(ShWaitWindowNamed(search, 30.0),
             "S-SHELL-109 Open on the script %s shows it in the text editor", [name UTF8String])
        PASS(![fm fileExistsAtPath: [marker stringByAppendingString: suffix]],
             "S-SHELL-109 and does not run %s", [name UTF8String])
        ShStopProgram(@"TextEdit", 10.0);
        [NSThread sleepForTimeInterval: 2.0];
        ShWaitNoWindowNamed(search, 10.0);
        [client waitUntilIdle: 10.0];
      }

    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("programs")

  START_SET("launchers")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *binary, *entry, *terminal, *marker;
    NSDictionary *w;
    NSNumber *n;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"launchers");
    binary = [root stringByAppendingPathComponent: @"wtpentry"];
    entry = [root stringByAppendingPathComponent: @"wtpentry-launch.desktop"];
    terminal = [root stringByAppendingPathComponent: @"wtpterm.desktop"];
    marker = [root stringByAppendingPathComponent: @"term-ran"];
    ShSh([NSString stringWithFormat: @"cp \"$(command -v xclock)\" '%@' && chmod +x '%@'",
                                     binary, binary], NULL);
    ShWrite(entry, [NSString stringWithFormat: @"[Desktop Entry]\nType=Application\n"
                                               @"Name=Wtp Launcher\nTryExec=%@\nExec=%@ %%U\n",
                                               binary, binary]);
    ShWrite(terminal, [NSString stringWithFormat: @"[Desktop Entry]\nType=Application\n"
                                                  @"Name=Wtp Terminal\nTerminal=true\n"
                                                  @"Exec=sh -c \"tty > %@; sleep 2\"\n",
                                                  marker]);

    /* Only the executable bit makes a launcher of a desktop file. */
    ShSh([NSString stringWithFormat: @"chmod +x '%@' '%@'", entry, terminal], NULL);
    ShWrite([root stringByAppendingPathComponent: @"wtpnotrun.desktop"],
            [NSString stringWithFormat: @"[Desktop Entry]\nType=Application\n"
                                        @"Name=Wtp Not Run\nExec=%@\n", binary]);

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];

    [client.app selectItems: [NSArray arrayWithObject: @"wtpnotrun.desktop"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    WTP_PASS_FIXED(ShWaitWindowNamed(@"--name wtpnotrun.desktop", 30.0),
                   "S-SHELL-140", "a desktop file without the executable bit opens as text");
    PASS(!ShWaitWindowNamed(@"--classname wtpentry", 2.0),
         "S-SHELL-140 and runs nothing");
    if (WTPTargetIsOldApp())
      {
        ShX(@"key Escape"); /* it asks which program to use */
      }
    ShStopProgram(@"TextEdit", 10.0);
    [NSThread sleepForTimeInterval: 2.0];
    [client waitUntilIdle: 10.0];

    [client.app selectItems: [NSArray arrayWithObject: @"wtpentry-launch.desktop"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    WTP_PASS_FIXED(ShWaitWindowNamed(@"--classname wtpentry", 15.0), "S-SHELL-140",
                   "opening a desktop entry runs its command");
    ShSh(@"pkill -u $(id -u) -x wtpentry", NULL);
    ShWaitNoWindowNamed(@"--classname wtpentry", 10.0);
    ShX(@"key Return"); /* the old application asks which program to use */
    [client waitUntilIdle: 10.0];

    [client.app selectItems: [NSArray arrayWithObject: @"wtpterm.desktop"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    {
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 15.0];

      while ([[NSString stringWithContentsOfFile: marker] rangeOfString: @"/dev/"].length == 0
             && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
    }
    WTP_PASS_FIXED([[NSString stringWithContentsOfFile: marker] hasPrefix: @"/dev/"], "S-SHELL-140",
                   "a terminal entry runs in a terminal window");
    ShX(@"key Return");
    [client waitUntilIdle: 10.0];

    /* Kept in the Dock by a drag onto the Workspace tile, under its name,
     * and launched from there. */
    ShDragOntoTile(client, n, @"wtpentry-launch.desktop", @"Workspace");
    WTP_PASS_FIXED(ShWaitTile(client, @"Wtp Launcher"), "S-DOCK-070",
                   "a desktop entry can be kept in the Dock under its name");
    ShDragOntoTile(client, n, @"wtpentry", @"Workspace");
    WTP_PASS_FIXED(ShWaitTile(client, @"wtpentry"), "S-DOCK-070",
                   "a plain program can be kept in the Dock");
    if (ShTileNamed(client, @"Wtp Launcher") != nil)
      {
        ShClickTile(client, @"Wtp Launcher");
        PASS(ShWaitWindowNamed(@"--classname wtpentry", 15.0),
             "S-DOCK-070 a click on the kept launcher runs its command")
        PASS([[ShTileNamed(client, @"Wtp Launcher") objectForKey: WTPTileRunning] boolValue],
             "S-DOCK-070 and its tile shows it running")
        ShSh(@"pkill -u $(id -u) -x wtpentry", NULL);
        ShWaitNoWindowNamed(@"--classname wtpentry", 10.0);
      }

    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("launchers")

  START_SET("failed applications")
    NSString *root, *app;
    NSDictionary *w;
    NSNumber *n;
    NSString *said;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"failing");
    app = [root stringByAppendingPathComponent: @"WtpCrash.app"];
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{NSExecutable = WtpCrash;}");
    ShWrite([app stringByAppendingPathComponent: @"WtpCrash"],
            @"#!/bin/sh\necho oops >&2\nsleep 3\nkill -SEGV $$\n");
    ShSh([NSString stringWithFormat: @"chmod +x '%@/WtpCrash'", app], NULL);
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];
    [client.app selectItems: [NSArray arrayWithObject: @"WtpCrash.app"] inWindow: n];
    [client waitUntilIdle: 10.0];
    {
      /* A window that was open before may close meanwhile, so a new
       * window is looked for, not a higher count; the theme may show the
       * alert in a panel window it keeps, so its log of showing it counts
       * too. */
      NSSet *before = ShXWindowIds();
      BOOL raised = NO;

      ShSetReplyTimeout(client, 8.0);
      NS_DURING
        [client.app performMenuItem: @"File > Open"];
      NS_HANDLER
      NS_ENDHANDLER
      /* The program crashes 3 seconds after it starts; the end of a child
       * reaches the run loop late on a loaded machine (CI took 9
       * seconds), and an earlier test's alert is the last one logged
       * until this one comes.  The theme may log the alert after its
       * window maps, so wait for the alert's text itself. */
      {
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 60.0];
        BOOL logged = NO;

        do
          {
            NSMutableSet *added;

            [NSThread sleepForTimeInterval: 0.5];
            said = ShLastAlertText();
            logged = [said rangeOfString: @"WtpCrash"].location != NSNotFound;
            added = [NSMutableSet setWithSet: ShXWindowIds()];
            [added minusSet: before];
            raised = raised || logged || [added count] > 0;
          }
        while (!logged && [deadline timeIntervalSinceNow] > 0);
      }
      PASS(raised, "S-SHELL-123 an application that crashes raises an alert")
      /* It is the toolkit's alert, which the theme logs, headed as the
       * classic one; its window has no title of its own. */
      PASS([said rangeOfString: @"title=\"Application Error\""].location != NSNotFound
           && [said rangeOfString: @"\"WtpCrash\" was ended by signal 11"].location != NSNotFound,
           "S-SHELL-123 the alert is headed as the classic one and says how it ended (%s)",
           WTPStr(said))
      /* The theme logs the alert before its window has the keyboard,
       * which Return needs. */
      [NSThread sleepForTimeInterval: 3.0];
      ShX(@"key Return");
      {
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
        BOOL modal = YES;

        while (modal && [deadline timeIntervalSinceNow] > 0)
          {
            NSArray *all = ShWindows(client);
            NSUInteger i;

            [NSThread sleepForTimeInterval: 0.2];
            modal = NO;
            for (i = 0; i < [all count]; i++)
              {
                modal = modal || [[[all objectAtIndex: i] objectForKey: WTPWindowModal] boolValue];
              }
          }
        PASS(!modal, "S-SHELL-123 Return dismisses it")
      }
      ShSetReplyTimeout(client, 60.0);
      [client waitUntilIdle: 10.0];
    }
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("failed applications")

  [pool release];
  return 0;
}
