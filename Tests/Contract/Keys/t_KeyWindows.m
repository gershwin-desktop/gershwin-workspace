/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_KeyWindows.m - Command-W and Command-I pressed as real keys (xdotool;
 * Command is the left Alt key).  Command-W closes the window in front,
 * whatever it is: Preferences, the Info and Summary Info windows, Look
 * Inside or the About panel, also when no folder window is open and the
 * Desktop was clicked last.
 * Command-I shows the Info window of the selection, of the folder with
 * nothing selected, and of the Desktop from the Desktop.  S-DESK-051,
 * S-INSP-001. */

#import "ViewersCommon.h"
#import "ShellHelpers.h"

static WTPClient *client;

static void Key(NSString *chord)
{
  ShX([NSString stringWithFormat: @"key %@", chord]);
  [NSThread sleepForTimeInterval: 0.8];
  [client waitUntilIdle: 20.0];
}

/* The visible windows, but for the Desktop and the Dock. */
static NSSet *Windows(void)
{
  NSArray *all = ShWindows(client);
  NSMutableSet *numbers = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSString *kind = [w objectForKey: WTPWindowKind];

      if ([[w objectForKey: WTPWindowVisible] boolValue] && ![kind isEqual: WTPKindDock]
          && ![kind isEqual: WTPKindDesktop])
        {
          [numbers addObject: [w objectForKey: WTPWindowNumber]];
        }
    }
  return numbers;
}

/* The one window that appeared since before, or nil. */
static NSNumber *NewSince(NSSet *before)
{
  NSMutableSet *now = [NSMutableSet setWithSet: Windows()];

  [now minusSet: before];
  return [now count] == 1 ? [now anyObject] : nil;
}

static BOOL Shown(NSNumber *number)
{
  return [Windows() containsObject: number];
}

/* Closes every folder window, so that nothing but the Desktop is left to
 * take the commands. */
static void CloseViewers(void)
{
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      [client.app closeWindow: [[viewers objectAtIndex: i] objectForKey: WTPWindowNumber]];
      [client waitUntilIdle: 20.0];
    }
}

/* A click on the bare Desktop, as the user makes it the front. */
static void ClickDesktop(void)
{
  ShX(@"mousemove 400 400 click 1");
  [NSThread sleepForTimeInterval: 1.0];
  [client waitUntilIdle: 20.0];
}

/* Opens a window by chord (by the About item when nil) and closes it with
 * Command-W; w, a folder window or nil, must stay. */
