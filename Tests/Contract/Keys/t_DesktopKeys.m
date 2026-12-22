/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopKeys.m - the keyboard on the Desktop, measured on the old
 * application: arrows move through the icon grid, Tab and typing select by
 * name, Return and Enter rename (not with two icons selected),
 * Command-Delete trashes, Command-O and Command-Down open a folder, and
 * Command-` cycles the key window between the Desktop and a folder window.
 * Real key presses, sent to the window the window manager gave the focus.
 * Cards: S-DESK-032, S-CORE-066 to S-CORE-072. */

#import "KeyProbe.h"

static NSNumber *dn;
static NSString *desk;

static void Press(NSString *keys)
{
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool key --delay 80 %@",
                                  ShDisplay(), keys],
       NULL);
  [client waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:0.6];
}

static BOOL DeskKey(void)
{
  return VFlag(client, dn, WTPWindowKey);
}

static BOOL Has(NSString *name)
{
  return
      [[NSFileManager defaultManager] fileExistsAtPath:[desk stringByAppendingPathComponent:name]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: the Desktop")
  NSArray *panels, *names;
  NSString *p;
  NSUInteger i;
  NSNumber *vn;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  names = [NSArray arrayWithObjects:@"alpha.txt", @"beta.txt", @"gamma.txt", nil];
  for (i = 0; i < [names count]; i++) {
    ShWrite([desk stringByAppendingPathComponent:[names objectAtIndex:i]], @"a");
  }
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[desk stringByAppendingPathComponent:@"dirx"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [NSThread sleepForTimeInterval:2.0];
  [client waitUntilIdle:10.0];
  dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];
  panels = ShWindowsOfKind(client, WTPKindPanel);
  for (i = 0; i < [panels count]; i++) {
    [client.app pressButton:@"OK" inWindow:[[panels objectAtIndex:i] objectForKey:WTPWindowNumber]];
  }
  [NSThread sleepForTimeInterval:1.0];

  /* a click on bare Desktop leaves it with the keyboard and nothing selected */
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove 400 400 click 1",
                                  ShDisplay()],
       NULL);
  [NSThread sleepForTimeInterval:1.0];
  [client waitUntilIdle:10.0];
  PASS(DeskKey() && [SelOf(dn) isEqual:@""],
       "a click on the bare Desktop gives it the keys, nothing selected")

  /* arrows: the first one takes the top icon of the right column, Down
   * goes down the column, Left finds nothing, Up goes back */
  Press(@"Right");
  PASS([SelOf(dn) isEqual:@"System Disk"],
       "S-CORE-066 Right with nothing selected selects the disk (%s)", [SelOf(dn) UTF8String])
  Press(@"Right");
  PASS([SelOf(dn) isEqual:@"System Disk"], "S-CORE-066 Right at the edge stays")
  Press(@"Down");
  PASS([SelOf(dn) isEqual:@"alpha.txt"], "S-CORE-066 Down selects the icon below (%s)",
       [SelOf(dn) UTF8String])
  Press(@"Left");
  PASS([SelOf(dn) isEqual:@"alpha.txt"], "S-CORE-066 Left with no icon there stays")
  Press(@"Up");
  PASS([SelOf(dn) isEqual:@"System Disk"], "S-CORE-066 Up goes back")
  Press(@"shift+Down");
  PASS([SelOf(dn) rangeOfString:@"alpha.txt"].location != NSNotFound &&
           [SelOf(dn) rangeOfString:@"System Disk"].location != NSNotFound,
       "S-CORE-058 Shift-Down extends the selection (%s)", [SelOf(dn) UTF8String])

  /* Tab walks the names, stops at the ends, and Shift-Tab with nothing
   * selected takes the last */
  Press(@"Escape");
  PASS([SelOf(dn) isEqual:@""], "S-CORE-099 Escape drops the selection")
  Press(@"Tab");
  PASS([SelOf(dn) isEqual:@"alpha.txt"],
       "S-CORE-068 Tab with nothing selected selects the first name")
  Press(@"Tab");
  Press(@"Tab");
  Press(@"Tab");
  PASS([SelOf(dn) isEqual:@"gamma.txt"], "S-CORE-068 Tab steps in name order (%s)",
       [SelOf(dn) UTF8String])
  Press(@"Tab");
  Press(@"Tab");
  PASS([SelOf(dn) isEqual:@"System Disk"], "S-CORE-068 Tab stops at the last name (%s)",
       [SelOf(dn) UTF8String])
  Press(@"Escape");
  Press(@"shift+Tab");
  PASS([SelOf(dn) isEqual:@"System Disk"],
       "S-CORE-068 Shift-Tab with nothing selected selects the last name")

  /* typing selects by prefix; a pause starts a new prefix */
  Press(@"Escape");
  Press(@"g");
  PASS([SelOf(dn) isEqual:@"gamma.txt"], "S-CORE-072 typing g selects gamma.txt")
  Press(@"Escape");
  Press(@"a");
  Press(@"l");
  PASS([SelOf(dn) isEqual:@"alpha.txt"], "S-CORE-072 typing al selects alpha.txt")
  [NSThread sleepForTimeInterval:1.4];
  Press(@"d");
  PASS([SelOf(dn) isEqual:@"dirx"], "S-CORE-072 after a pause d starts a new prefix")

  /* Return and Enter rename, with the extension kept; two icons do not */
  Press(@"Escape");
  Press(@"b");
  Press(@"Return");
  Press(@"y");
  Press(@"y");
  Press(@"Return");
  [NSThread sleepForTimeInterval:1.0];
  PASS(Has(@"yy.txt") && !Has(@"beta.txt"),
       "S-DESK-032 Return renames the selected icon, keeping its extension")
  Press(@"Escape");
  Press(@"y");
  Press(@"KP_Enter");
  Press(@"w");
  Press(@"KP_Enter");
  [NSThread sleepForTimeInterval:1.0];
  PASS(Has(@"w.txt") && !Has(@"yy.txt"), "S-DESK-032 Enter renames as Return does")
  Press(@"Escape");
  Press(@"Tab");
  Press(@"shift+Down");
  p = SelOf(dn);
  Press(@"Return");
  Press(@"q");
  Press(@"Return");
  [NSThread sleepForTimeInterval:0.6];
  PASS([p rangeOfString:@","].location != NSNotFound && Has(@"alpha.txt") && Has(@"w.txt") &&
           !Has(@"q.txt") && !Has(@"qalpha.txt"),
       "S-DESK-032 Return with two icons selected (%s) renames nothing", [p UTF8String])

  /* Command-Delete trashes the selection */
  Press(@"Escape");
  Press(@"g");
  Press(@"alt+BackSpace");
  [NSThread sleepForTimeInterval:1.5];
  PASS(!Has(@"gamma.txt"), "S-CORE-070 Command-Delete moves the selected icon to the Trash")

  /* Command-O and Command-Down open a folder in its own window,
   * Command-W closes it and the Desktop has the keys again */
  Press(@"Escape");
  Press(@"d");
  Press(@"alt+o");
  PASS(VPOLL(5.0,
             [VViewersShowing(client, [desk stringByAppendingPathComponent:@"dirx"]) count] == 1),
       "S-CORE-070 Command-O opens the folder in a window")
  PASS(!DeskKey(), "the folder window has the keys")
  Press(@"alt+w");
  PASS(VPOLL(5.0,
             [VViewersShowing(client, [desk stringByAppendingPathComponent:@"dirx"]) count] == 0) &&
           DeskKey(),
       "Command-W closes it and the Desktop is key again")
  Press(@"Escape");
  Press(@"d");
  Press(@"alt+Down");
  PASS(VPOLL(5.0,
             [VViewersShowing(client, [desk stringByAppendingPathComponent:@"dirx"]) count] == 1),
       "S-CORE-070 Command-Down opens the folder as well")
  Press(@"alt+w");

  /* Command-` cycles the folder windows only: with one folder window
   * the Desktop does not get the keys, with two they pass between the
   * folder windows */
  vn = [[client.app openFolder:desk newBrowser:NO] objectForKey:WTPKeyWindow];
  [client waitUntilIdle:20.0];
  [client.app setFrame:@"{{20, 20}, {300, 200}}" ofWindow:vn];
  [client waitUntilIdle:20.0];
  PASS(VFlag(client, vn, WTPWindowKey) && !DeskKey(), "the new folder window is key")
  Press(@"alt+grave");
  PASS(VFlag(client, vn, WTPWindowKey) && !DeskKey(),
       "Command-` with one folder window does not hand the keys to the Desktop")
  {
    NSString *sub = [desk stringByAppendingPathComponent:@"dirx"];
    NSNumber *v2 = [[client.app openFolder:sub newBrowser:NO] objectForKey:WTPKeyWindow];

    [client waitUntilIdle:20.0];
    [client.app setFrame:@"{{340, 20}, {300, 200}}" ofWindow:v2];
    [client waitUntilIdle:20.0];
    PASS(VPOLL(5.0, VFlag(client, v2, WTPWindowKey)), "the second folder window is key")
    /* the window manager hands the focus over asynchronously */
    [NSThread sleepForTimeInterval:1.5];
    Press(@"alt+grave");
    PASS(VPOLL(3.0,
               VFlag(client, vn, WTPWindowKey) && !VFlag(client, v2, WTPWindowKey) && !DeskKey()),
         "Command-` hands the keys to the other folder window")
    Press(@"alt+grave");
    PASS(VPOLL(3.0,
               VFlag(client, v2, WTPWindowKey) && !VFlag(client, vn, WTPWindowKey) && !DeskKey()),
         "and back")
    VClose(client, v2);
  }
  VClose(client, vn);

  for (i = 0; i < [names count]; i++) {
    [[NSFileManager defaultManager]
        removeItemAtPath:[desk stringByAppendingPathComponent:[names objectAtIndex:i]]
                   error:NULL];
  }
  [[NSFileManager defaultManager] removeItemAtPath:[desk stringByAppendingPathComponent:@"w.txt"]
                                             error:NULL];
  [[NSFileManager defaultManager] removeItemAtPath:[desk stringByAppendingPathComponent:@"dirx"]
                                             error:NULL];
  END_SET("Keys: the Desktop")

  [pool release];
  return 0;
}
