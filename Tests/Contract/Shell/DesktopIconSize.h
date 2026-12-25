/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* DesktopIconSize.h - the app's icon size (the `iconsize` default the
 * Icons preferences write) is the desktop's too: written while the
 * application runs, the desktop's icons take the new size and lie out
 * again without overlapping, also after Clean Up stored their places at
 * the old size (S-DESK-024, S-PREF-104), and so does a folder window
 * without a size of its own, at the standard sizes from 22 to 128.  Shared by Shell/t_DesktopIconSize.m
 * and Scale/t_ScaledDesktopIconSize.m, which runs it at a scale factor;
 * sizes are judged against the 48 points the desktop starts with, so the
 * test does not need to know the factor.  The old application takes the
 * size only when it starts. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static NSNumber *DIDesk(WTPClient *c)
{
  NSArray *desks = ShWindowsOfKind(c, WTPKindDesktop);

  return [desks count] > 0 ? [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
}

/* The desktop's items with a name starting with prefix, or every item when
 * prefix is nil. */
static NSArray *DIItems(WTPClient *c, NSNumber *desk, NSString *prefix)
{
  NSArray *all = ShItems(c, desk);
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *item = [all objectAtIndex: i];

      if (prefix == nil || [[item objectForKey: WTPItemName] hasPrefix: prefix])
        {
          [out addObject: item];
        }
    }
  return out;
}

/* Whether every icon of the desktop is size device pixels wide and high. */
static BOOL DIAllIconsAre(WTPClient *c, NSNumber *desk, double size)
{
  NSArray *items = DIItems(c, desk, nil);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSRect icon = NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemIconFrame]);

      if (fabs(NSWidth(icon) - size) > 1 || fabs(NSHeight(icon) - size) > 1)
        {
          return NO;
        }
    }
  return [items count] > 0;
}

