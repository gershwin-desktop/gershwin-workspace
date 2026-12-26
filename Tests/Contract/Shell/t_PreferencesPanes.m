/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PreferencesPanes.m - what the panes of the Preferences window show
 * (Search.md section 3), in either application; see PreferencesPanes.h. */

#import "PreferencesPanes.h"

/* S-PREF-101: with no program stored, the field shows the one used. */
static void PPTerminal(WTPClient *client)
{
  NSDictionary *w = PPOpen(client);
  NSArray *fields;

  PASS(w != nil, "S-PREF-101 the Preferences window opens")
  if (w == nil)
    {
      return;
    }
  w = PWChoose(client, w, @"Terminal");
  fields = PPControlsOfKind(client, w, @"textField");
  WTP_PASS_FIXED([fields count] >= 1
                 && [[[fields objectAtIndex: 0] objectForKey: WTPControlTitle]
                      isEqual: @"xterm"], "S-PREF-101",
                 "the Terminal pane's program field reads xterm when none is stored (%s)",
                 WTPStr([fields description]));
  [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
  [client waitUntilIdle: 5.0];
}

/* The text of a file, nil when it cannot be read. */
static NSString *PPText(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

/* S-PREF-106: the Files tab edits the .hidden file of the folder selected
 * last: Load lists its names, an arrow moves a selected name to the Hidden
 * list and Activate changes writes the file. */
static void PPHiddenFiles(WTPClient *client)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *home = [NSHomeDirectory() stringByResolvingSymlinksInPath];
  NSString *root = [home stringByAppendingPathComponent: @"wtp-hidden-files"];
  NSString *file = [root stringByAppendingPathComponent: @".hidden"];
  NSArray *names = [NSArray arrayWithObjects: @"a", @"b", @"c", nil];
  NSDictionary *w, *viewer;
  NSArray *tables, *buttons;
  NSDate *deadline;
  NSUInteger i;
  BOOL loaded = NO, written = NO;

  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < [names count]; i++)
    {
      [fm createFileAtPath: [root stringByAppendingPathComponent: [names objectAtIndex: i]]
                  contents: [NSData data]
                attributes: nil];
    }
  [@"a\n" writeToFile: file atomically: NO encoding: NSUTF8StringEncoding error: NULL];
  [client.app openFolder: home newBrowser: YES];
  [client waitUntilIdle: 20.0];
  viewer = [client windowForPath: home];
  w = PPOpen(client);
  PASS(w != nil, "S-PREF-106 the Preferences window opens")
  if (w == nil)
    {
      return;
    }
  w = PWChoose(client, w, @"Hidden Files");
  [client.app selectItems: [NSArray arrayWithObject: @"wtp-hidden-files"]
                 inWindow: [viewer objectForKey: WTPWindowNumber]];
  [client waitUntilIdle: 20.0];
  /* Selecting brings the viewer forward; the menu brings the Preferences
   * window back in front of it. */
  [client.app performMenuItem: @"Workspace > Preferences..."];
  [client waitUntilIdle: 20.0];
  w = PWWindow(client);
  WTP_PASS_FIXED(w != nil
                 && [WTPClient succeeded:
                                 [client.app pressButton: @"Load"
                                                inWindow: [w objectForKey: WTPWindowNumber]]],
                 "S-PREF-106", "the Files tab has a Load button");
  [client waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 1.0];
  tables = PPControlsOfKind(client, w, @"table");
  buttons = PPControlsOfKind(client, w, @"button");
  /* The first row of the Shown list, b, is selected and the arrow that
   * points to the Hidden list pressed. */
  if ([tables count] == 2)
    {
      NSMutableDictionary *row = [[[tables objectAtIndex: 1] mutableCopy] autorelease];
      NSRect f = NSRectFromString([row objectForKey: WTPControlFrame]);

      [row setObject: NSStringFromRect(NSMakeRect(NSMinX(f) + 4, NSMinY(f) + 2, 20, 12))
              forKey: WTPControlFrame];
      /* The first click may only bring the window forward. */
      PPClickControl(client, w, row);
      [client waitUntilIdle: 5.0];
      PPClickControl(client, w, row);
      [client waitUntilIdle: 5.0];
      loaded = YES;
    }
  for (i = 0; loaded && i < [buttons count]; i++)
    {
      if ([[[buttons objectAtIndex: i] objectForKey: WTPControlTitle] length] == 0)
        {
          PPClickControl(client, w, [buttons objectAtIndex: i]);
          break;
        }
    }
  [client waitUntilIdle: 20.0];
  WTP_PASS_FIXED(loaded && [PPText(file) isEqual: @"a\n"], "S-PREF-106",
                 "the Files tab shows the Hidden and Shown lists, and moving a name writes "
                 "nothing yet (%s)", WTPStr(PPText(file)));
  [client.app pressButton: @"Activate changes" inWindow: [w objectForKey: WTPWindowNumber]];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (!(written = [PPText(file) isEqual: @"a\nb\n"]) && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  WTP_PASS_FIXED(written, "S-PREF-106",
                 "Activate changes writes the hidden names into the folder's .hidden file (%s)",
                 WTPStr(PPText(file)));
  [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
  [client.app closeWindow: [viewer objectForKey: WTPWindowNumber]];
  [client waitUntilIdle: 5.0];
  [fm removeItemAtPath: root error: NULL];
}

/* S-PREF-107: the Desktop pane shows the background on a small desktop
 * shaped as the screen. */
static void PPDesktopPreview(WTPClient *client)
{
  NSDictionary *w = PPOpen(client);
  NSArray *images;
  NSSize screen = PWScreenSize();
  NSRect f = NSZeroRect;

  PASS(w != nil, "S-PREF-107 the Preferences window opens")
  if (w == nil)
    {
      return;
    }
  w = PWChoose(client, w, @"Desktop");
  images = PPControlsOfKind(client, w, @"image");
  if ([images count] == 1)
    {
      f = NSRectFromString([[images objectAtIndex: 0] objectForKey: WTPControlFrame]);
    }
  WTP_PASS_FIXED(NSHeight(f) > 40
                 && fabs(NSWidth(f) / NSHeight(f) - screen.width / screen.height) < 0.05,
                 "S-PREF-107", "the Desktop pane previews the background shaped as the "
                 "screen (%s)", WTPStr(images));
  [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
  [client waitUntilIdle: 5.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: the panes of the Preferences window")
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
  [client waitUntilIdle: 20.0];
  PPTerminal(client);
  PPHiddenFiles(client);
  PPDesktopPreview(client);
  END_SET("Shell: the panes of the Preferences window")
  [pool release];
  return 0;
}
