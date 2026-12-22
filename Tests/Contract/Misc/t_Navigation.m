/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Navigation.m - folder windows reacting to the file system and to
 * keys, drops and menus: Q-A-0153, Q-A-0160, Q-A-0225, Q-B-0096,
 * Q-B-0100, Q-B-0112, Q-B-0189. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

static WTPClient *client;

/* Some viewer window shows path. */
static BOOL viewerShows(NSString *path)
{
  NSArray *all = MSPlain([client.app windows]);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer]
          && [[w objectForKey: WTPWindowPath] isEqual: path])
        {
          return YES;
        }
    }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-A-0153 removed folder")
    NSString *root, *deep;
    NSNumber *win = nil;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"gone");
    deep = [root stringByAppendingPathComponent: @"sub/deep"];
    [fm createDirectoryAtPath: deep withIntermediateDirectories: YES attributes: nil error: NULL];
    MSOpen(client, deep, YES, &win);
    [fm removeItemAtPath: deep error: NULL];
    [client waitUntilIdle: 30.0];
    /* A window whose own folder goes away may close, as Finder's does; the
     * card's rule is that no view is left showing a folder that is gone.
     * Moving to the nearest existing folder applies to a view showing a
     * folder below its window's own, which needs in-window navigation. */
    MS_POLL(!viewerShows(deep), 5.0);
    PASS(!viewerShows(deep), "Q-A-0153 no window is left showing the removed folder")
    PASS([client.app wtpVersion] == 1, "Q-A-0153 the application still answers")
    {
      NSArray *all = MSPlain([client.app windows]);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer])
            {
              [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
            }
        }
    }
    [client waitUntilIdle: 30.0];
  END_SET("Q-A-0153 removed folder")

  START_SET("S-VIEW-045 a renamed folder above open windows")
  NSString *root, *docs, *deep;
  NSNumber *outer = nil, *inner = nil;
  NSArray *all;
  NSUInteger i, stale = 0;

  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  root = MSFreshRoot(@"renamed");
  docs = [root stringByAppendingPathComponent:@"docs"];
  deep = [docs stringByAppendingPathComponent:@"sub/deeper"];
  [fm createDirectoryAtPath:deep withIntermediateDirectories:YES attributes:nil error:NULL];
  MSOpen(client, docs, YES, &outer);
  MSOpen(client, deep, YES, &inner);
  [fm moveItemAtPath:docs toPath:[root stringByAppendingPathComponent:@"docs9"] error:NULL];
  [client waitUntilIdle:30.0];
  MS_POLL(!viewerShows(deep) && !viewerShows(docs), 10.0);
  all = MSPlain([client.app windows]);
  for (i = 0; i < [all count]; i++) {
    NSDictionary *w = [all objectAtIndex:i];
    NSString *path = [w objectForKey:WTPWindowPath];

    if ([[w objectForKey:WTPWindowKind] isEqual:WTPKindViewer] && [path hasPrefix:root]) {
      if (![fm fileExistsAtPath:path]) {
        stale++;
      }
      [client.app closeWindow:[w objectForKey:WTPWindowNumber]];
    }
  }
  PASS(stale == 0, "S-VIEW-045 no window keeps a path that is gone (%lu)", (unsigned long)stale)
  [client waitUntilIdle:30.0];
  END_SET("S-VIEW-045 a renamed folder above open windows")

  START_SET("Q-A-0160 drop lands where released")
    NSString *root, *sub1, *sub2;
    NSNumber *win = nil;
    NSDictionary *a;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"drop");
    sub1 = [root stringByAppendingPathComponent: @"sub1"];
    sub2 = [root stringByAppendingPathComponent: @"sub2"];
    [fm createDirectoryAtPath: sub1 withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: sub2 withIntermediateDirectories: YES attributes: nil error: NULL];
    MSWriteFile(root, @"a.txt", @"x");
    MSWriteFile(root, @"b.txt", @"x");
    MSOpen(client, root, YES, &win);
    a = [client.app dragItems: [NSArray arrayWithObject: @"a.txt"]
                     inWindow: win
                       toPath: sub2
                    modifiers: @""];
    PASS([WTPClient succeeded: a], "Q-A-0160 the drag is accepted (%s)", WTPStr([a objectForKey: WTPKeyError]))
    [client waitUntilIdle: 30.0];
    MS_POLL([fm fileExistsAtPath: [sub2 stringByAppendingPathComponent: @"a.txt"]], 10.0);
    PASS([fm fileExistsAtPath: [sub2 stringByAppendingPathComponent: @"a.txt"]]
             && ![fm fileExistsAtPath: [sub1 stringByAppendingPathComponent: @"a.txt"]]
             && ![fm fileExistsAtPath: [root stringByAppendingPathComponent: @"a.txt"]],
         "Q-A-0160 the item landed in the folder it was released on and nowhere else")
    PASS([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"b.txt"]],
         "Q-A-0160 items that were not dragged stay")
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-A-0160 drop lands where released")

  START_SET("Q-A-0225 paging keys keep the selection")
    NSString *root;
    NSNumber *win = nil;
    NSArray *keys = [NSArray arrayWithObjects: @"{pagedown}", @"{end}", @"{pageup}", @"{home}", nil];
    NSString *last;
    NSUInteger i;
    int k;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"paging");
    for (k = 0; k < 80; k++)
      {
        MSWriteFile(root, [NSString stringWithFormat: @"f%03d.txt", k], @"x");
      }
    MSOpen(client, root, YES, &win);
    [client.app setFrame: @"{{50, 100}, {400, 300}}" ofWindow: win];
    [client waitUntilIdle: 30.0];
    [client.app selectItems: [NSArray arrayWithObject: @"f010.txt"] inWindow: win];
    [client waitUntilIdle: 30.0];
    last = MSFirstVisible(client, win);
    for (i = 0; i < [keys count]; i++)
      {
        NSString *key = [keys objectAtIndex: i];
        NSString *now;

        [client.app typeKeys: key inWindow: win];
        [client waitUntilIdle: 30.0];
        now = MSFirstVisible(client, win);
        PASS([MSSelectedNames(client, win) isEqual: [NSArray arrayWithObject: @"f010.txt"]],
             "Q-A-0225 %s leaves the selection alone", WTPStr(key))
        PASS(now != nil && ![now isEqual: last], "Q-A-0225 %s scrolls (first visible %s -> %s)", WTPStr(key),
             WTPStr(last), WTPStr(now))
        last = now;
      }
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-A-0225 paging keys keep the selection")

  START_SET("Q-B-0189 order of items")
    NSString *root;
    NSNumber *win = nil;
    NSArray *names = [NSArray arrayWithObjects: @"b", @"B", @"a", @"_x", @"Z", @"10", @"9",
                                                @"\xc3\xa9", @"A b", nil];
    NSArray *shown;
    NSUInteger i;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"order");
    for (i = 0; i < [names count]; i++)
      {
        MSWriteFile(root, [names objectAtIndex: i], @"x");
      }
    /* The card asks that a stack orders like a folder window.  The window
     * order is Finder's: digits by value, case ignored, accented letters
     * with their base letter, so not the byte order of the C locale. */
    MSOpen(client, root, YES, &win);
    shown = [client itemNamesInWindow: win];
    PASS([shown count] == [names count], "Q-B-0189 all items are listed (%s)", WTPStr(shown))
    PASS([shown indexOfObject: @"9"] < [shown indexOfObject: @"10"],
         "Q-B-0189 digits sort by value (%s)", WTPStr(shown))
    PASS([shown indexOfObject: @"a"] < [shown indexOfObject: @"B"]
           && [shown indexOfObject: @"b"] < [shown indexOfObject: @"Z"],
         "Q-B-0189 case is ignored (%s)", WTPStr(shown))
    PASS([shown indexOfObject: @"\xc3\xa9"] < [shown indexOfObject: @"Z"],
         "Q-B-0189 an accented letter sorts with its base letter (%s)", WTPStr(shown))
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-B-0189 order of items")

  START_SET("Q-B-0096 recent folders menu")
    NSString *root, *sub;
    NSNumber *win = nil;
    NSArray *first, *second;
    NSString *wanted;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"recent");
    sub = [root stringByAppendingPathComponent: @"vanishing-folder"];
    [fm createDirectoryAtPath: sub withIntermediateDirectories: YES attributes: nil error: NULL];
    MSOpen(client, sub, YES, &win);
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
    wanted = @"Go > Recent Folders > vanishing-folder";
    first = MSPlain([client.app menuItemsUnder: @"Go > Recent Folders"]);
    PASS([[first valueForKey: WTPMenuPath] containsObject: wanted],
         "Q-B-0096 an opened folder is offered under Recent Folders")
    /* The window that takes the key is open before the folder goes: opening
     * a folder rebuilds the list at once. */
    MSOpen(client, root, YES, &win);
    [fm removeItemAtPath: sub error: NULL];
    /* A key equivalent that matches no item walks every menu, the Recent
     * Folders submenu too, whose list shrinks there now that the folder is
     * gone; the walk must not run past the shortened list. */
    {
      BOOL answered = NO;

      NS_DURING
        {
          answered = [WTPClient succeeded: [client.app typeKeys: @"{cmd+ctrl+alt+q}" inWindow: win]]
            && [client waitUntilIdle: 10.0];
        }
      NS_HANDLER
        {
          answered = NO;
        }
      NS_ENDHANDLER
      PASS(answered, "Q-B-0096 a key equivalent after a recent folder was deleted is handled")
      [client.app closeWindow: win];
      [client waitUntilIdle: 30.0];
    }
    first = MSPlain([client.app menuItemsUnder: @"Go > Recent Folders"]);
    second = MSPlain([client.app menuItemsUnder: @"Go > Recent Folders"]);
    PASS(![[first valueForKey: WTPMenuPath] containsObject: wanted],
         "Q-B-0096 a deleted folder is not offered when the submenu opens")
    PASS([[first valueForKey: WTPMenuPath] isEqual: [second valueForKey: WTPMenuPath]],
         "Q-B-0096 opening the submenu again does not grow or reorder it (%lu items)",
         (unsigned long)[first count])
  END_SET("Q-B-0096 recent folders menu")

  START_SET("Q-B-0100 no modal alert for information")
    NSUInteger before, after;
    NSDictionary *a;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    before = [[client.app windows] count];
    a = [client.app performMenuItem: @"View > View Behavior > Set Browsing as Default"];
    [client waitUntilIdle: 30.0];
    after = [[client.app windows] count];
    PASS([WTPClient succeeded: a] && after == before && [client.app wtpVersion] == WTPProtocolVersion,
         "Q-B-0100 setting the default viewer type shows no alert panel (%lu windows before, %lu after)",
         (unsigned long)before, (unsigned long)after)
  END_SET("Q-B-0100 no modal alert for information")

  START_SET("Q-B-0112 about panel more than once")
    NSDictionary *a;
    NSArray *all;
    NSUInteger i, panels = 0;
    int round;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    for (round = 0; round < 3; round++)
      {
        a = [client.app performMenuItem: @"Workspace > About Workspace"];
        [client waitUntilIdle: 30.0];
        PASS([WTPClient succeeded: a], "Q-B-0112 About is performed (round %d)", round + 1)
      }
    all = MSPlain([client.app windows]);
    for (i = 0; i < [all count]; i++)
      {
        NSDictionary *w = [all objectAtIndex: i];

        if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindPanel]
            && [[w objectForKey: WTPWindowTitle] hasPrefix: @"About"])
          {
            panels++;
            [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
          }
      }
    PASS(panels == 1 && [client.app wtpVersion] == WTPProtocolVersion,
         "Q-B-0112 the application is alive and there is one About panel (%lu)", (unsigned long)panels)
    [client waitUntilIdle: 30.0];
  END_SET("Q-B-0112 about panel more than once")

  [pool release];
  return 0;
}
