/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ListHeaderSort.m - a click on a column title of the list, with the real
 * pointer, sorts by that column in its natural direction (newest or
 * largest first, names from A), a second click turns it round, and the
 * list shows its top again while the selection stays (S-VIEW-109). */

#import "../Shell/ShellHelpers.h"
#import "ViewersCommon.h"
#include <sys/time.h>

static int Height;
static CGFloat HeaderY; /* the middle of the column titles, X coordinates */
static CGFloat RowLeft; /* the left edge of the rows, X coordinates */

static void Pause(WTPClient *c)
{
  /* Longer than the double click interval, so no two clicks join. */
  [NSThread sleepForTimeInterval: 0.8];
  [c waitUntilIdle: 10.0];
}

/* A click on the title of the column that holds x points from the rows'
 * left edge. */
static void ClickTitle(WTPClient *c, CGFloat x)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)(RowLeft + x), (int)HeaderY]);
  Pause(c);
}

/* The names in the order the rows show them. */
static NSArray *Order(WTPClient *c, NSNumber *w)
{
  NSArray *items = ShItems(c, w);
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      [names addObject: [[items objectAtIndex: i] objectForKey: WTPItemName]];
    }
  return names;
}

static CGFloat ScrollY(WTPClient *c, NSNumber *w)
{
  return NSPointFromString([[c windowNumbered: w] objectForKey: WTPWindowScrollOffset]).y;
}

/* Scrolls the list down, so a sort has to bring the top back. */
static BOOL ScrollDown(WTPClient *c, NSNumber *w)
{
  [c.app scrollWindow: w toOffset: NSStringFromPoint(NSMakePoint(0, 300))];
  Pause(c);
  return ScrollY(c, w) > 100;
}

