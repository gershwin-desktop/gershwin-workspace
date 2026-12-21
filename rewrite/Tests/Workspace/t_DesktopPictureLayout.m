/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop picture reaches the drawing back end in the layout it takes
 * as it is (Q-B-0200, S-DESK-028): a decoded photo has no alpha, and the
 * image reader's non-premultiplied flag would make the back end convert
 * every draw. */

#include "GWDesktopBackground.m"
#import "Testing.h"

static NSBitmapImageRep *Rep(NSImage *image)
{
  return [[image representations] firstObject];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0200 a photo without alpha is made drawable")
  NSBitmapImageRep *photo =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:3
                                               pixelsHigh:2
                                            bitsPerSample:8
                                          samplesPerPixel:3
                                                 hasAlpha:NO
                                                 isPlanar:NO
                                           colorSpaceName:NSDeviceRGBColorSpace
                                              bytesPerRow:0
                                             bitsPerPixel:0] autorelease];
  unsigned char *source = [photo bitmapData];
  for (NSInteger y = 0; y < 2; y++) {
    for (NSInteger x = 0; x < 3; x++) {
      unsigned char *p = source + y * [photo bytesPerRow] + x * 3;
      p[0] = (unsigned char)(10 + x);
      p[1] = (unsigned char)(20 + y);
      p[2] = (unsigned char)(30 + x + y);
    }
  }
  NSImage *picture = [[[NSImage alloc] initWithSize:NSMakeSize(3, 2)] autorelease];
  [picture addRepresentation:photo];
  NSImage *drawable = GWDrawablePicture(picture);
  NSBitmapImageRep *rep = Rep(drawable);
  PASS([[drawable representations] count] == 1 && rep != nil, "one bitmap comes back");
  PASS([rep samplesPerPixel] == 4 && [rep hasAlpha] && [rep bitsPerSample] == 8 && ![rep isPlanar],
       "8-bit RGBA, meshed: the layout the back end takes as it is");
  PASS(([rep bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat) == 0,
       "the non-premultiplied flag is not set, so nothing is converted per draw");
  PASS([rep pixelsWide] == 3 && [rep pixelsHigh] == 2, "the pixel size is kept");
  BOOL same = YES;
  BOOL opaque = YES;
  const unsigned char *target = [rep bitmapData];
  for (NSInteger y = 0; y < 2; y++) {
    for (NSInteger x = 0; x < 3; x++) {
      const unsigned char *p = target + y * [rep bytesPerRow] + x * 4;
      same = same && p[0] == 10 + x && p[1] == 20 + y && p[2] == 30 + x + y;
      opaque = opaque && p[3] == 255;
    }
  }
  PASS(same, "the colours are kept");
  PASS(opaque, "every pixel is fully opaque");
  END_SET("Q-B-0200 a photo without alpha is made drawable")

  START_SET("Q-B-0200 other layouts are drawn as they come")
  PASS(GWDrawablePicture(nil) == nil, "no picture stays none");
  NSBitmapImageRep *withAlpha =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:2
                                               pixelsHigh:2
                                            bitsPerSample:8
                                          samplesPerPixel:4
                                                 hasAlpha:YES
                                                 isPlanar:NO
                                           colorSpaceName:NSDeviceRGBColorSpace
                                              bytesPerRow:0
                                             bitsPerPixel:0] autorelease];
  NSImage *translucent = [[[NSImage alloc] initWithSize:NSMakeSize(2, 2)] autorelease];
  [translucent addRepresentation:withAlpha];
  PASS(GWDrawablePicture(translucent) == translucent, "a picture that has alpha is left alone");
  END_SET("Q-B-0200 other layouts are drawn as they come")

  [pool release];
  return 0;
}
