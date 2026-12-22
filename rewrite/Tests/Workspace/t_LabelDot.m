/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The label dot is part of the icon picture (S-VIEW-011, S-CORE-029,
 * Q-A-0234): composited into a plain image, in the label's colour from the
 * shared table, and nothing is drawn for an item without a label. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLabelDot.h"
#import "Testing.h"

static NSBitmapImageRep *Bitmap(NSImage *image)
{
  return [NSBitmapImageRep imageRepWithData:[image TIFFRepresentation]];
}

static NSColor *PixelAt(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  return [rep colorAtX:x y:y];
}

static BOOL Near(NSColor *a, NSColor *b)
{
  NSColor *c = [a colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSColor *d = [b colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return fabs([c redComponent] - [d redComponent]) < 0.03 &&
         fabs([c greenComponent] - [d greenComponent]) < 0.03 &&
         fabs([c blueComponent] - [d blueComponent]) < 0.03;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-VIEW-011 label dot in the icon picture")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSImage *plain = [[[NSImage alloc] initWithSize:NSMakeSize(64, 64)] autorelease];
  [plain lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(0, 0, 64, 64));
  [plain unlockFocus];

  PASS(GWImageWithLabel(plain, GWLabelNone) == plain, "an unlabelled item's picture is unchanged");

  NSImage *marked = GWImageWithLabel(plain, GWLabelRed);
  PASS(marked != plain && NSEqualSizes([marked size], [plain size]),
       "a labelled picture is a new picture of the same size");
  NSBitmapImageRep *rep = Bitmap(marked);
  /* Bitmap rows count from the top: on a 64-point picture the dot covers 52 to 62 at the
   * bottom right. */
  PASS(Near(PixelAt(rep, 57, 57), GWLabelColor(GWLabelRed)),
       "the dot centre has the label colour");
  PASS(Near(PixelAt(rep, 5, 5), [NSColor whiteColor]), "the rest of the picture is untouched");
  PASS(Near(PixelAt(rep, 57, 49), [NSColor whiteColor]) &&
           Near(PixelAt(rep, 57, 63), [NSColor whiteColor]),
       "the dot is 10 points, 2 from the corner");
  NSColor *rim = [PixelAt(rep, 57, 61) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS([rim redComponent] < [GWLabelColor(GWLabelRed) redComponent] - 0.1,
       "the dot has a darker rim");
  PASS(!Near(GWLabelColor(GWLabelGreen), GWLabelColor(GWLabelRed)), "labels differ in colour");

  /* A list row's 16-point icon keeps a dot that can be seen, as the old
   * application draws it: 10 points wide, reaching nearly to the corner. */
  NSImage *small = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
  [small lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(0, 0, 16, 16));
  [small unlockFocus];
  NSBitmapImageRep *row = Bitmap(GWImageWithLabel(small, GWLabelRed));
  PASS(Near(PixelAt(row, 10, 10), GWLabelColor(GWLabelRed)) &&
           Near(PixelAt(row, 8, 10), GWLabelColor(GWLabelRed)) &&
           Near(PixelAt(row, 10, 8), GWLabelColor(GWLabelRed)),
       "on a 16-point icon the dot is 10 points wide");
  PASS(Near(PixelAt(row, 3, 3), [NSColor whiteColor]), "and leaves the top left of the icon");
  END_SET("S-VIEW-011 label dot in the icon picture")

  [pool release];
  return 0;
}