static BOOL DIWaitForSize(WTPClient *c, NSNumber *desk, double size, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (DIAllIconsAre(c, desk, size))
        {
          /* The layout settles in the same pass, but a reload may follow. */
          [NSThread sleepForTimeInterval: 0.5];
          [c waitUntilIdle: 10.0];
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* The names of two items whose icons or names overlap, nil when none do. */
static NSString *DIOverlap(WTPClient *c, NSNumber *desk)
{
  NSArray *items = DIItems(c, desk, nil);
  NSUInteger i, j;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *a = [items objectAtIndex: i];

      for (j = i + 1; j < [items count]; j++)
        {
          NSDictionary *b = [items objectAtIndex: j];
          NSString *keys[] = { WTPItemIconFrame, WTPItemLabelFrame };
          NSUInteger k, l;

          for (k = 0; k < 2; k++)
            {
              for (l = 0; l < 2; l++)
                {
                  NSRect ra = NSInsetRect(NSRectFromString([a objectForKey: keys[k]]), 0.5, 0.5);
                  NSRect rb = NSInsetRect(NSRectFromString([b objectForKey: keys[l]]), 0.5, 0.5);

                  if (NSIntersectsRect(ra, rb))
                    {
                      return [NSString stringWithFormat: @"%@ and %@",
                                       [a objectForKey: WTPItemName],
                                       [b objectForKey: WTPItemName]];
                    }
                }
            }
        }
    }
  return nil;
}

static void DISetIconSize(NSString *value)
{
  if (value == nil)
    {
      ShSh(@"defaults delete org.gnustep.Workspace iconsize", NULL);
    }
  else
    {
      ShSh([NSString stringWithFormat: @"defaults write org.gnustep.Workspace iconsize %@",
                                       value], NULL);
    }
}

/* Writes size and checks the desktop and the folder window follow it
 * without overlapping; unit is device pixels per point.  Once the desktop
 * did not follow, *wait drops, so the old application is not waited for. */
static void DIStep(WTPClient *c, NSNumber *desk, NSNumber *folder, int size, double unit,
                   NSTimeInterval *wait, const char *label)
{
  BOOL followed;
  NSString *overlap;

  DISetIconSize([NSString stringWithFormat: @"%d", size]);
  followed = DIWaitForSize(c, desk, size * unit, *wait);
  WTP_PASS_FIXED(followed, "S-DESK-024",
                 "%s: written while the application runs, a size of %d shows on the desktop",
                 label, size);
  if (!followed)
    {
      *wait = 3.0;
    }
  overlap = DIOverlap(c, desk);
  PASS(overlap == nil, "%s: at %d points no two desktop icons overlap (%s)", label, size,
       WTPStr(overlap ?: @"none"));
  if (folder == nil)
    {
      return;
    }
  WTP_PASS_FIXED(DIWaitForSize(c, folder, size * unit, followed ? 10.0 : 3.0), "S-PREF-104",
                 "%s: a folder window without a size of its own shows %d too", label, size);
  overlap = DIOverlap(c, folder);
  PASS(overlap == nil, "%s: at %d points no two icons of the folder window overlap (%s)",
       label, size, WTPStr(overlap ?: @"none"));
}

/* Runs the checks; label names the suite in the messages. */
static void DIRun(WTPClient *c, const char *label)
{
  NSString *desktop = [ShHome() stringByAppendingPathComponent: @"Desktop"];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *shown = [ShHome() stringByAppendingPathComponent: @"wtp-size-folder"];
  NSNumber *desk = DIDesk(c);
  NSNumber *folder = nil;
  NSRect first;
  double unit;
  /* The old application reads its defaults again about every half
   * minute; once a change was not followed, the rest is not waited for. */
  NSTimeInterval wait = 75.0;
  int i;

  if (desk == nil)
    {
      SKIP("the application lists no desktop window")
    }
  [fm createDirectoryAtPath: desktop withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < 6; i++)
    {
      ShWrite([desktop stringByAppendingPathComponent:
                           [NSString stringWithFormat: @"wtp-size-%d.txt", i]], @"x");
    }
  for (i = 0; i < 100 && [DIItems(c, desk, @"wtp-size-") count] < 6; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  [c waitUntilIdle: 20.0];
  PASS([DIItems(c, desk, @"wtp-size-") count] == 6, "%s: the six files show on the desktop", label)
  first = NSRectFromString([[DIItems(c, desk, nil) objectAtIndex: 0]
                               objectForKey: WTPItemIconFrame]);
  /* 48 points without a size of the app's own (S-DESK-024). */
  unit = NSWidth(first) / 48;
  PASS(unit >= 1 && DIAllIconsAre(c, desk, 48 * unit),
       "%s: the desktop's icons start at 48 points (%g pixels)", label, NSWidth(first))

  /* Places stored at 48 points must not make larger icons overlap. */
  [c.app selectItems: [NSArray array] inWindow: desk];
  [c.app performMenuItem: @"View > Clean Up"];
  [NSThread sleepForTimeInterval: 1.0];
  [c waitUntilIdle: 20.0];

  /* A folder window without a size of its own follows the same size. */
  [fm createDirectoryAtPath: shown withIntermediateDirectories: YES attributes: nil error: NULL];
  for (i = 0; i < 6; i++)
    {
      ShWrite([shown stringByAppendingPathComponent:
                         [NSString stringWithFormat: @"item-%d.txt", i]], @"x");
    }
  [c.app openFolder: shown newBrowser: NO];
  folder = [ShViewerFor(c, shown, 15.0) objectForKey: WTPWindowNumber];
  [c waitUntilIdle: 20.0];
  PASS(folder != nil, "%s: a folder window opens", label);

  DIStep(c, desk, folder, 96, unit, &wait, label);
  DIStep(c, desk, folder, 128, unit, &wait, label);
  DIStep(c, desk, folder, 22, unit, &wait, label);
  DIStep(c, desk, folder, 48, unit, &wait, label);
  DISetIconSize(nil);
  if (folder != nil)
    {
      [c.app closeWindow: folder];
      [c waitUntilIdle: 10.0];
    }
  [fm removeItemAtPath: shown error: NULL];

  for (i = 0; i < 6; i++)
    {
      [fm removeItemAtPath: [desktop stringByAppendingPathComponent:
                                         [NSString stringWithFormat: @"wtp-size-%d.txt", i]]
                     error: NULL];
    }
}
