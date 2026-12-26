/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_IconLabels.m - names in the icon view never run into each other
 * (S-VIEW-025).  A folder of screen and voice recordings with long names,
 * as a user showed it, is opened in the icon view with the names below the
 * icons and beside them, one of them selected: no name meets another name
 * or the icon of another item, and no name is wider than the pitch of the
 * icons, so the names of neighbours keep apart. */

#import "ViewersCommon.h"
#import <AppKit/AppKit.h>
#import <DSStore/DSStore.h>

static NSArray *Names(void)
{
  return [NSArray arrayWithObjects:
    @"Bildschirmaufnahme 2026-12-23 12-20-30", @"Bildschirmaufnahme 2026-12-23 12-55-02",
    @"Bildschirmaufnahme 2026-12-26 12-24-47", @"Computerton 2026-12-23 10-05-19",
    @"Computerton 2026-12-23 10-10-57", @"Computerton 2026-12-26 12-20-30",
    @"Stimme 2026-12-23 09-20-30", @"Stimme 2026-12-23 09-21-58",
    @"Stimme 2026-12-23 10-03-33", @"Stimme 2026-12-23 10-05-19",
    @"Stimme 2026-12-23 10-40-10", @"Tonaufnahme 2026-09-23 07-19-37",
    @"Verylongnamewithoutanyspacesatallforsure.txt", @"a.txt", nil];
}

/* The folder's view record: icons of the size, names below or beside them. */
static void Seed(NSString *dir, int size, BOOL bottom)
{
  NSDictionary *icons = [NSDictionary dictionaryWithObjectsAndKeys:
                                        [NSNumber numberWithInt: size], @"iconSize",
                                        [NSNumber numberWithBool: bottom], @"labelOnBottom", nil];
  DSStore *store = [DSStore createStoreAtPath: [dir stringByAppendingPathComponent: @".DS_Store"]
                                  withEntries: nil];

  [store setEntry: [DSStoreEntry plistEntryForFile: @"." code: @"icvp" dictionary: icons]];
  [store save];
}

/* Whether two icons stand in one row. */
static BOOL SameRow(NSRect a, NSRect b)
{
  return fabs(NSMidY(a) - NSMidY(b)) < 1;
}

/* What the icon view of a folder seeded so shows wrong, as three findings: a name meeting a
 * name or an icon in its row, a name meeting an icon of another row, a name wider than the
 * pitch; nil for each that holds. */
static void Check(WTPClient *c, NSString *root, int size, BOOL bottom,
                  NSString **inRow, NSString **otherRow, NSString **wide)
{
  NSString *dir = VMkdir(root, [NSString stringWithFormat: @"icons-%d-%@", size,
                                         bottom ? @"below" : @"beside"]);
  NSArray *items;
  NSNumber *w;
  NSUInteger i, j, count;
  CGFloat pitch = 0;

  *inRow = *otherRow = *wide = nil;
  for (i = 0; i < [Names() count]; i++)
    {
      VTouch(dir, [Names() objectAtIndex: i]);
    }
  Seed(dir, size, bottom);
  w = VOpen(c, dir, YES);
  if (w == nil)
    {
      *inRow = @"the folder did not open";
      return;
    }
  [c.app setViewType: WTPViewTypeIcon ofWindow: w];
  [c.app setFrame: NSStringFromRect(NSMakeRect(0, 0, 800, 560)) ofWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app selectItems: [NSArray arrayWithObject: @"Bildschirmaufnahme 2026-12-23 12-55-02"]
            inWindow: w];
  [c waitUntilIdle: 20.0];
  items = [c.app itemsInWindow: w];
  count = [items count];
  for (i = 0; i < count; i++)
    {
      NSRect icon = NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemIconFrame]);

      for (j = 0; j < count; j++)
        {
          NSRect other = NSRectFromString([[items objectAtIndex: j] objectForKey: WTPItemIconFrame]);

          if (i != j && SameRow(icon, other) && NSMidX(other) > NSMidX(icon)
              && (pitch == 0 || NSMidX(other) - NSMidX(icon) < pitch))
            {
              pitch = NSMidX(other) - NSMidX(icon);
            }
        }
    }
  for (i = 0; i < count; i++)
    {
      NSDictionary *a = [items objectAtIndex: i];
      NSRect label = NSRectFromString([a objectForKey: WTPItemLabelFrame]);
      NSRect icon = NSRectFromString([a objectForKey: WTPItemIconFrame]);

      if (*wide == nil && pitch > 0 && NSWidth(label) > pitch)
        {
          *wide = [NSString stringWithFormat: @"%@ is %.0f wide at a pitch of %.0f",
                            [a objectForKey: WTPItemName], NSWidth(label), pitch];
        }
      for (j = 0; j < count; j++)
        {
          NSDictionary *b = [items objectAtIndex: j];
          NSRect otherIcon = NSRectFromString([b objectForKey: WTPItemIconFrame]);
          NSString *what = nil;

          if (i == j)
            {
              continue;
            }
          if (NSIntersectsRect(label, NSRectFromString([b objectForKey: WTPItemLabelFrame])))
            {
              what = @"name";
            }
          else if (NSIntersectsRect(label, otherIcon))
            {
              what = @"icon";
            }
          if (what == nil)
            {
              continue;
            }
          what = [NSString stringWithFormat: @"%@ (%@) meets the %@ of %@", [a objectForKey: WTPItemName],
                           NSStringFromRect(label), what, [b objectForKey: WTPItemName]];
          if (SameRow(icon, otherIcon) || [what rangeOfString: @"the name"].location != NSNotFound)
            {
              *inRow = *inRow ?: what;
            }
          else
            {
              *otherRow = *otherRow ?: what;
            }
        }
    }
  VClose(c, w);
  [c waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: names in the icon view never meet")
    NSString *root, *inRow, *otherRow, *wide;
    int sizes[] = { 48, 64 };
    unsigned k;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"labels");

    for (k = 0; k < sizeof(sizes) / sizeof(sizes[0]); k++)
      {
        Check(client, root, sizes[k], YES, &inRow, &otherRow, &wide);
        PASS(inRow == nil, "S-VIEW-025 below %d-point icons no name meets another name or an icon"
             " beside it (%s)", sizes[k], [[inRow description] UTF8String]);
        PASS(wide == nil, "S-VIEW-025 below %d-point icons no name is wider than the pitch (%s)",
             sizes[k], [[wide description] UTF8String]);
        PASS(otherRow == nil, "S-VIEW-002 below %d-point icons no name reaches the icon of the row"
             " below (%s)", sizes[k], [[otherRow description] UTF8String]);
      }

    Check(client, root, 64, NO, &inRow, &otherRow, &wide);
    PASS(inRow == nil && otherRow == nil, "S-VIEW-025 beside the icons no name meets another name"
         " or icon (%s %s)", [[inRow description] UTF8String], [[otherRow description] UTF8String]);
    PASS(wide == nil, "S-VIEW-025 beside the icons no name is wider than the pitch (%s)",
         [[wide description] UTF8String]);

    VRemove(root);
  END_SET("Viewers: names in the icon view never meet")

  [pool release];
  return 0;
}
