/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_KeyCommands.m - the keyboard commands of a browsing window, pressed as
 * real keys (xdotool; Command is the left Alt key): Command-W closes the
 * panel in front and not the folder window behind it, Command-J is a
 * toggle, the forward Delete key moves to the Trash, Command-Left and
 * Command-Right walk the history, and Go commands keep the window's view
 * unless the folder reached has a view chosen for it.  S-PREF-300,
 * S-OPS-402, S-DESK-051, S-VIEW-373. */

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

static void Select(NSNumber *w, NSString *name)
{
  VFocus(client, w);
  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [client waitUntilIdle: 20.0];
}

static NSString *Path(NSNumber *w)
{
  return VCanon(VProp(client, w, WTPWindowPath));
}

/* Opens a panel by its key and closes it with chord; the folder window w
 * must stay. */
static void CheckPanelKey(NSNumber *w, NSString *open, NSString *chord, const char *name)
{
  NSSet *before;
  NSNumber *panel;
  BOOL opened, closed;

  VFocus(client, w);
  before = Windows();
  if (open != nil)
    {
      Key(open);
    }
  else
    {
      VMenu(client, @"Workspace > About Workspace");
    }
  opened = VPOLL(5.0, (panel = NewSince(before)) != nil);
  PASS(opened, "%s opens a panel", name)
  if (!opened)
    {
      return;
    }
  Key(chord);
  closed = VPOLL(3.0, !Shown(panel));
  PASS(closed, "S-DESK-051 %s closes the %s panel", [chord UTF8String], name)
  PASS(Shown(w) && VViewerCount(client) == 1,
       "S-DESK-051 %s with the %s panel up leaves the folder window", [chord UTF8String], name)
  if (!closed)
    {
      [client.app closeWindow: panel];
      [client waitUntilIdle: 20.0];
    }
}

/* A modal dialog does not answer the protocol, so it is watched from the
 * X side. */
