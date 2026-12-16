/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ArrangeLogically.m - View > Arrange Logically and the arrangement of a
 * source checkout opened for the first time (S-VIEW-022, S-VIEW-050 to
 * S-VIEW-066).  Cards: Q-C-0073. */

#import "ViewersCommon.h"

static NSRect AIcon(WTPClient *c, NSNumber *w, NSString *name)
{
  NSDictionary *item = [c itemNamed: name inWindow: w];
  NSString *frame = [item objectForKey: WTPItemIconFrame];

  return NSRectFromString(frame != nil ? frame : [item objectForKey: WTPItemFrame]);
}

static NSInteger ALabel(WTPClient *c, NSNumber *w, NSString *name)
{
  return [[[c itemNamed: name inWindow: w] objectForKey: WTPItemLabel] integerValue];
}

/* Same column: the icon centers are within a point of each other. */
static BOOL ASameColumn(WTPClient *c, NSNumber *w, NSString *a, NSString *b)
{
  return fabs(NSMidX(AIcon(c, w, a)) - NSMidX(AIcon(c, w, b))) <= 1.0;
}

/* a is drawn higher on the screen than b (screen y grows upwards). */
static BOOL AAbove(WTPClient *c, NSNumber *w, NSString *a, NSString *b)
{
  return NSMidY(AIcon(c, w, a)) > NSMidY(AIcon(c, w, b)) + 1.0;
}

static BOOL ALabelsApart(WTPClient *c, NSNumber *w)
{
  NSArray *items = [c.app itemsInWindow: w];
  NSUInteger i, j;

  for (i = 0; i < [items count]; i++)
    {
      for (j = i + 1; j < [items count]; j++)
        {
          NSRect a = NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemLabelFrame]);
          NSRect b = NSRectFromString([[items objectAtIndex: j] objectForKey: WTPItemLabelFrame]);

          if (NSIntersectsRect(NSInsetRect(a, 1, 1), NSInsetRect(b, 1, 1)))
            {
              return NO;
            }
        }
    }
  return YES;
}

static NSUInteger AIndexIn(NSArray *menu, NSString *title)
{
  NSUInteger i;

  for (i = 0; i < [menu count]; i++)
    {
      if ([[[menu objectAtIndex: i] objectForKey: WTPMenuTitle] isEqual: title])
        {
          return i;
        }
    }
  return NSNotFound;
}

static NSString *AEmptySpace(WTPClient *c, NSNumber *w)
{
  NSRect f = VFrame(c, w);

  return NSStringFromPoint(NSMakePoint(NSMaxX(f) - 30, NSMinY(f) + 50));
}

/* Gives name the label title from the File menu and answers the number
 * the application reports for it. */
static NSInteger ASetLabel(WTPClient *c, NSNumber *w, NSString *name, NSString *title)
{
  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  VMenu(c, [@"File > Label > " stringByAppendingString: title]);
  VPOLL(5.0, ALabel(c, w, name) != 0);
  [c.app selectItems: [NSArray array] inWindow: w];
  [c waitUntilIdle: 20.0];
  return ALabel(c, w, name);
}

