/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's own icon (S-DOCK-011, T-039): the bundle's Workspace
 * picture, redrawn as a square bitmap of the size asked for. */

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

  NSImage *picture =
      [[NSImage alloc] initWithContentsOfFile:@"../../Workspace/Resources/Workspace.png"];
  PASS(picture != nil, "the bundle carries the Workspace picture");
  NSImage *icon = GWWorkspaceIconFromImage(picture, 128);
  NSBitmapImageRep *rep = [[icon representations] firstObject];
  PASS([rep isKindOfClass:[NSBitmapImageRep class]] && [rep pixelsWide] == 128 &&
           [rep pixelsHigh] == 128,
       "the icon is a bitmap of the size asked for");
  NSBitmapImageRep *source = [[NSBitmapImageRep alloc]
      initWithData:[NSData dataWithContentsOfFile:@"../../Workspace/Resources/Workspace.png"]];
  NSInteger scale = [source pixelsWide] / 128;
  NSUInteger close = 0;
  NSUInteger samples = 0;
  for (NSInteger y = 8; y < 128; y += 16) {
    for (NSInteger x = 8; x < 128; x += 16) {
      CGFloat a1 = 0;
      CGFloat a2 = 0;
      CGFloat b1 = Brightness(rep, x, y, &a1);
      CGFloat b2 =
          Brightness(source, x * [source pixelsWide] / 128, y * [source pixelsHigh] / 128, &a2);
      samples++;
      if (fabs(a1 - a2) < 0.2 && (a2 < 0.2 || fabs(b1 - b2) < 0.2)) {
        close++;
      }
    }
  }
  NSLog(@"%lu of %lu samples match the picture (scale %ld)", (unsigned long)close,
        (unsigned long)samples, (long)scale);
  PASS(close >= samples * 9 / 10, "the icon shows the picture, transparency included");
  END_SET("S-DOCK-011 the application icon")

  [pool release];
  return 0;
}
