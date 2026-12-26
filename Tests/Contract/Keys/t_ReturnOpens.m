/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ReturnOpens.m - Option-Return and Control-Return in a browsing window
 * open the selection as File > Open does, measured on the old application:
 * each selected folder comes up in a browsing window of its own, in front,
 * and the window the keys were typed in stays where it was, on the same
 * folder, with the same selection.  A bare Return renames instead and
 * Shift-Return does nothing (S-CORE-070). */

#import "ViewersCommon.h"
#import "ShellHelpers.h"

static WTPClient *client;

/* The browsing window of path that is key, or nil. */
static NSNumber *KeyWindowOf(NSString *path)
{
  NSArray *all = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([VCanon([w objectForKey: WTPWindowPath]) isEqual: VCanon(path)]
          && [[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowKey] boolValue]
          && ![[w objectForKey: WTPWindowSpatial] boolValue])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static void Press(NSNumber *w, NSArray *names, NSString *keys)
{
  VFocus(client, w);
  [client.app selectItems: names inWindow: w];
  [client waitUntilIdle: 20.0];
  [client.app typeKeys: keys inWindow: w];
  [client waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: Option-Return and Control-Return open in a new window")
    NSString *root, *one, *two, *three, *four;
    NSNumber *w;
    NSUInteger before;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"returnopens");
    one = VMkdir(root, @"one");
    two = VMkdir(root, @"two");
    three = VMkdir(root, @"three");
    four = VMkdir(root, @"four");
    w = VOpen(client, root, YES);

    before = VViewerCount(client);
    Press(w, [NSArray arrayWithObject: @"one"], @"{alt+return}");
    PASS(VPOLL(5.0, KeyWindowOf(one) != nil),
         "Option-Return opens the selected folder in a browsing window of its own, in front")
    PASS(VViewerCount(client) == before + 1, "one window more")
    PASS([VCanon(VProp(client, w, WTPWindowPath)) isEqual: VCanon(root)] && VSelected(client, w, @"one"),
         "the first window stays on its folder with its selection")
    PASS(![[[client itemNamed: @"one" inWindow: w] objectForKey: WTPItemEditing] boolValue],
         "nothing is being renamed")

    Press(w, [NSArray arrayWithObject: @"two"], @"{ctrl+return}");
    PASS(VPOLL(5.0, KeyWindowOf(two) != nil), "Control-Return does the same")

    Press(w, [NSArray arrayWithObjects: @"three", @"four", nil], @"{alt+return}");
    PASS(VPOLL(5.0, [VViewersShowing(client, three) count] == 1
                    && [VViewersShowing(client, four) count] == 1),
         "with two folders selected each opens in a window of its own")

    before = VViewerCount(client);
    Press(w, [NSArray arrayWithObject: @"one"], @"{shift+return}");
    [NSThread sleepForTimeInterval: 0.5];
    PASS(VViewerCount(client) == before
         && ![[[client itemNamed: @"one" inWindow: w] objectForKey: WTPItemEditing] boolValue],
         "Shift-Return opens and renames nothing")

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Keys: Option-Return and Control-Return open in a new window")

  [pool release];
  return 0;
}
