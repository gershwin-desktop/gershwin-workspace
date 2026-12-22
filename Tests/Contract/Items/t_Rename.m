/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Rename.m - starting a rename with a click on a name (S-CORE-063,
 * S-CORE-064, S-CORE-075) and the questions a new name raises (S-CORE-081):
 * a name that starts with a dot, a changed extension and a plain folder
 * given an extension. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"

static NSString *RCenter(WTPClient *c, NSNumber *w, NSString *name, NSString *key)
{
  NSRect r = NSRectFromString([ItemsItem(c, name, w) objectForKey: key]);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

static void RClick(WTPClient *c, NSNumber *w, NSString *name, int clicks)
{
  [c.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                                @"click", WTPMouseKind,
                              RCenter(c, w, name, WTPItemLabelFrame), WTPMousePoint,
                              [NSNumber numberWithInt: clicks], WTPMouseClicks, nil]
      inWindow: w];
}

static BOOL REditing(WTPClient *c, NSNumber *w, NSString *name)
{
  return [[ItemsItem(c, name, w) objectForKey: WTPItemEditing] boolValue];
}

/* Keys that may raise a modal question: an application that runs the
 * question inside the request answers late, which the timeout absorbs. */
static void RType(WTPClient *c, NSString *keys, NSNumber *w)
{
  [[(NSDistantObject *)c.app connectionForProxy] setReplyTimeout: 4.0];
  NS_DURING
    [c.app typeKeys: keys inWindow: w];
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)c.app connectionForProxy] setReplyTimeout: 60.0];
}