static void CheckGoToFolderKey(NSNumber *w)
{
  NSUInteger base;
  BOOL opened, closed;

  VFocus(client, w);
  base = ShXWindowCount();
  ShX(@"key alt+shift+g");
  opened = VPOLL(5.0, ShXWindowCount() > base);
  PASS(opened, "Go to Folder opens a dialog")
  if (!opened)
    {
      return;
    }
  [NSThread sleepForTimeInterval: 0.8];
  ShX(@"key alt+w");
  [NSThread sleepForTimeInterval: 1.5];
  PASS(ShXWindowCount() > base, "S-DESK-051 alt+w does not end the modal Go to Folder dialog")
  ShX(@"key Escape");
  PASS(VPOLL(3.0, ShXWindowCount() == base), "Escape closes the Go to Folder dialog")
  [client waitUntilIdle: 20.0];
  PASS(Shown(w), "S-DESK-051 alt+w with the Go to Folder dialog up leaves the folder window")
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keyboard commands of a folder window")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root, *folder, *child, *file, *bare, *inner, *fresh;
    NSNumber *w, *panel;
    NSSet *before;
    NSString *view;
    NSString *steps[] = {@"alt+Up", @"alt+bracketleft"};
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"keycommands");
    folder = VMkdir(root, @"folder");
    child = VMkdir(folder, @"child");
    VTouch(child, @"inner.txt");
    VTouch(folder, @"apple.txt");
    VTouch(folder, @"banana.txt");
    /* A folder no view is ever chosen for, and one inside it. */
    bare = VMkdir(root, @"bare");
    inner = VMkdir(bare, @"inner");
    fresh = VMkdir(bare, @"fresh");
    VTouch(inner, @"inner.txt");
    VTouch(fresh, @"fresh.txt");

    w = VOpen(client, folder, YES);
    PASS(w != nil, "the fixture folder opens")

    CheckPanelKey(w, @"alt+comma", @"alt+w", "Preferences");
    CheckPanelKey(w, @"alt+j", @"alt+w", "View Options");
    CheckPanelKey(w, @"alt+shift+f", @"alt+w", "History");
    CheckPanelKey(w, nil, @"alt+w", "About");
    CheckGoToFolderKey(w);

    /* S-PREF-300: the key that shows View Options also puts it away. */
    VFocus(client, w);
    before = Windows();
    Key(@"alt+j");
    PASS(VPOLL(5.0, (panel = NewSince(before)) != nil), "alt+j shows View Options")
    Key(@"alt+j");
    PASS(VPOLL(3.0, !Shown(panel)), "S-PREF-300 alt+j again closes View Options")
    PASS(Shown(w), "S-PREF-300 the folder window stays")

    /* S-OPS-402: both delete keys move to the Trash. */
    file = [folder stringByAppendingPathComponent: @"apple.txt"];
    Select(w, @"apple.txt");
    Key(@"alt+Delete");
    PASS(VPOLL(5.0, ![fm fileExistsAtPath: file]),
         "S-OPS-402 Command with the forward Delete key moves the file to the Trash")
    file = [folder stringByAppendingPathComponent: @"banana.txt"];
    Select(w, @"banana.txt");
    Key(@"alt+BackSpace");
    PASS(VPOLL(5.0, ![fm fileExistsAtPath: file]),
         "S-OPS-402 Command-BackSpace moves the file to the Trash")

    /* S-VIEW-373: Command-Left and -Right are Back and Forward in icons. */
    VFocus(client, w);
    Key(@"alt+1");
    Select(w, @"child");
    Key(@"alt+Down");
    PASS(VPOLL(5.0, [Path(w) isEqual: VCanon(child)]), "Command-Down enters the folder")
    Key(@"alt+Left");
    PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(folder)]), "S-VIEW-373 Command-Left goes back")
    Key(@"alt+Right");
    PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(child)]), "S-VIEW-373 Command-Right goes forward")

    /* S-VIEW-373: going up or back keeps the window's view when the folder
     * reached has none chosen for it, and shows the one chosen for it
     * otherwise (the folder was set to icons above). */
    for (i = 0; i < 2; i++)
      {
        VClose(client, w);
        w = VOpen(client, bare, YES);
        VFocus(client, w);
        Select(w, @"inner");
        Key(@"alt+Down");
        VPOLL(5.0, [Path(w) isEqual: VCanon(inner)]);
        Key(@"alt+2");
        view = VProp(client, w, WTPWindowViewType);
        PASS([view isEqual: WTPViewTypeList], "the inner folder shows as a list")
        Key(steps[i]);
        PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(bare)]), "%s reaches the parent",
             [steps[i] UTF8String])
        view = VProp(client, w, WTPWindowViewType);
        PASS([view isEqual: WTPViewTypeList], "S-VIEW-373 %s keeps the list view (got %s)",
             [steps[i] UTF8String], [view UTF8String])

        VClose(client, w);
        w = VOpen(client, folder, YES);
        VFocus(client, w);
        Select(w, @"child");
        Key(@"alt+Down");
        VPOLL(5.0, [Path(w) isEqual: VCanon(child)]);
        Key(@"alt+2");
        Key(steps[i]);
        PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(folder)]), "%s reaches the parent set to icons",
             [steps[i] UTF8String])
        view = VProp(client, w, WTPWindowViewType);
        /* The old application keeps the window's view whatever the folder
         * stores. */
        WTP_PASS_FIXED([view isEqual: WTPViewTypeIcon], "S-VIEW-373",
                       "%s to a folder set to icons shows icons (got %s)",
                       [steps[i] UTF8String], [view UTF8String]);
      }

    /* S-VIEW-373: the list view walks the history by the same keys. */
    VClose(client, w);
    w = VOpen(client, folder, YES);
    VFocus(client, w);
    Key(@"alt+2");
    Select(w, @"child");
    Key(@"alt+Down");
    PASS(VPOLL(5.0, [Path(w) isEqual: VCanon(child)]), "Command-Down enters the folder of a list")
    Key(@"alt+Left");
    PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(folder)]),
         "S-VIEW-373 Command-Left goes back in a list")
    Key(@"alt+Right");
    PASS(VPOLL(3.0, [Path(w) isEqual: VCanon(child)]),
         "S-VIEW-373 Command-Right goes forward in a list")

    /* S-VIEW-373: entering a folder set to a list shows the list; entering
     * one no view was chosen for keeps the window's view. */
    VClose(client, w);
    w = VOpen(client, child, YES);
    VFocus(client, w);
    Key(@"alt+2");
    VClose(client, w);
    w = VOpen(client, folder, YES);
    VFocus(client, w);
    Key(@"alt+1");
    Select(w, @"child");
    Key(@"alt+Down");
    PASS(VPOLL(5.0, [Path(w) isEqual: VCanon(child)]), "Command-Down enters the folder")
    view = VProp(client, w, WTPWindowViewType);
    WTP_PASS_FIXED([view isEqual: WTPViewTypeList], "S-VIEW-373",
                   "entering a folder set to a list shows the list (got %s)", [view UTF8String]);
    VClose(client, w);
    w = VOpen(client, bare, YES);
    VFocus(client, w);
    Key(@"alt+3");
    Key(@"alt+1");
    Select(w, @"fresh");
    Key(@"alt+Down");
    PASS(VPOLL(5.0, [Path(w) isEqual: VCanon(fresh)]), "Command-Down enters a folder without a view")
    view = VProp(client, w, WTPWindowViewType);
    PASS([view isEqual: WTPViewTypeIcon],
         "S-VIEW-373 entering a folder no view was chosen for keeps icons (got %s)",
         [view UTF8String])

    VClose(client, w);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Keyboard commands of a folder window")

  [pool release];
  return 0;
}
