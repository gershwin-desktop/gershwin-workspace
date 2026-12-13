/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* The drag picture that a compositor blends is drawn at the window's own
 * pixel density: FSNDeviceImage draws at scale device pixels per point and
 * keeps every pixel's alpha.  A picture drawn in points and blown up to the
 * window's pixels repeats rows and columns, so round edges come out as
 * uneven stairs - which showed once the shape mask no longer hid them. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNFunctions.h"

/* Off the pixel grid, so no two rows are alike because the disc is
 * symmetric. */
static void drawDisc(void *info)
{
  [[NSColor colorWithDeviceRed: 0.2 green: 0.4 blue: 0.9 alpha: 1.0] set];
  [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(2, 2.3, 36, 36)] fill];
}

static NSBitmapImageRep *bitmapOf(NSImage *image)
{
  NSImageRep *rep = [[image representations] lastObject];

  return [rep isKindOfClass: [NSBitmapImageRep class]] ? (NSBitmapImageRep *)rep : nil;
}

/* Rows that repeat the row above them exactly, among rows the disc covers. */
static NSInteger repeatedRows(NSBitmapImageRep *bitmap)
{
  NSInteger w = [bitmap pixelsWide];
  NSInteger h = [bitmap pixelsHigh];
  NSInteger bpr = [bitmap bytesPerRow];
  unsigned char *data = [bitmap bitmapData];
  NSInteger y, repeats = 0;

  for (y = 1; y < h; y++)
    {
      unsigned char *row = data + y * bpr;
      NSInteger x;
      BOOL covered = NO;

      for (x = 0; x < w; x++)
        {
          if (row[x * 4 + 3] != 0)
            covered = YES;
        }
      if (covered && memcmp(row, row - bpr, w * 4) == 0)
        repeats++;
    }
  return repeats;
}

/* Pixels the disc's edge covers only partly. */
static NSInteger softPixels(NSBitmapImageRep *bitmap)
{
  NSInteger x, y, soft = 0;

  for (y = 0; y < [bitmap pixelsHigh]; y++)
    {
      for (x = 0; x < [bitmap pixelsWide]; x++)
        {
          CGFloat a = [[bitmap colorAtX: x y: y] alphaComponent];

          if (a > 0.02 && a < 0.98)
            soft++;
        }
    }
  return soft;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSImage *image;
  NSBitmapImageRep *bitmap;

  START_SET("FSNDeviceImage")

  NS_DURING
    [NSApplication sharedApplication];
  NS_HANDLER
    SKIP("needs a display")
  NS_ENDHANDLER

  image = FSNDeviceImage(NSMakeSize(40, 40), 1.25, drawDisc, NULL);
  bitmap = bitmapOf(image);
  PASS(NSEqualSizes([image size], NSMakeSize(40, 40)),
       "the picture keeps its size in points");
  PASS(bitmap != nil && [bitmap pixelsWide] == 50 && [bitmap pixelsHigh] == 50,
       "it is a bitmap with the window's pixels at scale 1.25");
  PASS(softPixels(bitmap) > 20, "the round edge stays partly transparent");
  PASS(repeatedRows(bitmap) == 0,
       "no row is a copy of the one above: drawn at 1.25, not blown up (%ld repeated)",
       (long)repeatedRows(bitmap));

  END_SET("FSNDeviceImage")

  [pool release];
  return 0;
}
