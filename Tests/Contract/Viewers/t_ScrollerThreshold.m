/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScrollerThreshold.m - a folder of pictures shown in a window just about
 * as tall as its content (S-VIEW-382).  At such a size the content fits
 * only without the vertical scroller; a layout that follows the scroller
 * it toggles would lay out forever.  The window is swept pixel by pixel
 * across that boundary in each view, while the pictures' thumbnails come
 * in, and the application has to stay alive and settle on one layout at
 * every size. */

#import "ViewersCommon.h"
#import <AppKit/AppKit.h>
#import <DSStore/DSStore.h>

/* How many pictures the folder holds, and whether it is shown in a spatial
 * window: the scaled variant needs the room of a window without toolbar
 * and sidebar, and fewer pictures, for all of them to fit on the screen in
 * one row less. */
#ifndef ST_PICTURES
/* 18: with 24 the content needed 575 of the 580 points a window may take
 * here, and more on the CI machines, where no threshold was found. */
#define ST_PICTURES 18
#endif
#ifndef ST_SPATIAL
#define ST_SPATIAL NO
#endif


/* A picture of the given size, as a screenshot would be. */
static NSData *Picture(int w, int h, int seed)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                   pixelsWide: w
                                                                   pixelsHigh: h
                                                                bitsPerSample: 8
                                                              samplesPerPixel: 3
                                                                     hasAlpha: NO
                                                                     isPlanar: NO
                                                               colorSpaceName: NSDeviceRGBColorSpace
                                                                  bytesPerRow: w * 3
                                                                 bitsPerPixel: 24]
                            autorelease];
  unsigned char *p = [rep bitmapData];
  int x, y;

  for (y = 0; y < h; y++)
    {
      for (x = 0; x < w; x++)
        {
          p[(y * w + x) * 3] = (unsigned char)(x * 255 / w);
          p[(y * w + x) * 3 + 1] = (unsigned char)(y * 255 / h);
          p[(y * w + x) * 3 + 2] = (unsigned char)(seed * 9);
        }
    }
  return [rep representationUsingType: NSPNGFileType properties: [NSDictionary dictionary]];
}

/* Small icons with their names below, as the folder's view record. */
static void seedStore(NSString *dir)
{
  NSDictionary *icons = [NSDictionary dictionaryWithObjectsAndKeys:
                                        [NSNumber numberWithInt: 16], @"iconSize",
                                        [NSNumber numberWithBool: YES], @"labelOnBottom", nil];
  DSStore *store = [DSStore createStoreAtPath: [dir stringByAppendingPathComponent: @".DS_Store"]
                                  withEntries: nil];

  [store setEntry: [DSStoreEntry plistEntryForFile: @"." code: @"icvp" dictionary: icons]];
  [store save];
}

/* What the window shows, read twice: a layout that has settled reads the
 * same both times. */
static NSString *Layout(WTPClient *c, NSNumber *w)
{
  NSDictionary *win = VWin(c, w);
  NSArray *items = [c.app itemsInWindow: w];
  NSMutableString *s = [NSMutableString string];
  NSUInteger i;

  [s appendFormat: @"v%d h%d", [[win objectForKey: WTPWindowHasVScroller] boolValue],
                   [[win objectForKey: WTPWindowHasHScroller] boolValue]];
  for (i = 0; i < [items count]; i++)
    {
      [s appendFormat: @" %@", [[items objectAtIndex: i] objectForKey: WTPItemFrame]];
    }
  return s;
}

/* Gives the window a size, keeping its top left corner, and reports whether
 * the application answered and settled on one layout. */
static BOOL Resize(WTPClient *c, NSNumber *w, CGFloat width, CGFloat height, NSString **why)
{
  const CGFloat left = 20, top = 580;
  NSString *first, *second;

  [c.app setFrame: NSStringFromRect(NSMakeRect(left, top - height, width, height)) ofWindow: w];
  if (![c waitUntilIdle: 20.0] || [c.app wtpVersion] != WTPProtocolVersion)
    {
      *why = [NSString stringWithFormat: @"no answer at %.0f x %.0f", width, height];
      return NO;
    }
  first = Layout(c, w);
  [NSThread sleepForTimeInterval: 0.2];
  [c waitUntilIdle: 20.0];
  second = Layout(c, w);
  if (![first isEqual: second])
    {
      *why = [NSString stringWithFormat: @"the layout kept changing at %.0f x %.0f", width, height];
      return NO;
    }
  return YES;
}

/* The icons in the top row of the window. */
static int Columns(WTPClient *c, NSNumber *w)
{
  NSArray *items = [c.app itemsInWindow: w];
  CGFloat top = -1;
  int n = 0;
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      top = MAX(top, NSMaxY(NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemIconFrame])));
    }
  for (i = 0; i < [items count]; i++)
    {
      if (fabs(NSMaxY(NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemIconFrame])) - top) < 1)
        {
          n++;
        }
    }
  return n;
}

/* The lowest window height, between low and high, at which the window shows
 * no vertical scroller; 0 when even high needs one. */
static CGFloat Threshold(WTPClient *c, NSNumber *w, CGFloat width, CGFloat low, CGFloat high,
                         NSString **why)
{
  if (!Resize(c, w, width, high, why) || VFlag(c, w, WTPWindowHasVScroller))
    {
      return 0;
    }
  while (high - low > 1)
    {
      CGFloat mid = floor((low + high) / 2);

      if (!Resize(c, w, width, mid, why))
        {
          return 0;
        }
      if (VFlag(c, w, WTPWindowHasVScroller))
        {
          low = mid;
        }
      else
        {
          high = mid;
        }
    }
  return high;
}

