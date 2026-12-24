/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where the desktop picture goes on a monitor for each stored style
 * (S-DESK-027), and what the rendering of a monitor holds. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWDesktopBackground.m"
#import "Testing.h"

/* A picture of w x h points filled with one colour, with a top-left
 * quarter in another, drawn at scale pixels per point. */
static NSImage *Picture(CGFloat w, CGFloat h, CGFloat scale, NSColor *fill, NSColor *corner)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:(NSInteger)(w * scale)
                                                                  pixelsHigh:(NSInteger)(h * scale)
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
      BOOL inCorner = x < [rep pixelsWide] / 2 && y < [rep pixelsHigh] / 2;
      [rep setColor:inCorner ? corner : fill atX:x y:y];
    }
  }
  [rep setSize:NSMakeSize(w, h)];
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
  [image addRepresentation:rep];
  [rep release];
  return [image autorelease];
}

/* The colour of the rendering at x, y points from its top left. */
static NSColor *ColorAt(NSImage *rendering, CGFloat x, CGFloat y)
{
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[rendering TIFFRepresentation]];
  CGFloat scale = [rep pixelsWide] / [rendering size].width;
  return [[rep colorAtX:(NSInteger)(x * scale)
                      y:(NSInteger)(y * scale)] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
}

static BOOL IsRed(NSColor *c)
{
  return [c redComponent] > 0.8 && [c greenComponent] < 0.2 && [c blueComponent] < 0.2;
}

static BOOL IsGreen(NSColor *c)
{
  return [c greenComponent] > 0.8 && [c redComponent] < 0.2 && [c blueComponent] < 0.2;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect monitor = NSMakeRect(0, 0, 1000, 600);

  START_SET("S-DESK-027 the stored style codes")
  PASS(GWBackgroundCenter == 0 && GWBackgroundFit == 1 && GWBackgroundTile == 2 &&
           GWBackgroundScale == 3,
       "0 center, 1 fit, 2 tile, 3 scale: stored values never change");
  END_SET("S-DESK-027 the stored style codes")

  START_SET("S-DESK-027 where the picture goes")
  NSSize small = NSMakeSize(200, 100);
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundCenter),
                    NSMakeRect(400, 250, 200, 100)),
       "center draws the picture at its own size in the middle");
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundFit), monitor),
       "fit stretches it over the whole monitor");
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundTile),
                    NSMakeRect(0, 500, 200, 100)),
       "tile starts at the top left");
  NSRect scaled = GWBackgroundPictureRect(NSMakeSize(400, 100), monitor, GWBackgroundScale);
  PASS(NSEqualRects(scaled, NSMakeRect(0, 175, 1000, 250)),
       "scale makes it as large as fits with its aspect kept and centers it");
  NSRect tall = GWBackgroundPictureRect(NSMakeSize(100, 400), monitor, GWBackgroundScale);
  PASS(NSEqualRects(tall, NSMakeRect(425, 0, 150, 600)), "a tall picture is limited by the height");
  PASS(NSEqualRects(GWBackgroundPictureRect(NSMakeSize(1000, 600), monitor, GWBackgroundTile),
                    NSMakeRect(0, 0, 1000, 600)),
       "a picture as large as the monitor fills it");
  PASS(NSEqualRects(GWBackgroundPictureRect(NSMakeSize(2000, 1200), monitor, GWBackgroundTile),
                    NSMakeRect(0, -600, 2000, 1200)),
       "a larger picture is tiled too: its top left shows, not its middle");
  PASS(GWBackgroundPictureRect(small, monitor, GWBackgroundTile).origin.y > 0,
       "a picture smaller in one direction still tiles");
  PASS(NSIsEmptyRect(GWBackgroundPictureRect(NSZeroSize, monitor, GWBackgroundCenter)),
       "no picture size, no rectangle");
  END_SET("S-DESK-027 where the picture goes")

  START_SET("S-DESK-027 S-DESK-028 a tiled picture repeats over the whole monitor")
  if (!StartApplicationServer()) {
    SKIP("no private X server")
  }
  NSColor *red = [NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1];
  NSColor *green = [NSColor colorWithDeviceRed:0 green:1 blue:0 alpha:1];
  NSColor *black = [NSColor blackColor];
  NSSize screen = NSMakeSize(100, 60);
  for (int scale = 1; scale <= 2; scale++) {
    /* The picture keeps its size in points whatever its pixels (S-DESK-028). */
    NSImage *tile = Picture(20, 20, scale, red, green);
    NSImage *tiled =
        GWBackgroundRendering(tile, NSMakeSize(20, 20), black, screen, GWBackgroundTile);
    BOOL repeats = YES;
    for (CGFloat y = 0; y < screen.height; y += 20) {
      for (CGFloat x = 0; x < screen.width; x += 20) {
        repeats = repeats && IsGreen(ColorAt(tiled, x + 5, y + 5)) &&
                  IsRed(ColorAt(tiled, x + 15, y + 15));
      }
    }
    PASS(repeats, "every tile from the top left shows the picture, corner up (%d pixels a point)",
         scale);
  }
  NSImage *large = Picture(400, 240, 1, red, green);
  NSImage *top =
      GWBackgroundRendering(large, NSMakeSize(400, 240), black, screen, GWBackgroundTile);
  PASS(IsGreen(ColorAt(top, 5, 5)) && IsGreen(ColorAt(top, 95, 55)),
       "a picture larger than the monitor shows its top left corner");
  NSImage *centered =
      GWBackgroundRendering(large, NSMakeSize(400, 240), black, screen, GWBackgroundCenter);
  PASS(IsRed(ColorAt(centered, 95, 55)), "where center shows its middle");
  END_SET("S-DESK-027 S-DESK-028 a tiled picture repeats over the whole monitor")

  [pool release];
  return 0;
}
