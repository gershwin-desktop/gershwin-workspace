/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Gestures.m - mouse gestures, drops and the folder-merge question in a
 * folder window.  Cards: Q-A-0194, Q-A-0195, Q-A-0197, Q-A-0183, Q-A-0178,
 * Q-A-0213, Q-A-0108. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#import "WTPRestart.h"

static NSRect GFrame(NSDictionary *d, NSString *key)
{
  return NSRectFromString([d objectForKey: key]);
}

static NSString *GCenter(WTPClient *c, NSNumber *w, NSString *name)
{
  NSRect r = GFrame(ItemsItem(c, name, w), WTPItemFrame);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

/* Empty space below and right of the items of an icon view. */
static NSPoint GEmptyCorner(WTPClient *c, NSNumber *w)
{
  NSRect f = GFrame([c windowNumbered: w], WTPWindowFrame);

  return NSMakePoint(NSMaxX(f) - 30, NSMinY(f) + 50);
}

static NSArray *GSelected(WTPClient *c, NSNumber *w)
{
  NSArray *items = [NSArray arrayWithArray: [c.app itemsInWindow: w]];
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary: [items objectAtIndex: i]];

      if ([[d objectForKey: WTPItemSelected] boolValue])
        {
          [names addObject: [NSString stringWithString: [d objectForKey: WTPItemName]]];
        }
    }
  return [names sortedArrayUsingSelector: @selector(compare:)];
}

static NSDictionary *GMouse(NSString *kind, NSPoint from, NSPoint to, NSString *mods, int clicks)
{
  NSMutableDictionary *a = [NSMutableDictionary dictionary];

  [a setObject: kind forKey: WTPMouseKind];
  [a setObject: NSStringFromPoint(from) forKey: WTPMousePoint];
  [a setObject: NSStringFromPoint(to) forKey: WTPMouseToPoint];
  [a setObject: mods forKey: WTPMouseModifiers];
  [a setObject: [NSNumber numberWithInt: clicks] forKey: WTPMouseClicks];
  return a;
}

static NSArray *GTitles(NSArray *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  menu = [NSArray arrayWithArray: menu];
  for (i = 0; i < [menu count]; i++)
    {
      [titles addObject: [NSString stringWithString:
                                     [[menu objectAtIndex: i] objectForKey: WTPMenuTitle]]];
    }
  return titles;
}

/* The window number of the modal panel, once there is one. */
static NSNumber *GModalPanel(WTPClient *c, NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: secs];

  while ([until timeIntervalSinceNow] > 0)
    {
      NSArray *ws = [NSArray arrayWithArray: [c.app windows]];
      NSUInteger i;

      for (i = 0; i < [ws count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [NSNumber numberWithInteger: [[d objectForKey: WTPWindowNumber] integerValue]];
            }
        }
      usleep(100000);
    }
  return nil;
}

