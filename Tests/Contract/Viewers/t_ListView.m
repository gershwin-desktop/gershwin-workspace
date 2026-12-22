/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ListView.m - the list view's disclosure triangles (S-VIEW-124,
 * S-CORE-049), Calculate All Sizes (S-VIEW-122, S-VIEW-123, S-CORE-024)
 * and the Date Last Opened column (S-VIEW-120).  Cards: Q-A-0253,
 * Q-A-0254, Q-A-0250, Q-A-0262, Q-A-0246. */

#import "ViewersCommon.h"

static void LWrite(NSString *dir, NSString *name, NSUInteger bytes)
{
  [[NSMutableData dataWithLength: bytes] writeToFile: [dir stringByAppendingPathComponent: name]
                                          atomically: NO];
}

/* The rows as path strings, in display order (one round trip). */
static NSArray *LPaths(WTPClient *c, NSNumber *w)
{
  return WTPPlain([[c.app itemsInWindow: w] valueForKey: WTPItemPath]);
}

static NSArray *LNames(WTPClient *c, NSNumber *w)
{
  return WTPPlain([[c.app itemsInWindow: w] valueForKey: WTPItemName]);
}

static NSUInteger LRowsUnder(WTPClient *c, NSNumber *w, NSString *folder)
{
  NSArray *paths = LPaths(c, w);
  NSString *prefix = [folder stringByAppendingString: @"/"];
  NSUInteger i, n = 0;

  for (i = 0; i < [paths count]; i++)
    {
      if ([[paths objectAtIndex: i] hasPrefix: prefix])
        {
          n++;
        }
    }
  return n;
}

static NSString *LCell(WTPClient *c, NSNumber *w, NSString *name, NSString *column)
{
  NSDictionary *item = [c itemNamed: name inWindow: w];

  return WTPPlain([[item objectForKey: WTPItemCells] objectForKey: column]);
}