static void AProject(NSString *folder)
{
  VTouch(folder, @"README.md");
  VTouch(folder, @"TODO");
  VMkdir(folder, @"examples");
  VTouch(folder, @"proj.c");
  VTouch(folder, @"Makefile");
  VMkdir(folder, @"src");
  VTouch(folder, @"LICENSE");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: a source checkout opened for the first time")
    NSString *root, *folder;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = VTempRoot(@"checkout");
    folder = VMkdir(root, @"tool");
    VMkdir(folder, @".git");
    VTouch(folder, @"README");
    VTouch(folder, @"main.c");
    VTouch(folder, @"tool.c");

    w = VOpen(client, folder, YES);
    VFocus(client, w);
    PASS(VPOLL(5.0, AAbove(client, w, @"README", @"tool.c") && ASameColumn(client, w, @"README", @"tool.c")
         && AAbove(client, w, @"tool.c", @"main.c")),
         "S-VIEW-066 it is arranged logically before it appears (%s %s %s)",
         [NSStringFromRect(AIcon(client, w, @"README")) UTF8String],
         [NSStringFromRect(AIcon(client, w, @"tool.c")) UTF8String],
         [NSStringFromRect(AIcon(client, w, @"main.c")) UTF8String])
    WTP_PASS_FIXED(ALabel(client, w, @"README") == 0, "S-VIEW-066", "no label is set on opening");
    WTP_PASS_FIXED(!VExists([folder stringByAppendingPathComponent: @".DS_Store"]), "S-VIEW-036",
                   "nothing is written on opening");
    VClose(client, w);
    VRemove(root);
  END_SET("Viewers: a source checkout opened for the first time")

  START_SET("Viewers: Arrange Logically")
    NSString *root, *folder, *sorted;
    NSNumber *w;
    NSArray *menu;
    NSUInteger clean, arrange;
    CGFloat pitch;
    NSInteger green, blue;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"arrangelogically");
    /* The number a label goes by is the application's own answer for it,
     * taken in a window of its own. */
    folder = VMkdir(root, @"ref");
    VTouch(folder, @"g.txt");
    VTouch(folder, @"b.txt");
    w = VOpen(client, folder, YES);
    VFocus(client, w);
    green = ASetLabel(client, w, @"g.txt", @"Green");
    blue = ASetLabel(client, w, @"b.txt", @"Blue");
    VClose(client, w);
    folder = VMkdir(root, @"proj");
    AProject(folder);

    w = VOpen(client, folder, YES);
    VFocus(client, w);
    menu = [client.app menuItemsUnder: @"View"];
    clean = AIndexIn(menu, @"Clean Up By");
    arrange = AIndexIn(menu, @"Arrange Logically");
    PASS(arrange != NSNotFound && arrange == clean + 1,
         "S-VIEW-050 View > Arrange Logically follows Clean Up By")
    PASS([[[client menuItem: @"View > Arrange Logically"] objectForKey: WTPMenuKey] length] == 0,
         "S-VIEW-050 it has no key equivalent")
    PASS(VMenuEnabled(client, @"View > Arrange Logically"), "S-VIEW-050 enabled in an icon view")

    PASS(VMenu(client, @"View > Arrange Logically"), "Arrange Logically is performed")
    [NSThread sleepForTimeInterval: 0.5];
    [client waitUntilIdle: 20.0];
    PASS(AAbove(client, w, @"README.md", @"TODO") && AAbove(client, w, @"TODO", @"examples")
         && AAbove(client, w, @"examples", @"proj.c"),
         "S-VIEW-058 the README, the notes, the examples, then the main artifact")
    PASS(ASameColumn(client, w, @"README.md", @"TODO") && ASameColumn(client, w, @"TODO", @"examples")
         && ASameColumn(client, w, @"examples", @"proj.c"),
         "S-VIEW-062 each alone in its row, centered on one column")
    pitch = NSMidY(AIcon(client, w, @"README.md")) - NSMidY(AIcon(client, w, @"TODO"));
    PASS(fabs(NSMidY(AIcon(client, w, @"TODO")) - NSMidY(AIcon(client, w, @"examples")) - pitch) <= 1.0
         && fabs(NSMidY(AIcon(client, w, @"examples")) - NSMidY(AIcon(client, w, @"proj.c")) - 2 * pitch)
              <= 1.0,
         "S-VIEW-058 one row pitch, one empty row before the main artifact")
    PASS(AAbove(client, w, @"proj.c", @"Makefile") && AAbove(client, w, @"proj.c", @"src")
         && AAbove(client, w, @"proj.c", @"LICENSE"),
         "S-VIEW-058 everything else below the main artifact")
    PASS(ALabelsApart(client, w), "S-VIEW-060 no two names overlap")
    PASS(green != 0 && VPOLL(5.0, ALabel(client, w, @"README.md") == green),
         "S-VIEW-065 the README is labeled Green (%ld, Green is %ld)",
         (long)ALabel(client, w, @"README.md"), (long)green)
    PASS(VExists([folder stringByAppendingPathComponent: @".DS_Store"]),
         "S-VIEW-064 the positions are written to the folder store")

    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED(!VMenuEnabled(client, @"View > Arrange Logically"), "S-VIEW-050",
                   "disabled in a list view");
    VClose(client, w);

    /* An arrangement in force is turned off so the result shows. */
    sorted = VMkdir(root, @"other/proj");
    AProject(sorted);
    w = VOpen(client, sorted, YES);
    VFocus(client, w);
    VMenu(client, @"View > Sort By > Size");
    VMenu(client, @"View > Arrange Logically");
    [NSThread sleepForTimeInterval: 0.5];
    [client waitUntilIdle: 20.0];
    WTP_PASS_FIXED(AAbove(client, w, @"README.md", @"proj.c")
                   && ASameColumn(client, w, @"README.md", @"proj.c"),
                   "S-VIEW-064", "with Sort By in force the arrangement still shows (%s, %s)",
                   [NSStringFromRect(AIcon(client, w, @"README.md")) UTF8String],
                   [NSStringFromRect(AIcon(client, w, @"proj.c")) UTF8String]);
    VClose(client, w);

    /* Labels the command sets replace those the items had. */
    sorted = VMkdir(root, @"mk");
    VTouch(sorted, @"GNUmakefile");
    VTouch(sorted, @"README");
    w = VOpen(client, sorted, YES);
    VFocus(client, w);
    ASetLabel(client, w, @"README", @"Red");
    /* Arranged in a window that has seen no labelling. */
    VClose(client, w);
    w = VOpen(client, sorted, YES);
    VFocus(client, w);
    VMenu(client, @"View > Arrange Logically");
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, ALabel(client, w, @"README") == green),
         "S-VIEW-065 the entry point's label is replaced by Green")
    PASS(blue != 0 && VPOLL(5.0, ALabel(client, w, @"GNUmakefile") == blue),
         "S-VIEW-065 a GNUmakefile is labeled Blue")
    /* Asked again while the window still settles. */
    VPOLL(5.0, VFocus(client, w)
               && [(menu = [client.app contextMenuItemsAtPoint: AEmptySpace(client, w) inWindow: w]) count] > 0);
    PASS(AIndexIn(menu, @"Arrange Logically") != NSNotFound
         && AIndexIn(menu, @"Arrange Logically") == AIndexIn(menu, @"Clean Up By") + 1,
         "S-VIEW-050 the empty-space menu offers it after Clean Up By (%s)",
         WTPStr([WTPPlain(menu) valueForKey: WTPMenuTitle]))
    VClose(client, w);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: Arrange Logically")

  [pool release];
  return 0;
}
