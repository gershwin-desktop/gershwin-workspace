/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An icon cached for a folder or a package is drawn at a larger size from
 * the image it came from, not blown up from a small copy: a 128 pixel icon
 * shown at 128 keeps every pixel. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNodeRep.h"

static const int Side = 128;

/* Black and white pixels by turns: any resampling turns them grey. */
static NSImage *
checkerboard(void)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
    initWithBitmapDataPlanes: NULL pixelsWide: Side pixelsHigh: Side
               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
              colorSpaceName: NSCalibratedRGBColorSpace
                 bytesPerRow: 0 bitsPerPixel: 32];
  unsigned char *p = [rep bitmapData];
  NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(Side, Side)];
  int x, y;

  for (y = 0; y < Side; y++)
    {
      for (x = 0; x < Side; x++)
        {
          unsigned char *px = p + (y * Side + x) * 4;

          px[0] = px[1] = px[2] = ((x + y) % 2) ? 255 : 0;
          px[3] = 255;
        }
    }
  [img addRepresentation: rep];
  [rep release];
  return [img autorelease];
}

/* The share of pixels that are still pure black or white. */
static double
crispShare(NSImage *icon)
{
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: [icon TIFFRepresentation]];
  NSInteger w = [rep pixelsWide], h = [rep pixelsHigh], x, y, crisp = 0;

  for (y = 0; y < h; y++)
    {
      for (x = 0; x < w; x++)
        {
          NSUInteger px[4];

          [rep getPixel: px atX: x y: y];
          if (px[0] == 0 || px[0] == 255)
            {
              crisp++;
            }
        }
    }
  return (w * h) ? (double)crisp / (w * h) : 0;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNodeRep *rep;
  NSImage *large;
  NSImage *small;

  [NSApplication sharedApplication];
  rep = [FSNodeRep sharedInstance];

  large = [rep cachedIconOfSize: Side forKey: @"/t_FSNIconCacheSharp" addBaseIcon: checkerboard()];
  PASS(crispShare(large) > 0.95, "a %d pixel icon shown at %d keeps its pixels (%.0f%% crisp)",
       Side, Side, crispShare(large) * 100);

  large = [rep cachedIconOfSize: Side forKey: @"/t_FSNIconCacheSharp"];
  PASS(crispShare(large) > 0.95, "and so does the same icon asked for again from the cache");

  small = [rep cachedIconOfSize: 48 forKey: @"/t_FSNIconCacheSharp"];
  PASS(small != nil && [small size].width == 48, "the cache still gives the icon at 48 points");

  [arp release];
  return 0;
}