/* File i of the folder: its name, size and age are in different orders. */
static NSString *Name(int i)
{
  return [NSString stringWithFormat: @"n%02d.txt", i];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: list header sort")
    NSString *geometry, *root, *dir, *selected;
    NSNumber *w;
    NSDictionary *panel;
    NSEnumerator *e;
    NSRect first;
    NSArray *order;
    int i;
    CGFloat dateX, sizeX;
    const int count = 60;
    const int newest = 7, largest = 11;
    struct timeval times[2];

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([geometry length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    Height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    [client waitUntilIdle: 20.0];
    ShCloseViewersUnder(client, @"/");
    e = [ShWindowsOfKind(client, WTPKindPanel) objectEnumerator];
    while ((panel = [e nextObject]) != nil)
      {
        if (![[panel objectForKey: WTPWindowTitle] isEqual: @"Workspace"])
          {
            [client.app closeWindow: [panel objectForKey: WTPWindowNumber]];
          }
      }
    [client waitUntilIdle: 10.0];

    root = VTempRoot(@"hdrsort");
    dir = VMkdir(root, @"long");
    for (i = 0; i < count; i++)
      {
        /* Ages and sizes are permutations of the names (7 and 11 are prime
         * to 60): file 7 is the newest, file 11 the largest. */
        int age = (count + newest - i) * 7 % count;
        int rank = (count + largest - i) * 11 % count;
        NSString *path = [dir stringByAppendingPathComponent: Name(i)];

        [[NSMutableData dataWithLength: 10000 * (count - rank)] writeToFile: path atomically: NO];
        times[0].tv_sec = times[1].tv_sec = 1700000000 - age * 3600;
        times[0].tv_usec = times[1].tv_usec = 0;
        utimes([path fileSystemRepresentation], times);
      }

    w = [ShPlain([client.app openFolder: dir newBrowser: NO]) objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 20.0];
    [client.app setFrame: NSStringFromRect(NSMakeRect(5, 40, 700, 420)) ofWindow: w];
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    Pause(client);
    order = Order(client, w);
    PASS([order count] == (NSUInteger)count && [[order objectAtIndex: 0] isEqual: Name(0)],
         "the list starts sorted by name");
    first = NSRectFromString([ShItemNamed(client, w, Name(0)) objectForKey: WTPItemFrame]);
    /* The titles stand right above the first row. */
    HeaderY = Height - NSMaxY(first) - 8;
    RowLeft = NSMinX(first);
    /* The old application's Name column is narrower (126 points against
     * 201), so its Date Modified and Size titles start further left. */
    dateX = WTPTargetIsOldApp() ? 180 : 260;
    sizeX = WTPTargetIsOldApp() ? 290 : 370;

    [client.app selectItems: [NSArray arrayWithObject: Name(30)] inWindow: w];
    Pause(client);
    selected = Name(30);

    PASS(ScrollDown(client, w), "the list is scrolled down");
    ClickTitle(client, dateX);
    order = Order(client, w);
    PASS_EQUAL([order objectAtIndex: 0], Name(newest),
               "S-VIEW-109 one click on Date Modified puts the newest first");
    PASS(ScrollY(client, w) < 1, "S-VIEW-109 a click on a title shows the top of the list (%g)",
         ScrollY(client, w));
    PASS(VSelected(client, w, selected), "S-VIEW-112 the selection stays");

    PASS(ScrollDown(client, w), "the list is scrolled down");
    ClickTitle(client, dateX);
    order = Order(client, w);
    PASS_EQUAL([order lastObject], Name(newest),
               "S-VIEW-109 a second click on Date Modified puts the oldest first");
    PASS(ScrollY(client, w) < 1, "S-VIEW-109 the second click shows the top too (%g)",
         ScrollY(client, w));

    ClickTitle(client, sizeX);
    order = Order(client, w);
    PASS_EQUAL([order objectAtIndex: 0], Name(largest),
               "S-VIEW-109 one click on Size puts the largest first");
    ClickTitle(client, sizeX);
    order = Order(client, w);
    PASS_EQUAL([order lastObject], Name(largest),
               "S-VIEW-109 a second click on Size puts the smallest first");

    ClickTitle(client, 60);
    order = Order(client, w);
    PASS_EQUAL([order objectAtIndex: 0], Name(0), "S-VIEW-109 one click on Name sorts from A");
    ClickTitle(client, 60);
    order = Order(client, w);
    PASS_EQUAL([order objectAtIndex: 0], Name(count - 1),
               "S-VIEW-109 a second click on Name sorts from Z");

    /* Coming back to a column in the same window takes the direction it
     * had. */
    ClickTitle(client, dateX);
    PASS_EQUAL([Order(client, w) lastObject], Name(newest),
               "S-VIEW-109 Date Modified clicked again in the window keeps the oldest first");
    ClickTitle(client, sizeX);
    PASS_EQUAL([Order(client, w) lastObject], Name(largest),
               "S-VIEW-109 Size clicked again in the window keeps the smallest first");
    PASS(VSelected(client, w, selected), "S-VIEW-112 the selection is still there");

    /* The folder shown anew keeps its sort, but the first click on another
     * column takes that column's natural direction, not the one stored. */
    ShCloseViewersUnder(client, root);
    Pause(client);
    w = [ShPlain([client.app openFolder: dir newBrowser: NO]) objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 20.0];
    [client.app setFrame: NSStringFromRect(NSMakeRect(5, 40, 700, 420)) ofWindow: w];
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    Pause(client);
    PASS_EQUAL([Order(client, w) lastObject], Name(largest),
               "the folder opens again sorted as it was left, smallest first");
    PASS(ScrollDown(client, w), "the list is scrolled down");
    ClickTitle(client, dateX);
    PASS_EQUAL([Order(client, w) objectAtIndex: 0], Name(newest),
               "S-VIEW-109 in a window opened anew one click on Date Modified puts the newest first");
    PASS(ScrollY(client, w) < 1, "S-VIEW-109 and shows the top of the list (%g)",
         ScrollY(client, w));
    ClickTitle(client, sizeX);
    PASS_EQUAL([Order(client, w) lastObject], Name(largest),
               "S-VIEW-109 the column the folder was sorted by keeps its direction, smallest first");

    ShCloseViewersUnder(client, root);
    VRemove(root);
  END_SET("Viewers: list header sort")

  [pool release];
  return 0;
}