static void CheckClose(NSNumber *w, NSString *chord, const char *name)
{
  NSSet *before = Windows();
  NSNumber *panel = nil;
  BOOL opened, closed;

  if (chord != nil)
    {
      Key(chord);
    }
  else
    {
      VMenu(client, @"Workspace > About Workspace");
    }
  opened = VPOLL(5.0, (panel = NewSince(before)) != nil);
  PASS(opened, "%s opens a window", name)
  if (!opened)
    {
      return;
    }
  PASS(VPOLL(3.0, VFlag(client, panel, WTPWindowKey)), "the %s window (%s) is key", name,
       WTPStr(VProp(client, panel, WTPWindowTitle)))
  Key(@"alt+w");
  closed = VPOLL(3.0, !Shown(panel));
  PASS(closed, "S-DESK-051 alt+w closes the %s window", name)
  if (w != nil)
    {
      PASS(Shown(w), "S-DESK-051 alt+w with the %s window up leaves the folder window", name)
    }
  if (!closed)
    {
      [client.app closeWindow: panel];
      [client waitUntilIdle: 20.0];
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: Command-W and Command-I")
    NSString *root, *folder, *desk;
    NSNumber *dn;
    NSNumber *w;
    NSArray *panels;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    panels = ShWindowsOfKind(client, WTPKindPanel);
    for (i = 0; i < [panels count]; i++)
      {
        [client.app pressButton: @"OK"
                       inWindow: [[panels objectAtIndex: i] objectForKey: WTPWindowNumber]];
      }
    desk = [ShHome() stringByAppendingPathComponent: @"Desktop"];
    dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex: 0]
           objectForKey: WTPWindowNumber];
    root = VTempRoot(@"keywindows");
    folder = VMkdir(root, @"folder");
    VTouch(folder, @"apple.txt");

    /* With no folder window and the Desktop in front. */
    CloseViewers();
    ClickDesktop();
    CheckClose(nil, @"alt+comma", "Preferences (from the Desktop)");
    ClickDesktop();
    CheckClose(nil, @"alt+i", "Desktop Info");
    ClickDesktop();
    CheckClose(nil, nil, "About (from the Desktop)");
    ClickDesktop();
    CheckClose(nil, @"alt+y", "Look Inside (from the Desktop)");
    ClickDesktop();
    CheckClose(nil, @"ctrl+alt+i", "Desktop Summary Info");
    ShWrite([desk stringByAppendingPathComponent: @"wtp-keywin.txt"], @"a");
    [NSThread sleepForTimeInterval: 1.5];
    [client waitUntilIdle: 20.0];
    ClickDesktop();
    [client.app selectItems: [NSArray arrayWithObject: @"wtp-keywin.txt"] inWindow: dn];
    [client waitUntilIdle: 20.0];
    CheckClose(nil, @"alt+i", "Desktop item Info");
    [[NSFileManager defaultManager]
      removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-keywin.txt"] error: NULL];

    /* In front of a folder window. */
    w = VOpen(client, folder, YES);
    PASS(w != nil, "the fixture folder opens")
    VFocus(client, w);
    CheckClose(w, @"alt+i", "folder Info");
    VFocus(client, w);
    [client.app selectItems: [NSArray arrayWithObject: @"apple.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    CheckClose(w, @"alt+i", "item Info");
    /* S-INSP-001: an item's Info window that went behind comes forward
     * again, key, and no second one opens. */
    {
      NSSet *before = Windows();
      NSNumber *info = nil;

      Key(@"alt+i");
      PASS(VPOLL(5.0, (info = NewSince(before)) != nil), "alt+i opens the item's Info window")
      if (info != nil)
        {
          /* Focusing clears the selection, so it is made again. */
          VFocus(client, w);
          [client.app selectItems: [NSArray arrayWithObject: @"apple.txt"] inWindow: w];
          [client waitUntilIdle: 20.0];
          Key(@"alt+i");
          PASS(VPOLL(3.0, VFlag(client, info, WTPWindowKey)),
               "S-INSP-001 alt+i again brings the item's Info window forward, key")
          PASS([Windows() count] == [before count] + 1, "S-INSP-001 and opens no second one")
          [client.app closeWindow: info];
          [client waitUntilIdle: 20.0];
        }
    }
    VFocus(client, w);
    Key(@"alt+2");
    [client.app selectItems: [NSArray arrayWithObject: @"apple.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    CheckClose(w, @"alt+i", "item Info (list)");
    VFocus(client, w);
    Key(@"alt+3");
    [client.app selectItems: [NSArray arrayWithObject: @"apple.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    CheckClose(w, @"alt+i", "item Info (columns)");
    VFocus(client, w);
    Key(@"alt+1");
    VFocus(client, w);
    CheckClose(w, @"alt+comma", "Preferences");

    /* The Desktop clicked last while a folder window is open, moved off
     * the point clicked. */
    [client.app setFrame: @"{{20, 20}, {200, 150}}" ofWindow: w];
    [client waitUntilIdle: 20.0];
    ClickDesktop();
    CheckClose(w, @"alt+i", "Desktop Info (a folder open)");
    ClickDesktop();
    CheckClose(w, @"alt+comma", "Preferences (from the Desktop, a folder open)");

    VClose(client, w);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Keys: Command-W and Command-I")

  [pool release];
  return 0;
}
