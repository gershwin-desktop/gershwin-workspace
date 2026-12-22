/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderModel.m - how a folder window orders and follows its folder:
 * Sort By and Clean Up By orders (Q-A-0139), a vanished folder closes its
 * window (Q-A-0316) and a change inside an entry that adds or removes no
 * name still reaches the display (Q-A-0317). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#if defined(__linux__)
#import <sys/xattr.h>
#endif

static NSFileManager *fm;

/* Item names in the order a reader sees them: top row first (screen y
 * grows upwards), left to right within a row. */
static NSInteger byPlace(id a, id b, void *ctx)
{
  NSRect ra = NSRectFromString([a objectForKey: WTPItemFrame]);
  NSRect rb = NSRectFromString([b objectForKey: WTPItemFrame]);
  CGFloat rowA = floor(NSMidY(ra) / 10.0), rowB = floor(NSMidY(rb) / 10.0);

  if (rowA != rowB)
    {
      return (rowA > rowB) ? NSOrderedAscending : NSOrderedDescending;
    }
  if (NSMinX(ra) == NSMinX(rb))
    {
      return NSOrderedSame;
    }
  return (NSMinX(ra) < NSMinX(rb)) ? NSOrderedAscending : NSOrderedDescending;
}

static NSArray *namesInPlaceOrder(WTPClient *client, NSNumber *win)
{
  NSMutableArray *items = [NSMutableArray array];
  NSEnumerator *e = [ItemsNames(client, win) objectEnumerator];
  NSString *name;

  /* Local copies: the answer's dictionaries are proxies. */
  while ((name = [e nextObject]) != nil)
    {
      NSDictionary *item = ItemsItem(client, name, win);

      if (item != nil)
        {
          [items addObject: item];
        }
    }
  [items sortUsingFunction: byPlace context: NULL];
  return [items valueForKey: WTPItemName];
}