static NSNumber *RModal(WTPClient *c, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = [NSArray arrayWithArray: [c.app windows]];
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [all objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [d objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* What the application had when a question did not come: whether the
 * name is still being edited (the keys never reached the editor), the
 * name on disk and which window held the keyboard.  A rename that fails
 * once in a long parallel run is then explained by its own report. */
static const char *RWhy(WTPClient *c, NSNumber *w, NSString *name, NSString *root)
{
  NSDictionary *item = ItemsItem(c, name, w);
  NSArray *all = [NSArray arrayWithArray: [c.app windows]];
  NSMutableArray *windows = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary: [all objectAtIndex: i]];

      [windows addObject: [NSString stringWithFormat: @"%@ %@%@%@",
        [d objectForKey: WTPWindowTitle], [d objectForKey: WTPWindowKind],
        [[d objectForKey: WTPWindowKey] boolValue] ? @" key" : @"",
        [[d objectForKey: WTPWindowModal] boolValue] ? @" modal" : @""]];
    }
  return [[NSString stringWithFormat: @"%@ editing %d selected %d, on disk %@, windows %@",
    name, [[item objectForKey: WTPItemEditing] boolValue],
    [[item objectForKey: WTPItemSelected] boolValue],
    [[NSFileManager defaultManager] contentsOfDirectoryAtPath: root error: NULL],
    windows] UTF8String];
}

/* Starts the name editor of the only selected item and types a new name. */
static void RRename(WTPClient *c, NSNumber *w, NSString *name, NSString *newName)
{
  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app typeKeys: @"{return}" inWindow: w];
  /* Right after an alert the key may still go to the closing panel. */
  if (!ITEMS_WAIT(REditing(c, w, name), 3.0))
    {
      [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
      [c waitUntilIdle: 20.0];
      [c.app typeKeys: @"{return}" inWindow: w];
      ITEMS_WAIT(REditing(c, w, name), 3.0);
    }
  RType(c, [NSString stringWithFormat: @"{cmd+a}%@{return}", newName], w);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Items: a click on a name starts renaming")
    NSString *root;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"clickname");
    ItemsWrite([root stringByAppendingPathComponent: @"a.txt"], @"a");
    ItemsWrite([root stringByAppendingPathComponent: @"b.txt"], @"b");
    [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"sub"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    w = ItemsOpen(client, root);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];

    RClick(client, w, @"a.txt", 1);
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.5];
    PASS([[ItemsItem(client, @"a.txt", w) objectForKey: WTPItemSelected] boolValue]
           && !REditing(client, w, @"a.txt"),
         "S-CORE-075 a click on the name of an unselected item selects it and starts no rename")

    RClick(client, w, @"a.txt", 1);
    PASS(!REditing(client, w, @"a.txt"),
         "S-CORE-063 the rename waits for the double-click interval")
    WTP_PASS_FIXED(ITEMS_WAIT(REditing(client, w, @"a.txt"), 3.0), "S-CORE-075",
                   "a click on the name of the only selected item starts renaming it");
    [client.app typeKeys: @"{escape}" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(!REditing(client, w, @"a.txt") && [fm fileExistsAtPath: [root stringByAppendingPathComponent: @"a.txt"]],
         "Escape ends the rename and keeps the name")

    [client.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: w];
    [client waitUntilIdle: 20.0];
    RClick(client, w, @"sub", 2);
    [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED(ITEMS_WAIT([[[client windowNumbered: w] objectForKey: WTPWindowPath] hasSuffix: @"/sub"]
                                || [client windowForPath: [root stringByAppendingPathComponent: @"sub"]] != nil,
                              5.0),
                   "S-CORE-063", "a double click on the name opens the folder");
    PASS([client itemNamed: @"sub" inWindow: w] == nil || !REditing(client, w, @"sub"),
         "S-CORE-075 and starts no rename")
    ItemsCleanUp(client);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: a click on a name starts renaming")

  START_SET("Items: questions of a new name")
    NSString *root;
    NSNumber *w, *modal;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"renameask");
    ItemsWrite([root stringByAppendingPathComponent: @"b.txt"], @"b");
    ItemsWrite([root stringByAppendingPathComponent: @"e.txt"], @"e");
    [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"plain"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    w = ItemsOpen(client, root);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];

    /* A name with a dot in front hides the item: asked, Cancel keeps it. */
    RRename(client, w, @"b.txt", @".b.txt");
    modal = RModal(client, 5.0);
    WTP_PASS_FIXED(modal != nil, "S-CORE-081", "a name that starts with a dot asks first (%s)",
                   modal != nil ? "" : RWhy(client, w, @"b.txt", root));
    if (modal != nil)
      {
        [client.app pressButton: @"Cancel" inWindow: modal];
      }
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"b.txt"]], 3.0)
           && ![fm fileExistsAtPath: [root stringByAppendingPathComponent: @".b.txt"]],
         "S-CORE-081 Cancel keeps the old name")

    /* A changed extension: keeping the old one is the default button. */
    RRename(client, w, @"e.txt", @"f.md");
    modal = RModal(client, 5.0);
    PASS(modal != nil, "S-CORE-081 a changed extension asks which to keep (%s)",
         modal != nil ? "" : RWhy(client, w, @"e.txt", root))
    if (modal != nil)
      {
        [client.app pressButton: @"Keep .txt" inWindow: modal];
      }
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"f.txt"]], 5.0)
           && ![fm fileExistsAtPath: [root stringByAppendingPathComponent: @"f.md"]],
         "S-CORE-081 Keep re-applies the old extension (%s)",
         WTPStr([fm contentsOfDirectoryAtPath: root error: NULL]))

    /* A plain folder given an extension may turn into one file. */
    RRename(client, w, @"plain", @"plain.bundle");
    modal = RModal(client, 5.0);
    WTP_PASS_FIXED(modal != nil, "S-CORE-081", "a plain folder given an extension asks first (%s)",
                   modal != nil ? "" : RWhy(client, w, @"plain", root));
    if (modal != nil)
      {
        [client.app pressButton: @"Cancel" inWindow: modal];
      }
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"plain"]], 3.0),
         "S-CORE-081 Cancel keeps the folder's name")
    ItemsCleanUp(client);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: questions of a new name")

  [pool release];
  return 0;
}