static NSString *GRead(NSString *path)
{
  return [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: pointer gestures in an icon view")
    NSString *root;
    NSNumber *w;
    NSDictionary *f4;
    NSArray *menu;
    NSString *sel;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"gest");
    ItemsMakeFiles(root, 6);
    [[NSFileManager defaultManager] createDirectoryAtPath: [root stringByAppendingPathComponent: @"sub"]
                              withIntermediateDirectories: NO
                                               attributes: nil
                                                    error: NULL];
    w = ItemsOpen(client, root);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];

    /* Q-A-0194: a band started on empty space selects what it touches. */
    f4 = ItemsItem(client, @"f004.txt", w);
    PASS([WTPClient succeeded:
                      [client.app mouse: GMouse(@"drag", GEmptyCorner(client, w),
                                                NSMakePoint(NSMinX(GFrame(f4, WTPItemFrame)) + 20,
                                                            NSMidY(GFrame(f4, WTPItemFrame))),
                                                @"", 1)
                               inWindow: w]],
         "a drag over empty space is performed")
    [client waitUntilIdle: 20.0];
    sel = [GSelected(client, w) description];
    PASS([GSelected(client, w) containsObject: @"f004.txt"]
           && [GSelected(client, w) containsObject: @"f005.txt"]
           && ![GSelected(client, w) containsObject: @"f000.txt"],
         "Q-A-0194 the band selects the icons it touches and no others (%s)", [sel UTF8String])

    /* A Shift click on empty space starts a band and so keeps the selection. */
    [client.app mouse: GMouse(@"click", GEmptyCorner(client, w), GEmptyCorner(client, w), @"shift", 1)
             inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS([GSelected(client, w) count] > 0,
         "Q-A-0194 Shift on empty space does not drop the selection (%s)", WTPStr(GSelected(client, w)))
    /* A plain click on empty space drops it. */
    [client.app mouse: GMouse(@"click", GEmptyCorner(client, w), GEmptyCorner(client, w), @"", 1)
             inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS([GSelected(client, w) count] == 0,
         "Q-A-0194 a click on empty space drops the selection (%s)", WTPStr(GSelected(client, w)))

    /* Q-A-0195: the menu of an unselected icon is about that icon, which
     * becomes the selection; a selected icon's menu covers the selection. */
    [client.app selectItems: [NSArray arrayWithObject: @"f000.txt"] inWindow: w];
    menu = [client.app contextMenuItemsAtPoint: GCenter(client, w, @"f003.txt") inWindow: w];
    PASS([GSelected(client, w) isEqual: [NSArray arrayWithObject: @"f003.txt"]],
         "Q-A-0195 a right click on an unselected icon selects it (%s)", WTPStr(GSelected(client, w)))
    PASS([GTitles(menu) containsObject: @"Compress “f003.txt”"],
         "Q-A-0195 and its menu is about that icon (%s)", WTPStr(GTitles(menu)))
    [client.app selectItems: [NSArray arrayWithObjects: @"f001.txt", @"f002.txt", nil] inWindow: w];
    menu = [client.app contextMenuItemsAtPoint: GCenter(client, w, @"f001.txt") inWindow: w];
    PASS([GSelected(client, w) count] == 2, "Q-A-0195 a right click on a selected icon leaves the selection")
    PASS([GTitles(menu) containsObject: @"Compress 2 Items"],
         "Q-A-0195 and its menu covers the whole selection (%s)", WTPStr(GTitles(menu)))
    [client.app mouse: GMouse(@"click", GEmptyCorner(client, w), GEmptyCorner(client, w), @"", 1)
             inWindow: w];

    /* Q-A-0197: one click selects, the second click of a double click opens. */
    {
      NSDictionary *answer = [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                                                                @"click", WTPMouseKind,
                                                              GCenter(client, w, @"sub"),
                                                              WTPMousePoint, nil]
                                      inWindow: w];

      PASS([WTPClient succeeded: answer], "a single click is performed")
    }
    [client waitUntilIdle: 20.0];
    PASS([GSelected(client, w) isEqual: [NSArray arrayWithObject: @"sub"]]
           && [[[client windowNumbered: w] objectForKey: WTPWindowPath] hasSuffix: @"gest"],
         "Q-A-0197 a single click selects the folder and does not open it")
    [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                                       @"click", WTPMouseKind, GCenter(client, w, @"sub"),
                                       WTPMousePoint, [NSNumber numberWithInt: 2], WTPMouseClicks,
                                       nil]
             inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(ITEMS_WAIT([[[client windowNumbered: w] objectForKey: WTPWindowPath] hasSuffix: @"/sub"], 5.0),
         "Q-A-0197 a double click opens the folder (%s)",
         WTPStr([[client windowNumbered: w] objectForKey: WTPWindowPath]))
    ItemsClose(client, w);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Items: pointer gestures in an icon view")

  START_SET("Items: scroll position and drops")
    NSString *root, *dst, *src;
    NSNumber *w;
    NSPoint where;
    NSDictionary *landed;
    NSRect fr;
    NSPoint before;
    NSDictionary *payload, *answer;
    NSFileManager *fm = [NSFileManager defaultManager];

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* Q-A-0183: a selection the user has scrolled away from is not pulled
     * back when the folder changes. */
    root = ItemsTempRoot(@"scrollsel");
    ItemsMakeFiles(root, 150);
    w = ItemsOpen(client, root);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];
    [client.app selectItems: [NSArray arrayWithObject: @"f000.txt"] inWindow: w];
    [client.app scrollWindow: w toOffset: @"{0, 1200}"];
    [client waitUntilIdle: 20.0];
    before = NSPointFromString([[client windowNumbered: w] objectForKey: WTPWindowScrollOffset]);
    PASS(before.y > 1000, "the icon view is scrolled away from the selection (%s)", WTPStr(NSStringFromPoint(before)))
    PASS(![[ItemsItem(client, @"f000.txt", w) objectForKey: WTPItemVisible] boolValue],
         "the selected icon is out of view")
    ItemsWrite([root stringByAppendingPathComponent: @"zzz-new.txt"], @"x");
    PASS(ITEMS_WAIT([client itemNamed: @"zzz-new.txt" inWindow: w] != nil, 10.0),
         "the new file appears in the window")
    [client waitUntilIdle: 20.0];
    PASS(fabs(NSPointFromString([[client windowNumbered: w] objectForKey: WTPWindowScrollOffset]).y
              - before.y) < 2.0,
         "Q-A-0183 the folder change leaves the scroll position alone (%s)",
         WTPStr([[client windowNumbered: w] objectForKey: WTPWindowScrollOffset]))
    ItemsClose(client, w);
    [fm removeItemAtPath: root error: NULL];

    /* Q-A-0178: files dropped at a point land at that point. */
    root = ItemsTempRoot(@"droppoint");
    src = [root stringByAppendingPathComponent: @"src"];
    dst = [root stringByAppendingPathComponent: @"dst"];
    [fm createDirectoryAtPath: src withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: dst withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite([src stringByAppendingPathComponent: @"dropped.txt"], @"x");
    ItemsWrite([dst stringByAppendingPathComponent: @"old.txt"], @"x");
    w = ItemsOpen(client, dst);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];
    fr = GFrame([client windowNumbered: w], WTPWindowFrame);
    where = NSMakePoint(NSMinX(fr) + 500, NSMinY(fr) + 150);
    payload = [NSDictionary dictionaryWithObjectsAndKeys:
                              [NSArray arrayWithObject: [src stringByAppendingPathComponent: @"dropped.txt"]],
                            WTPDropPaths, @"copy", WTPDropOperation, nil];
    answer = [client.app dropPayload: payload inWindow: w atPoint: NSStringFromPoint(where)];
    PASS([WTPClient succeeded: answer], "a file is dropped at a point of the window (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    PASS(ITEMS_WAIT([client itemNamed: @"dropped.txt" inWindow: w] != nil, 10.0),
         "the copy appears in the window")
    [client waitUntilIdle: 20.0];
    landed = ItemsItem(client, @"dropped.txt", w);
    fr = GFrame(landed, WTPItemFrame);
    PASS(fabs(NSMidX(fr) - where.x) < 40.0 && fabs(NSMidY(fr) - where.y) < 60.0,
         "Q-A-0178 the new icon is where the file was dropped (%s, dropped at %s)",
         WTPStr(NSStringFromRect(fr)), WTPStr(NSStringFromPoint(where)))
    ItemsClose(client, w);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: scroll position and drops")

  START_SET("Items: column view")
    NSString *root;
    NSNumber *w;
    NSArray *columns;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ItemsTempRoot(@"columns");
    ItemsMakeFiles(root, 3);
    [[NSFileManager defaultManager] createDirectoryAtPath: [root stringByAppendingPathComponent: @"sub"]
                              withIntermediateDirectories: NO
                                               attributes: nil
                                                    error: NULL];
    ItemsWrite([root stringByAppendingPathComponent: @"sub/inner.txt"], @"x");
    w = ItemsOpen(client, root);
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];

    /* Q-A-0213: a file selected gets a preview column, a folder its own. */
    [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    columns = [NSArray arrayWithArray: WTPPlain([client.app columnsInWindow: w])];
    PASS([columns count] >= 2
           && [[[columns lastObject] objectForKey: WTPColumnPreview] boolValue]
           && [[[columns lastObject] objectForKey: WTPColumnPath] hasSuffix: @"/f001.txt"],
         "Q-A-0213 a selected file gets a preview column (%s)", WTPStr(columns))
    PASS(!NSIsEmptyRect(GFrame([columns lastObject], WTPColumnFrame)),
         "the preview column has a frame on screen")
    [client.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: w];
    [client waitUntilIdle: 20.0];
    columns = [NSArray arrayWithArray: WTPPlain([client.app columnsInWindow: w])];
    PASS([columns count] >= 2
           && ![[[columns lastObject] objectForKey: WTPColumnPreview] boolValue]
           && [[[columns lastObject] objectForKey: WTPColumnPath] hasSuffix: @"/sub"],
         "Q-A-0213 a selected folder gets a column of its own (%s)", WTPStr(columns))
    PASS(ITEMS_WAIT([client itemNamed: @"inner.txt" inWindow: w] != nil, 5.0),
         "the items of a column view are those of the last column, with frames")
    PASS(!NSIsEmptyRect(GFrame(ItemsItem(client, @"inner.txt", w), WTPItemFrame)),
         "and each item has a frame on screen")
    ItemsClose(client, w);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Items: column view")

  START_SET("Items: folder merge question")
    NSString *root, *s, *t;
    NSNumber *w, *panel;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDictionary *answer;
    BOOL idle;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* Q-A-0108: a folder dropped on one of the same name asks once whether
     * to merge; folders present in both then merge without asking, and only
     * a clash of files is asked about. */
    root = ItemsTempRoot(@"merge");
    s = [root stringByAppendingPathComponent: @"from"];
    t = [root stringByAppendingPathComponent: @"to"];
    [fm createDirectoryAtPath: [s stringByAppendingPathComponent: @"A/sub"]
        withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: [t stringByAppendingPathComponent: @"A/sub"]
        withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite([s stringByAppendingPathComponent: @"A/new.txt"], @"new");
    ItemsWrite([s stringByAppendingPathComponent: @"A/sub/clash.txt"], @"from");
    ItemsWrite([t stringByAppendingPathComponent: @"A/extra.txt"], @"extra");
    ItemsWrite([t stringByAppendingPathComponent: @"A/sub/clash.txt"], @"to");
    w = ItemsOpen(client, s);
    answer = [client.app dragItems: [NSArray arrayWithObject: @"A"]
                          inWindow: w
                            toPath: t
                         modifiers: @"alt"];
    PASS([WTPClient succeeded: answer], "the folder is dragged onto the folder of the same name (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    panel = GModalPanel(client, 10.0);
    PASS(panel != nil, "Q-A-0108 a modal question is shown")
    if (panel != nil)
      {
        PASS([WTPClient succeeded: [client.app pressButton: @"Merge" inWindow: panel]],
             "the question offers Merge, and it is answered")
        panel = nil;
        usleep(500000);
        panel = GModalPanel(client, 10.0);
        /* The next question must be about the clashing file (Skip, no Merge).
         * The old application asks again about the subfolder, which both
         * sides have; that is answered with Merge so the clash question
         * can still be reached. */
        BOOL askedAboutSub = NO;

        PASS(panel != nil, "a second question is shown")
        if (panel != nil && [WTPClient succeeded: [client.app pressButton: @"Merge" inWindow: panel]])
          {
            askedAboutSub = YES;
            usleep(500000);
            panel = GModalPanel(client, 10.0);
          }
        WTP_PASS_FIXED(!askedAboutSub, "Q-A-0108",
                       "folders present in both merge without a second question");
        PASS(panel != nil, "Q-A-0108 the two files of the same name are asked about")
        if (panel != nil)
          {
            PASS([WTPClient succeeded: [client.app pressButton: @"Skip" inWindow: panel]],
                 "the clash is answered with Skip")
          }
      }
    /* The progress bar of the old application can raise while it is drawn
     * as the merge ends; raised inside the pass that draws the windows, it
     * stops that pass for good: no window is drawn again and the
     * application never becomes idle. */
    idle = [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED(idle, "Q-A-0108", "the application settles once the merge has ended");
    PASS(ITEMS_WAIT([fm fileExistsAtPath: [t stringByAppendingPathComponent: @"A/new.txt"]], 10.0),
         "Q-A-0108 the new item arrived in the existing folder")
    PASS([fm fileExistsAtPath: [t stringByAppendingPathComponent: @"A/extra.txt"]],
         "Q-A-0108 the existing folder keeps its extra item")
    PASS([GRead([t stringByAppendingPathComponent: @"A/sub/clash.txt"]) isEqual: @"to"],
         "the skipped file is as it was")
    PASS([fm fileExistsAtPath: [s stringByAppendingPathComponent: @"A/new.txt"]],
         "the copy left the source alone")
    if (!idle && WTPTargetIsOldApp())
      {
        /* Every file after this one would wait for it in vain: they get an
         * application started afresh. */
        PASS(WTPRestartApp() != nil, "the application starts again after the merge")
      }
    else
      {
        ItemsClose(client, w);
      }
    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: folder merge question")

  [pool release];
  return 0;
}
