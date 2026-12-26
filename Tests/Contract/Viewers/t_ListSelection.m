/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ListSelection.m - a multiple selection in the list view picks exactly
 * what the clicks and keys mean, with the real X pointer and modifiers:
 * a click sets the anchor (S-CORE-056), Command-click toggles and moves it
 * (S-CORE-057), Shift-click selects the range from the anchor and replaces
 * the range before it (S-CORE-058), also after a file was added, the sort
 * changed or a folder was expanded, when the rows moved under the anchor
 * (S-CORE-053), Shift with an arrow (S-CORE-067), type-ahead, and a band
 * from the empty space below the rows (S-CORE-061).  Each check names the
 * whole selection. */

#import "../Shell/ShellHelpers.h"
#import "ViewersCommon.h"

static int Height;

/* A point in the Name column of a row, on its name, in X coordinates. */
static NSPoint RowPoint(WTPClient *c, NSNumber *w, NSString *name)
{
  NSDictionary *item = ShItemNamed(c, w, name);
  NSRect row = NSRectFromString([item objectForKey: WTPItemFrame]);

  return NSMakePoint(NSMinX(row) + 40, Height - NSMidY(row));
}

static void Pause(WTPClient *c)
{
  /* Longer than the double click interval, so no two clicks join. */
  [NSThread sleepForTimeInterval: 0.8];
  [c waitUntilIdle: 10.0];
}

/* A click with a modifier held (xdotool's "alt" is Command here). */
static void Click(WTPClient *c, NSPoint p, NSString *modifier)
{
  if (modifier != nil)
    {
      ShX([@"keydown " stringByAppendingString: modifier]);
    }
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)p.x, (int)p.y]);
  if (modifier != nil)
    {
      [NSThread sleepForTimeInterval: 0.2];
      ShX([@"keyup " stringByAppendingString: modifier]);
    }
  Pause(c);
}

static void ClickRow(WTPClient *c, NSNumber *w, NSString *name, NSString *modifier)
{
  Click(c, RowPoint(c, w, name), modifier);
}

/* A real drag in steps, with a modifier held. */
static void Drag(WTPClient *c, NSPoint from, NSPoint to, NSString *modifier)
{
  int i;

  if (modifier != nil)
    {
      ShX([@"keydown " stringByAppendingString: modifier]);
    }
  ShX([NSString stringWithFormat: @"mousemove %d %d mousedown 1", (int)from.x, (int)from.y]);
  [NSThread sleepForTimeInterval: 0.3];
  for (i = 1; i <= 10; i++)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d",
                    (int)(from.x + (to.x - from.x) * i / 10),
                    (int)(from.y + (to.y - from.y) * i / 10)]);
      [NSThread sleepForTimeInterval: 0.08];
    }
  [NSThread sleepForTimeInterval: 0.3];
  ShX(@"mouseup 1");
  if (modifier != nil)
    {
      [NSThread sleepForTimeInterval: 0.2];
      ShX([@"keyup " stringByAppendingString: modifier]);
    }
  Pause(c);
}

static void Key(WTPClient *c, NSString *chord)
{
  ShX([@"key " stringByAppendingString: chord]);
  Pause(c);
}

/* The selected names without extensions, in name order. */
static NSString *Selected(WTPClient *c, NSNumber *w)
{
  NSMutableArray *names = [NSMutableArray array];
  NSArray *items = ShItems(c, w);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];

      if ([[item objectForKey: WTPItemSelected] boolValue])
        {
          [names addObject: [[item objectForKey: WTPItemName] stringByDeletingPathExtension]];
        }
    }
  return [[names sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @" "];
}

static void Write(NSString *dir, NSString *name, NSUInteger size)
{
  NSMutableData *d = [NSMutableData dataWithLength: size];

  [d writeToFile: [dir stringByAppendingPathComponent: name] atomically: NO];
}

/* Waits until the window shows name (or no longer does, when gone). */
static BOOL WaitForRow(WTPClient *c, NSNumber *w, NSString *name, BOOL shown)
{
  int round;

  for (round = 0; round < 60; round++)
    {
      if ((ShItemNamed(c, w, name) != nil) == shown)
        {
          [c waitUntilIdle: 10.0];
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.25];
    }
  return NO;
}

