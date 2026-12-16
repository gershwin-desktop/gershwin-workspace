/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop picture is drawn upright (S-DESK-028, T-039): the desktop's
 * view is flipped, and the rendering of a monitor is a cached image. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWDesktopBackground.m"
#import "Testing.h"

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end

/* A picture whose top half is red and bottom half blue. */
static NSImage *TwoColourPicture(void)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:8
                                                                   pixelsHigh:8
                                                                bitsPerSample:8
                                                              samplesPerPixel:3
                                                                     hasAlpha:NO
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0] autorelease];
  unsigned char *data = [rep bitmapData];
  for (NSInteger y = 0; y < 8; y++) {
    for (NSInteger x = 0; x < 8; x++) {
      unsigned char *p = data + y * [rep bytesPerRow] + x * 3;
      /* Row 0 of a bitmap is its top. */
      p[0] = y < 4 ? 255 : 0;
      p[1] = 0;
      p[2] = y < 4 ? 0 : 255;
    }
  }
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
  [image addRepresentation:rep];
  return image;
}

/* Red of the top and the bottom row of the view, drawn with the rendering
 * of a 40 point monitor filling it. */
static void Measure(NSView *view, CGFloat *top, CGFloat *bottom)
{
  NSImage *picture = GWDrawablePicture(TwoColourPicture());
  NSImage *rendering = GWBackgroundRendering(picture, NSMakeSize(8, 8), [NSColor greenColor],
                                             NSMakeSize(40, 40), GWBackgroundFit);
  [view lockFocus];
  GWDrawBackgroundRendering(rendering, [view bounds]);
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  NSColor *t = [[rep colorAtX:20 y:2] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSColor *b =
      [[rep colorAtX:20 y:[rep pixelsHigh] - 3] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSLog(@"top %@ bottom %@", t, b);
  *top = [t redComponent];
  *bottom = [b redComponent];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DESK-028 the picture is upright")
  /* Drawing needs the application, and so a display: a private one. */
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 40, 40)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  NSView *plain = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)] autorelease];
  FlippedView *flipped = [[[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)] autorelease];
  [[window contentView] addSubview:plain];
  [[window contentView] addSubview:flipped];
  CGFloat top = 0, bottom = 0;
  Measure(flipped, &top, &bottom);
  PASS(top > 0.9 && bottom < 0.1, "in a flipped view the picture's top is at the top");
  Measure(plain, &top, &bottom);
  PASS(top > 0.9 && bottom < 0.1, "in a plain view the picture's top is at the top");
  END_SET("S-DESK-028 the picture is upright")

  [pool release];
  return 0;
}
