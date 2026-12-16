/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's own icon (S-DOCK-011, T-039): a dark face with a
 * light sign on it, transparent outside its rounded square. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWAppIcon.m"
#import "Testing.h"

static CGFloat Brightness(NSBitmapImageRep *rep, NSInteger x, NSInteger y, CGFloat *alpha)
{
  NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  *alpha = [c alphaComponent];
  return ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DOCK-011 the application icon")
  /* Drawing needs the application, and so a display: a private one. */
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSImage *icon = GWWorkspaceIcon(128);
  NSBitmapImageRep *rep = [[icon representations] firstObject];
  PASS([rep isKindOfClass:[NSBitmapImageRep class]] && [rep pixelsWide] == 128,
       "the icon is a bitmap of the size asked for");
  CGFloat alpha = 0;
  Brightness(rep, 1, 1, &alpha);
  PASS(alpha < 0.05, "outside the rounded square it is transparent");
  CGFloat face = Brightness(rep, 24, 64, &alpha);
  PASS(alpha > 0.95 && face < 0.4, "the face is dark and opaque");
  NSUInteger light = 0;
  for (NSInteger y = 40; y < 88; y++) {
    for (NSInteger x = 40; x < 88; x++) {
      if (Brightness(rep, x, y, &alpha) > 0.8) {
        light++;
      }
    }
  }
  NSLog(@"face %.2f, %lu light pixels in the middle", face, (unsigned long)light);
  PASS(light > 150, "the sign is drawn light in the middle");
  END_SET("S-DOCK-011 the application icon")

  [pool release];
  return 0;
}
