/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LiveInspector.m - the live Inspector (S-INSP-501, S-INSP-502).  Off,
 * as it is out of the box and as the old application has it, there is no
 * File > Show Inspector and Option-Command-I opens nothing.  Turned on in
 * the Icons pane of the Preferences, Show Inspector opens one window that
 * follows the selection: an item's Info, the summary for several, and the
 * command closes it again.  Turning the setting off takes the command away. */

#import "PreferencesWindow.h"

static NSString *const Setting = @"Inspector follows the selection";
/* The modifier masks of Command and Option in an NSEvent. */
static const NSUInteger CommandMask = 1 << 20;
static const NSUInteger OptionMask = 1 << 19;

/* The visible windows titled title, numbers only. */
static NSArray *Titled(WTPClient *c, NSString *title)
{
  NSMutableArray *out = [NSMutableArray array];
  NSArray *all = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowTitle] isEqual: title]
          && [[w objectForKey: WTPWindowVisible] boolValue])
        {
          [out addObject: [w objectForKey: WTPWindowNumber]];
        }
    }
  return out;
}

/* Polls until a visible window is titled title; its number, or nil. */
static NSNumber *WaitTitled(WTPClient *c, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      [c waitUntilIdle: 5.0];
      if ([Titled(c, title) count] > 0)
        {
          return [Titled(c, title) objectAtIndex: 0];
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Opens the Preferences, shows the Icons pane and clicks the setting's
 * check box; NO when the application offers no such box. */
static BOOL ToggleSetting(WTPClient *c)
{
  NSDictionary *w;
  BOOL pressed;

  [c.app performMenuItem: @"Workspace > Preferences..."];
  w = PWWaitShown(c, YES, 10.0);
  if (w == nil)
    {
      return NO;
    }
  w = PWChoose(c, w, @"Icons");
  pressed = [WTPClient succeeded: [c.app pressButton: Setting
                                            inWindow: [w objectForKey: WTPWindowNumber]]];
  [c waitUntilIdle: 10.0];
  [c.app closeWindow: [w objectForKey: WTPWindowNumber]];
  [c waitUntilIdle: 10.0];
  return pressed;
}

static void Select(WTPClient *c, NSNumber *viewer, NSArray *names)
{
  [c.app selectItems: names inWindow: viewer];
  [c waitUntilIdle: 10.0];
  [NSThread sleepForTimeInterval: 0.5];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSString *root = [ShHome() stringByAppendingPathComponent: @"LiveInspector"];
  NSNumber *viewer = nil;

  client = [WTPClient connectWithTimeout: 3.0];
  [[NSFileManager defaultManager] createDirectoryAtPath: root
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  ShWrite([root stringByAppendingPathComponent: @"a.txt"], @"a");
  ShWrite([root stringByAppendingPathComponent: @"b.txt"], @"b");
  if (client != nil)
    {
      viewer = [ShPlain([client.app openFolder: root newBrowser: NO]) objectForKey: WTPKeyWindow];
      [client waitUntilIdle: 20.0];
    }

  START_SET("S-INSP-501 off: no live Inspector")
    if (client == nil || viewer == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    PASS(ShMenuItem(client, @"File > Show Inspector") == nil,
         "out of the box the File menu has no Show Inspector")
    Select(client, viewer, [NSArray arrayWithObject: @"a.txt"]);
    [client.app typeKeys: @"{cmd+alt+i}" inWindow: viewer];
    [client waitUntilIdle: 10.0];
    [NSThread sleepForTimeInterval: 1.0];
    PASS([Titled(client, @"a.txt Info") count] == 0, "and Option-Command-I opens no window")
  END_SET("S-INSP-501 off: no live Inspector")

  START_SET("S-INSP-502 on: one window follows the selection")
    NSDictionary *item;
    NSNumber *single = nil;
    NSNumber *summary = nil;
    BOOL on;

    if (client == nil || viewer == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    on = ToggleSetting(client);
    WTP_PASS_FIXED(on, "S-INSP-501", "the Icons pane offers \"%s\"", [Setting UTF8String]);
    if (on)
      {
        item = ShMenuItem(client, @"File > Show Inspector");
        PASS(item != nil && [[item objectForKey: WTPMenuKey] isEqual: @"i"]
             && ([[item objectForKey: WTPMenuModifiers] unsignedIntegerValue]
                 & (CommandMask | OptionMask)) == (CommandMask | OptionMask),
             "turned on, File > Show Inspector is there with Option-Command-I")
        Select(client, viewer, [NSArray arrayWithObject: @"a.txt"]);
        [client.app typeKeys: @"{cmd+alt+i}" inWindow: viewer];
        single = WaitTitled(client, @"a.txt Info", 10.0);
        PASS(single != nil, "Option-Command-I shows the selected item's Info")
        Select(client, viewer, [NSArray arrayWithObject: @"b.txt"]);
        PASS(single != nil && [WaitTitled(client, @"b.txt Info", 10.0) isEqual: single],
             "selecting another item shows it in the same window")
        Select(client, viewer, [NSArray arrayWithObjects: @"a.txt", @"b.txt", nil]);
        summary = WaitTitled(client, @"Summary Info", 10.0);
        PASS(summary != nil && [Titled(client, @"b.txt Info") count] == 0,
             "two selected items are summed up in its place")
        [client.app performMenuItem: @"File > Show Inspector"];
        [client waitUntilIdle: 10.0];
        [NSThread sleepForTimeInterval: 1.0];
        PASS([Titled(client, @"Summary Info") count] == 0, "Show Inspector again closes it")
        ToggleSetting(client);
        PASS(ShMenuItem(client, @"File > Show Inspector") == nil,
             "turned off again, the command is gone")
      }
  END_SET("S-INSP-502 on: one window follows the selection")

  if (client != nil)
    {
      ShCloseViewersUnder(client, root);
    }
  [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