/* A click on the disclosure triangle, just left of the row's icon. */
static void LDisclose(WTPClient *c, NSNumber *w, NSString *name, NSString *modifiers)
{
  NSRect icon = NSRectFromString([[c itemNamed: name inWindow: w] objectForKey: WTPItemIconFrame]);
  NSPoint p = NSMakePoint(NSMinX(icon) - 7, NSMidY(icon));
  NSDictionary *click = [NSDictionary dictionaryWithObjectsAndKeys:
                                        @"click", WTPMouseKind,
                                        NSStringFromPoint(p), WTPMousePoint,
                                        modifiers, WTPMouseModifiers, nil];

  [c.app mouse: click inWindow: w];
  [c waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: list view")
    NSString *root, *a, *huge, *cell;
    NSNumber *w;
    NSArray *got, *want;
    NSUInteger i, j, under;
    NSDictionary *aRow;
    NSString *bigSize;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"listview");
    a = VMkdir(root, @"A");
    LWrite(a, @"a1.txt", 1);
    LWrite(a, @"a2.txt", 1);
    LWrite(VMkdir(a, @"Asub"), @"deep.txt", 1);
    LWrite(VMkdir(root, @"Big"), @"big.bin", 200000);
    LWrite(VMkdir(root, @"Small"), @"small.bin", 10);
    LWrite(root, @"y-large.txt", 5000);
    LWrite(root, @"x-small.txt", 1);
    huge = VMkdir(root, @"Huge");
    for (i = 0; i < 30; i++)
      {
        NSString *sub = VMkdir(huge, [NSString stringWithFormat: @"s%02lu", (unsigned long)i]);

        for (j = 0; j < 40; j++)
          {
            LWrite(sub, [NSString stringWithFormat: @"f%02lu", (unsigned long)j], 1);
          }
      }

    w = VOpen(client, root, YES);
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(w != nil && [LNames(client, w) count] == 6, "the folder shows its six items as a list")

    /* S-VIEW-124: a triangle expands a folder in place, one level. */
    LDisclose(client, w, @"A", @"");
    got = LPaths(client, w);
    i = [got indexOfObject: a];
    want = [NSArray arrayWithObjects: [a stringByAppendingPathComponent: @"a1.txt"],
                                      [a stringByAppendingPathComponent: @"a2.txt"],
                                      [a stringByAppendingPathComponent: @"Asub"], nil];
    WTP_PASS_FIXED(i != NSNotFound && i + 3 < [got count] &&
                   [[NSSet setWithArray: [got subarrayWithRange: NSMakeRange(i + 1, 3)]]
                       isEqual: [NSSet setWithArray: want]], "S-VIEW-124",
                   "S-VIEW-124 the triangle shows the folder's items right below it (%s)", WTPStr(got));
    aRow = [client itemNamed: @"a1.txt" inWindow: w];
    WTP_PASS_FIXED([[aRow objectForKey: WTPItemLevel] intValue] == 1 &&
                   [[[client itemNamed: @"A" inWindow: w] objectForKey: WTPItemLevel] intValue] == 0, "S-VIEW-124",
                   "S-VIEW-124 the rows of an expanded folder are one level deeper");
    PASS(LRowsUnder(client, w, [a stringByAppendingPathComponent: @"Asub"]) == 0,
         "S-VIEW-124 a plain click expands one level only")
    WTP_PASS_FIXED(NSMinX(NSRectFromString([aRow objectForKey: WTPItemIconFrame]))
                   > NSMinX(NSRectFromString([[client itemNamed: @"A" inWindow: w] objectForKey: WTPItemIconFrame])), "S-VIEW-124",
                   "S-VIEW-124 nested rows are indented");

    /* Q-A-0254: the expanded folder follows its contents. */
    LWrite(a, @"a3.txt", 1);
    WTP_PASS_FIXED(VPOLL(5.0, [LPaths(client, w) containsObject: [a stringByAppendingPathComponent: @"a3.txt"]]), "Q-A-0254",
                   "Q-A-0254 an item created in an expanded folder appears below it");

    [client.app selectItems: [NSArray arrayWithObject: @"a1.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED([[[client itemNamed: @"a1.txt" inWindow: w] objectForKey: WTPItemSelected] boolValue], "S-VIEW-124",
                   "S-VIEW-124 a nested row can be selected");

    LDisclose(client, w, @"A", @"");
    PASS(LRowsUnder(client, w, a) == 0, "S-VIEW-124 a second click folds the folder again")

    /* S-CORE-049: option-click expands recursively, at most 1000 rows. */
    LDisclose(client, w, @"Huge", @"alt");
    under = LRowsUnder(client, w, huge);
    WTP_PASS_FIXED(under > 30 && under <= 1000, "S-CORE-049",
                   "S-CORE-049 option-click expands below the folder but adds at most 1000 rows (%lu)",
                   (unsigned long)under);
    LDisclose(client, w, @"Huge", @"alt");
    PASS(LRowsUnder(client, w, huge) == 0, "S-VIEW-124 option-click on an open folder folds it")

    /* S-VIEW-122, S-VIEW-123: Calculate All Sizes. */
    [client.app setViewOption: @"sortColumn" toValue: @"size" ofWindow: w];
    [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED([LCell(client, w, @"Big", @"size") isEqual: @"--"], "S-VIEW-122",
                   "S-VIEW-122 a folder's size is -- until sizes are calculated (%s)",
                   WTPStr(LCell(client, w, @"Big", @"size")));
    got = LNames(client, w);
    want = [NSArray arrayWithObjects: @"A", @"Big", @"Huge", @"Small", @"y-large.txt",
                                      @"x-small.txt", nil];
    WTP_PASS_FIXED([got isEqual: want], "S-VIEW-109",
                   "S-VIEW-109 by size: folders first, then the largest file (%s)", WTPStr(got));

    VFocus(client, w);
    VMenu(client, @"View > Show View Options");
    {
      NSArray *windows = [client.app windows];
      NSNumber *panel = nil;

      for (i = 0; i < [windows count]; i++)
        {
          NSDictionary *d = [windows objectAtIndex: i];

          if ([[d objectForKey: WTPWindowTitle] rangeOfString: @"View Options"].location != NSNotFound)
            {
              panel = [d objectForKey: WTPWindowNumber];
            }
        }
      PASS([WTPClient succeeded: [client.app pressButton: @"Calculate all sizes" inWindow: panel]],
           "S-PREF-302 the list pane has Calculate all sizes")
      [client waitUntilIdle: 20.0];
      bigSize = VSpaceText([NSArray arrayWithObject:
                              [root stringByAppendingPathComponent: @"Big/big.bin"]]);
      WTP_PASS_FIXED(VPOLL(10.0, [LCell(client, w, @"Big", @"size") isEqual: bigSize]), "S-VIEW-122",
                     "S-VIEW-122 with Calculate All Sizes a folder shows the size of everything below it (%s)",
                     WTPStr(LCell(client, w, @"Big", @"size")));
      /* By the space taken: 1200 one-byte files in Huge take more than
       * Big's one file, and A's few blocks more than Small's one. */
      want = [NSArray arrayWithObjects: @"Huge", @"Big", @"A", @"Small", @"y-large.txt",
                                        @"x-small.txt", nil];
      WTP_PASS_FIXED(VPOLL(10.0, [LNames(client, w) isEqual: want]), "S-VIEW-123",
                     "S-VIEW-123 once the walk ends the folders sort by their size (%s)",
                     WTPStr(LNames(client, w)));

      [client.app pressButton: @"Calculate all sizes" inWindow: panel];
      [client waitUntilIdle: 20.0];
      WTP_PASS_FIXED(VPOLL(5.0, [LCell(client, w, @"Big", @"size") isEqual: @"--"]), "S-VIEW-123",
                     "S-VIEW-123 turning the option off forgets the sizes");
      want = [NSArray arrayWithObjects: @"A", @"Big", @"Huge", @"Small", @"y-large.txt",
                                        @"x-small.txt", nil];
      WTP_PASS_FIXED(VPOLL(5.0, [LNames(client, w) isEqual: want]), "S-VIEW-123",
                     "S-VIEW-123 and the folders sort by name again");
      if (panel != nil)
        {
          [client.app closeWindow: panel];
        }
    }

    /* S-VIEW-120: Date Last Opened shows a date. */
    [client.app setViewOption: @"listColumns"
                      toValue: [NSArray arrayWithObjects: @"dateModified", @"dateLastOpened", nil]
                     ofWindow: w];
    [client waitUntilIdle: 20.0];
    cell = LCell(client, w, @"x-small.txt", @"dateLastOpened");
    WTP_PASS_FIXED([cell length] > 2 && ![cell isEqual: @"--"], "S-VIEW-120",
                   "S-VIEW-120 Date Last Opened shows a date (%s)", WTPStr(cell));

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: list view")

  [pool release];
  return 0;
}