/* The names in the order the rows show them. */
static NSString *Order(WTPClient *c, NSNumber *w)
{
  NSArray *items = ShItems(c, w);
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      [names addObject: [[[items objectAtIndex: i] objectForKey: WTPItemName]
                           stringByDeletingPathExtension]];
    }
  return [names componentsJoinedByString: @" "];
}

/* The rows from one name to another in the order shown, as Selected
 * writes them. */
static NSString *Range(WTPClient *c, NSNumber *w, NSString *from, NSString *to)
{
  NSArray *order = [Order(c, w) componentsSeparatedByString: @" "];
  NSUInteger a = [order indexOfObject: from], b = [order indexOfObject: to];

  if (a == NSNotFound || b == NSNotFound)
    {
      return @"?";
    }
  order = [order subarrayWithRange: NSMakeRange(MIN(a, b), MAX(a, b) - MIN(a, b) + 1)];
  return [[order sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @" "];
}

static BOOL PanelShown(void)
{
  return system("xdotool search --onlyvisible --name 'View Options$' >/dev/null 2>&1") == 0;
}

/* Takes the view options panel off the screen, as it would lie over the
 * rows and take the clicks meant for them.  On a busy machine the
 * application maps the panel more than once as it shows it, so a panel
 * taken off the screen too early comes back; it is gone only once it
 * stays off the screen. */
static void HidePanel(WTPClient *c)
{
  int round;

  if (!VPOLL(2.0, PanelShown()))
    {
      NSLog(@"no panel to hide");
      return;
    }
  [c waitUntilIdle: 10.0];
  [NSThread sleepForTimeInterval: 0.5];
  for (round = 0; round < 10 && PanelShown(); round++)
    {
      if (system("xdotool search --onlyvisible --name 'View Options$' windowunmap %@ "
                 ">/dev/null 2>&1") != 0)
        {
          NSLog(@"the panel cannot be hidden");
        }
      [c waitUntilIdle: 10.0];
      [NSThread sleepForTimeInterval: 1.0];
    }
}

/* Sets the sort column; the old application shows the view options panel
 * for it. */
static void SortBy(WTPClient *c, NSNumber *w, NSString *column)
{
  [c.app setViewOption: @"sortColumn" toValue: column ofWindow: w];
  [c waitUntilIdle: 10.0];
  HidePanel(c);
  /* Focused again without a click and without the test protocol's focus
   * helper, which would clear the selection. */
  if (!VFlag(c, w, WTPWindowKey))
    {
      ShX([NSString stringWithFormat: @"search --onlyvisible --name '^%@$' windowactivate",
                    VProp(c, w, WTPWindowTitle)]);
    }
  Pause(c);
}

#define SEL_IS(want, what) \
  PASS_EQUAL(Selected(client, w), want, what)

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: list selection")
    NSString *geometry, *root, *dir, *want;
    NSNumber *w;
    NSDictionary *panel;
    NSEnumerator *e;
    NSRect last, icon;
    NSPoint below;
    int i;
    BOOL sorted;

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
    /* Windows and panels left by other tests would lie under the pointer. */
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

    root = VTempRoot(@"listsel");
    dir = VMkdir(root, @"files");
    /* Sizes out of name order, so a sort by size moves the rows about. */
    for (i = 1; i <= 8; i++)
      {
        static const int kilobytes[] = { 5, 3, 8, 1, 7, 2, 6, 4 };

        Write(dir, [NSString stringWithFormat: @"f%d.txt", i], 1000 * kilobytes[i - 1]);
      }
    VTouch(VMkdir(dir, @"D"), @"d1.txt");
    VTouch([dir stringByAppendingPathComponent: @"D"], @"d2.txt");

    w = [ShPlain([client.app openFolder: dir newBrowser: NO]) objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 20.0];
    [client.app setFrame: NSStringFromRect(NSMakeRect(5, 40, 700, 520)) ofWindow: w];
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    Pause(client);
    NSLog(@"order %@", Order(client, w));

    /* S-CORE-056, S-CORE-058: a click, then Shift-click ranges from it. */
    ClickRow(client, w, @"f2.txt", nil);
    SEL_IS(@"f2", "S-CORE-056 a click selects the row");
    ClickRow(client, w, @"f5.txt", @"shift");
    SEL_IS(@"f2 f3 f4 f5", "S-CORE-058 Shift-click selects the range from the clicked row");
    /* S-CORE-057: Command-click adds one row and moves the anchor there. */
    ClickRow(client, w, @"f7.txt", @"alt");
    SEL_IS(@"f2 f3 f4 f5 f7", "S-CORE-057 Command-click adds the row");
    ClickRow(client, w, @"f8.txt", @"shift");
    SEL_IS(@"f2 f3 f4 f5 f7 f8", "S-CORE-057 the next Shift range starts at the Command-click");

    /* S-CORE-058: a second Shift-click replaces the range. */
    ClickRow(client, w, @"f3.txt", nil);
    SEL_IS(@"f3", "S-CORE-056 a click replaces a multiple selection");
    ClickRow(client, w, @"f6.txt", @"shift");
    SEL_IS(@"f3 f4 f5 f6", "S-CORE-058 Shift-click down from the anchor");
    ClickRow(client, w, @"f4.txt", @"shift");
    SEL_IS(@"f3 f4", "S-CORE-058 a Shift-click to a shorter range drops the rest");
    ClickRow(client, w, @"f1.txt", @"shift");
    SEL_IS(@"f1 f2 f3", "S-CORE-058 a Shift-click above the anchor turns the range");

    /* S-CORE-056: a click on the one selected row makes it the anchor,
     * even when a Command-click had put the anchor elsewhere. */
    ClickRow(client, w, @"f5.txt", nil);
    ClickRow(client, w, @"f2.txt", @"alt");
    ClickRow(client, w, @"f5.txt", @"alt");
    SEL_IS(@"f2", "S-CORE-057 Command-click takes a row out");
    ClickRow(client, w, @"f2.txt", nil);
    ClickRow(client, w, @"f4.txt", @"shift");
    SEL_IS(@"f2 f3 f4", "S-CORE-056 a click on the selected row moves the anchor to it");

    /* S-CORE-053: a file added between the rows moves them; the anchor
     * stays with its file. */
    ClickRow(client, w, @"f6.txt", nil);
    ClickRow(client, w, @"f4.txt", @"shift");
    SEL_IS(@"f4 f5 f6", "S-CORE-058 Shift-click up from the anchor");
    VTouch(dir, @"f45.txt");
    PASS(WaitForRow(client, w, @"f45.txt", YES), "the added file shows");
    SEL_IS(@"f4 f5 f6", "S-CORE-053 a file added keeps the selection");
    ClickRow(client, w, @"f7.txt", @"shift");
    /* The old application forgets the anchor and ranges from the first
     * selected row, which adds rows the user did not mean. */
    WTP_PASS_FIXED([Selected(client, w) isEqual: @"f6 f7"], "S-CORE-053",
                   "after a file was added Shift-click ranges from the anchor (%s)",
                   WTPStr(Selected(client, w)));
    [[NSFileManager defaultManager]
      removeItemAtPath: [dir stringByAppendingPathComponent: @"f45.txt"] error: NULL];
    PASS(WaitForRow(client, w, @"f45.txt", NO), "the removed file goes");

    /* S-CORE-053: the sort turns the rows around; the anchor stays with
     * its file and the range it made is still the one replaced. */
    ClickRow(client, w, @"f4.txt", nil);
    ClickRow(client, w, @"f2.txt", @"shift");
    SEL_IS(@"f2 f3 f4", "S-CORE-058 a range above the anchor");
    SortBy(client, w, @"size");
    NSLog(@"order by size %@", Order(client, w));
    sorted = ![Order(client, w) isEqual: @"D f1 f2 f3 f4 f5 f6 f7 f8"];
    /* The old application does not sort by size (S-VIEW-109). */
    WTP_PASS_FIXED(sorted, "S-VIEW-109", "the sort by size moves the rows");
    SEL_IS(@"f2 f3 f4", "S-CORE-053 a sort keeps the selection");
    want = Range(client, w, @"f4", @"f6");
    ClickRow(client, w, @"f6.txt", @"shift");
    WTP_PASS_FIXED([Selected(client, w) isEqual: want], "S-VIEW-109",
                   "S-CORE-053 after a sort Shift-click ranges from the anchor (%s, %s)",
                   WTPStr(want), WTPStr(Selected(client, w)));
    if (sorted)
      {
        SortBy(client, w, @"name");
      }
    PASS_EQUAL(Order(client, w), @"D f1 f2 f3 f4 f5 f6 f7 f8", "the rows are in name order");

    /* S-VIEW-124: expanding a folder above moves the rows down. */
    ClickRow(client, w, @"f4.txt", nil);
    ClickRow(client, w, @"f2.txt", @"shift");
    icon = NSRectFromString([ShItemNamed(client, w, @"D") objectForKey: WTPItemIconFrame]);
    Click(client, NSMakePoint(NSMinX(icon) - 7, Height - NSMidY(icon)), nil);
    /* The old application's triangle does not show the rows in place
     * (S-VIEW-124). */
    WTP_PASS_FIXED(WaitForRow(client, w, @"d2.txt", YES), "S-VIEW-124", "the folder opens in place");
    SEL_IS(@"f2 f3 f4", "S-VIEW-124 expanding a folder keeps the selection");
    ClickRow(client, w, @"f6.txt", @"shift");
    SEL_IS(@"f4 f5 f6", "S-VIEW-124 after an expand Shift-click ranges from the anchor");
    ClickRow(client, w, @"d1.txt", @"shift");
    WTP_PASS_FIXED([Selected(client, w) isEqual: @"d1 d2 f1 f2 f3 f4"], "S-VIEW-124",
                   "the range reaches into the folder's rows (%s)", WTPStr(Selected(client, w)));
    Click(client, NSMakePoint(NSMinX(icon) - 7, Height - NSMidY(icon)), nil);
    PASS(WaitForRow(client, w, @"d2.txt", NO), "the folder is closed");

    /* S-CORE-067: Shift with an arrow moves the end of the range. */
    ClickRow(client, w, @"f3.txt", nil);
    Key(client, @"shift+Down");
    Key(client, @"shift+Down");
    SEL_IS(@"f3 f4 f5", "S-CORE-067 Shift-Down extends the range");
    Key(client, @"shift+Up");
    Key(client, @"shift+Up");
    Key(client, @"shift+Up");
    SEL_IS(@"f2 f3", "S-CORE-067 Shift-Up turns it at the anchor");
    ClickRow(client, w, @"f6.txt", @"shift");
    SEL_IS(@"f3 f4 f5 f6", "S-CORE-067 a Shift-click after the arrows ranges from the anchor");

    /* Type-ahead selects the one row it finds. */
    ClickRow(client, w, @"f2.txt", nil);
    ClickRow(client, w, @"f4.txt", @"shift");
    /* Both keys within the typing interval, however busy the machine. */
    ShX(@"type --delay 50 f7");
    Pause(client);
    [NSThread sleepForTimeInterval: 1.5];
    SEL_IS(@"f7", "type-ahead selects only the row it finds");
    ClickRow(client, w, @"f8.txt", @"shift");
    SEL_IS(@"f7 f8", "type-ahead moves the anchor to that row");

    /* S-CORE-061: a band from below the rows selects the rows it crosses. */
    last = NSRectFromString([ShItemNamed(client, w, @"f8.txt") objectForKey: WTPItemFrame]);
    below = NSMakePoint(NSMinX(last) + 300, Height - NSMinY(last) + 40);
    ClickRow(client, w, @"f2.txt", nil);
    Drag(client, below, RowPoint(client, w, @"f7.txt"), nil);
    SEL_IS(@"f7 f8", "S-CORE-061 a band selects only the rows it crosses");
    ClickRow(client, w, @"f2.txt", nil);
    Drag(client, below, RowPoint(client, w, @"f7.txt"), @"shift");
    SEL_IS(@"f2 f7 f8", "S-CORE-061 a band with Shift adds the rows it crosses");
    ClickRow(client, w, @"f8.txt", @"alt");
    Drag(client, below, RowPoint(client, w, @"f7.txt"), @"alt");
    SEL_IS(@"f2 f7 f8", "S-CORE-061 a band with Command adds the rows it crosses too");

    /* Command-click on a selected row in a range, then Shift-click. */
    ClickRow(client, w, @"f2.txt", nil);
    ClickRow(client, w, @"f4.txt", @"alt");
    ClickRow(client, w, @"f4.txt", @"alt");
    ClickRow(client, w, @"f6.txt", @"shift");
    SEL_IS(@"f2 f4 f5 f6",
           "S-CORE-057 a Command-click that takes a row out still moves the anchor there");

    ShCloseViewersUnder(client, root);
    VRemove(root);
  END_SET("Viewers: list selection")

  [pool release];
  return 0;
}