/* Crosses the threshold height one pixel at a time at the given width.  With
 * switch set, the window shows the list and then the icons again at every
 * size, so the icons are also laid out where the list left the scrollers. */
static BOOL Cross(WTPClient *c, NSNumber *w, CGFloat width, CGFloat threshold, BOOL viaList,
                  NSString **why)
{
  CGFloat h;

  for (h = threshold - 1; h <= threshold + 2; h += 1)
    {
      if (!Resize(c, w, width, h, why))
        {
          return NO;
        }
      if (viaList)
        {
          [c.app setViewType: WTPViewTypeList ofWindow: w];
          [c waitUntilIdle: 20.0];
          [c.app setViewType: WTPViewTypeIcon ofWindow: w];
          if (!Resize(c, w, width, h, why))
            {
              return NO;
            }
        }
    }
  return YES;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: scroller threshold")
    NSString *root, *why = @"";
    NSArray *views = [NSArray arrayWithObjects: WTPViewTypeIcon, WTPViewTypeList,
                                                WTPViewTypeColumn, nil];
    NSNumber *w;
    NSUInteger v;
    int i;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"threshold");
    for (i = 0; i < ST_PICTURES; i++)
      {
        NSString *name = [NSString stringWithFormat: @"Screenshot 2026-12-24 at 10.%02d.17.png", i];

        [Picture(400 + 8 * i, 250 + 5 * i, i) writeToFile: [root stringByAppendingPathComponent: name]
                                                atomically: NO];
      }

    /* The smallest icons with the names below, many to a row, so a window
     * can show all of them in one row less than the height of the screen. */
    seedStore(root);

    /* Opened at the size a new window gets, while the thumbnails load. */
    w = ST_SPATIAL ? VOpenSpatial(client, root) : VOpen(client, root, YES);
    PASS(w != nil && [client waitUntilIdle: 30.0] && [client.app wtpVersion] == WTPProtocolVersion,
         "S-VIEW-382 a folder of %d pictures opens in a new window and the application settles",
         ST_PICTURES)
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 30.0];
    {
      CGFloat width, edge = 0, threshold = 0, x;
      NSMutableString *seen = [NSMutableString string];
      BOOL found, hopeful;
      int before = 0, n;
      BOOL ok = YES;

      /* The widths that add a column with the scroller shown, narrowest
       * first.  Just below such a width the scroller costs that column: the
       * icons fit in one row less without the scroller than with it.  The
       * first of them where the window can grow tall enough to show the
       * icons in the narrower rows without the scroller is taken, and the
       * window is crossed there between too short and tall enough. */
      for (width = 360; width <= 780 && ok && threshold == 0; width += 20)
        {
          ok = Resize(client, w, width, 300, &why);
          n = Columns(client, w);
          [seen appendFormat: @" %d", n];
          if (ok && before > 0 && n > before)
            {
              CGFloat lo = width - 20, hi = width;

              while (ok && hi - lo > 1)
                {
                  CGFloat mid = floor((lo + hi) / 2);

                  ok = Resize(client, w, mid, 300, &why);
                  if (Columns(client, w) > before)
                    {
                      hi = mid;
                    }
                  else
                    {
                      lo = mid;
                    }
                }
              edge = hi;
              if (ok)
                {
                  threshold = Threshold(client, w, edge - 24, 160, 580, &why);
                }
              ok = ok && Resize(client, w, width, 300, &why);
            }
          before = n;
        }
      found = ok && edge > 0 && threshold > 0;
      /* The old application keeps its icons where they are when the window
       * is resized, so it has no such width; there these checks are dashed. */
      hopeful = testHopeful;
      testHopeful = hopeful || (ok && edge == 0 && WTPTargetIsOldApp());
      PASS(found, "S-VIEW-382 a width where the icons take another column, and the height "
           "where the vertical scroller goes there, are found (%.0f x %.0f; columns%s; %s)",
           edge, threshold, [seen UTF8String], ok ? "ok" : [why UTF8String])
      for (x = edge - 20; found && ok && x <= edge + 1; x += 1)
        {
          ok = Cross(client, w, x, threshold, YES, &why);
        }
      PASS(found && ok, "S-VIEW-382 icon view: windows from %.0f to %.0f wide, resized across "
           "the scroller's threshold one pixel at a time and shown as a list in between, settle "
           "at every size (%s)", edge - 20, edge + 1, ok ? "ok" : [why UTF8String])
      testHopeful = hopeful;
    }

    /* The list and the columns, across the height where their scroller goes. */
    for (v = 1; v < [views count] && w != nil; v++)
      {
        NSString *view = [views objectAtIndex: v];
        CGFloat threshold;
        BOOL ok;

        [client.app setViewType: view ofWindow: w];
        [client waitUntilIdle: 30.0];
        threshold = Threshold(client, w, 520, 160, 580, &why);
        ok = threshold == 0 ? [client.app wtpVersion] == WTPProtocolVersion
                            : Cross(client, w, 520, threshold, NO, &why);
        PASS(ok, "S-VIEW-382 %s view: the window is resized across the scroller's threshold "
             "one pixel at a time and settles at every height (%s)",
             [view UTF8String], ok ? "ok" : [why UTF8String])
      }
    PASS([client.app wtpVersion] == WTPProtocolVersion && [client waitUntilIdle: 20.0],
         "S-VIEW-382 the application is alive after the sweep")

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: scroller threshold")

  [pool release];
  return 0;
}