static void arrange(WTPClient *client, NSNumber *win, NSString *menu)
{
  [client.app performMenuItem: menu];
  [client waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  fm = [NSFileManager defaultManager];
  START_SET("Items: folder model")
    NSString *root;
    NSNumber *win;
    NSArray *got, *want;
    NSUInteger i;
    /* name, size, day of January 2020 */
    const char *spec[5][3] = {{"b.txt", "1", "1"}, {"a.png", "2920", "2"}, {"c.zip", "839", "3"},
                              {"d.txt", "3758", "4"}, {"e.dat", "1677", "5"}};

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"order");
    for (i = 0; i < 5; i++)
      {
        NSString *p = [root stringByAppendingPathComponent: [NSString stringWithUTF8String: spec[i][0]]];
        NSDateComponents *dc = [[[NSDateComponents alloc] init] autorelease];
        NSCalendar *cal = [[[NSCalendar alloc] initWithCalendarIdentifier: NSGregorianCalendar] autorelease];

        [[NSMutableData dataWithLength: (NSUInteger)atoi(spec[i][1])] writeToFile: p atomically: NO];
        [dc setYear: 2020];
        [dc setMonth: 1];
        [dc setDay: atoi(spec[i][2])];
        [dc setHour: 12];
        [fm setAttributes: [NSDictionary dictionaryWithObject: [cal dateFromComponents: dc] forKey: NSFileModificationDate]
             ofItemAtPath: p error: NULL];
      }
    [fm createDirectoryAtPath: [root stringByAppendingPathComponent: @"dir"] withIntermediateDirectories: NO attributes: nil error: NULL];
    win = ItemsOpen(client, root);
    PASS(win != nil, "the fixture folder opens")

    arrange(client, win, @"View > Sort By > Name");
    got = ItemsNames(client, win);
    want = [NSArray arrayWithObjects: @"a.png", @"b.txt", @"c.zip", @"d.txt", @"dir", @"e.dat", nil];
    PASS([got isEqual: want], "Q-A-0139 Sort By Name is alphabetical with folders taking no precedence (%s)", WTPStr(got))

    arrange(client, win, @"View > Sort By > Kind");
    got = ItemsNames(client, win);
    PASS([got indexOfObject: @"d.txt"] == [got indexOfObject: @"b.txt"] + 1,
         "Q-A-0139 Sort By Kind keeps items of one kind together, by name within it (%s)", WTPStr(got))

    arrange(client, win, @"View > Sort By > Date Modified");
    got = ItemsNames(client, win);
    want = [NSArray arrayWithObjects: @"dir", @"e.dat", @"d.txt", @"c.zip", @"a.png", @"b.txt", nil];
    PASS([got isEqual: want], "Q-A-0139 Sort By Date Modified is newest first (%s)", WTPStr(got))

    arrange(client, win, @"View > Sort By > Size");
    got = ItemsNames(client, win);
    want = [NSArray arrayWithObjects: @"dir", @"d.txt", @"a.png", @"e.dat", @"c.zip", @"b.txt", nil];
    PASS([got isEqual: want], "Q-A-0139 Sort By Size puts folders first, then the largest file (%s)",
         WTPStr(got))
    got = namesInPlaceOrder(client, win);
    PASS([got isEqual: want], "Q-A-0139 in an icon view the icons are laid out in that order (%s)",
         WTPStr(got))

    /* Labels: unlabelled items first, then by the label's name, not its number. */
    [client.app selectItems: [NSArray arrayWithObject: @"a.png"] inWindow: win];
    [client waitUntilIdle: 20.0];
    [client.app performMenuItem: @"File > Label > Red"];
    [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    [client.app performMenuItem: @"File > Label > Green"];
    [client.app selectItems: [NSArray arrayWithObject: @"c.zip"] inWindow: win];
    [client waitUntilIdle: 20.0];
    [client.app performMenuItem: @"File > Label > Blue"];
    [client waitUntilIdle: 20.0];
    arrange(client, win, @"View > Clean Up By > Label");
    got = ItemsNames(client, win);
    want = [NSArray arrayWithObjects: @"d.txt", @"dir", @"e.dat", @"c.zip", @"b.txt", @"a.png", nil];
    PASS([got isEqual: want], "Q-A-0139 Clean Up By Label puts unlabelled first, then Blue, Green, Red (%s)", WTPStr(got))
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];

    /* Q-A-0316: the watched folder vanishes. */
    root = ItemsTempRoot(@"vanish");
    ItemsMakeFiles(root, 2);
    win = ItemsOpen(client, root);
    PASS(win != nil, "a folder window is open on the folder about to vanish")
    [fm removeItemAtPath: root error: NULL];
    PASS(ITEMS_WAIT([client windowForPath: root] == nil, 10.0),
         "Q-A-0316 the window of a folder that no longer exists closes")
    [client waitUntilIdle: 20.0];

#if defined(__linux__)
    /* Q-A-0317: nothing appears or vanishes, something inside an entry changes. */
    root = ItemsTempRoot(@"inside");
    ItemsMakeFiles(root, 3);
    win = ItemsOpen(client, root);
    {
      unsigned char info[32];
      NSString *p = [root stringByAppendingPathComponent: @"f001.txt"];

      memset(info, 0, sizeof info);
      info[9] = 0x0c; /* the Red label */
      PASS([[[ItemsItem(client, @"f001.txt", win) objectForKey: WTPItemLabel] description] isEqual: @"0"],
           "f001.txt starts without a label")
      PASS(setxattr([p fileSystemRepresentation], "user.com.apple.FinderInfo", info, sizeof info, 0) == 0,
           "the label is set from outside the application")
      WTP_PASS_FIXED(ITEMS_WAIT([[ItemsItem(client, @"f001.txt", win) objectForKey: WTPItemLabel] intValue] != 0, 8.0),
                     "Q-A-0317", "a change inside an entry (no name added or removed) reaches the display");
    }
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];

    /* S-CORE-026: File > Label > Red stores 6 in the label field of the
     * file info record, and the protocol names that same label number. */
    root = ItemsTempRoot(@"labelred");
    ItemsMakeFiles(root, 2);
    win = ItemsOpen(client, root);
    {
      unsigned char info[32];
      NSString *p = [root stringByAppendingPathComponent: @"f001.txt"];
      ssize_t got;

      [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: win];
      [client.app performMenuItem: @"File > Label > Red"];
      [client waitUntilIdle: 20.0];
      memset(info, 0, sizeof info);
      got = getxattr([p fileSystemRepresentation], "user.com.apple.FinderInfo", info, sizeof info);
      WTP_PASS_FIXED(got == 32 && ((info[9] >> 1) & 7) == 6, "S-CORE-026",
                     "Red is stored as 6 in the label field of the file info record (%d)", got == 32 ? (info[9] >> 1) & 7 : -1);
      WTP_PASS_FIXED(ITEMS_WAIT([[ItemsItem(client, @"f001.txt", win) objectForKey: WTPItemLabel] intValue] == 6, 8.0),
                     "S-CORE-026", "the protocol reports Red as label 6, the number the file info record stores (%s)",
                     WTPStr([ItemsItem(client, @"f001.txt", win) objectForKey: WTPItemLabel]));
    }
    ItemsClose(client, win);
    [fm removeItemAtPath: root error: NULL];
#endif
  END_SET("Items: folder model")

  [pool release];
  return 0;
}
