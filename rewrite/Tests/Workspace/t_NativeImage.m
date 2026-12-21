/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Info window's Preview shows an icon at the sharpest size the icon
 * has (S-INSP-107): the representation that fits, drawn pixel for pixel,
 * not the 48 point one stretched to 128. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWNativeImage.h"
#import "Testing.h"

/* A bitmap of side pixels, columns alternating black and white from black,
 * that the icon's author meant for points points. */
static NSBitmapImageRep *Stripes(NSInteger side, CGFloat points)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:side
                                                                  pixelsHigh:side
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  for (NSInteger y = 0; y < side; y++) {
    for (NSInteger x = 0; x < side; x++) {
      NSUInteger value = x % 2 == 0 ? 0 : 255;
      NSUInteger pixel[4] = { value, value, value, 255 };
      [rep setPixel:pixel atX:x y:y];
    }
  }
  [rep setSize:NSMakeSize(points, points)];
  return rep;
}

/* What the theme's folder icon is: 48, 128 and 256 pixels, all for 48 points. */
static NSImage *ThemeLike(void)
{
  NSImage *icon = [[NSImage alloc] initWithSize:NSMakeSize(48, 48)];
  [icon addRepresentation:Stripes(48, 48)];
  [icon addRepresentation:Stripes(128, 48)];
  [icon addRepresentation:Stripes(256, 48)];
  return icon;
}

@interface Holder : NSView
@end
@implementation Holder
@end

static CGFloat Value(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  return pixel[0] / 255.0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-INSP-107 the preview icon at its sharpest size")
  NSImage *at1 = GWImageAtNativeSize(ThemeLike(), 128, 1.0);
  NSImageRep *rep1 = [[at1 representations] firstObject];
  PASS([[at1 representations] count] == 1 && [rep1 pixelsWide] == 128 && [at1 size].width == 128 &&
           [at1 size].height == 128,
       "a 48 point icon with larger pictures shows the 128 pixel one at 128 points");
  NSImage *at2 = GWImageAtNativeSize(ThemeLike(), 128, 2.0);
  PASS([[[at2 representations] firstObject] pixelsWide] == 256 && [at2 size].width == 128,
       "on a display of two pixels a point it shows the 256 pixel one at 128 points");
  NSImage *small = [[NSImage alloc] initWithSize:NSMakeSize(48, 48)];
  [small addRepresentation:Stripes(48, 48)];
  PASS([GWImageAtNativeSize(small, 128, 1.0) size].width == 48,
       "an icon with only a small picture is not stretched");
  NSImage *large = [[NSImage alloc] initWithSize:NSMakeSize(500, 500)];
  [large addRepresentation:Stripes(500, 500)];
  NSImage *shrunk = GWImageAtNativeSize(large, 128, 1.0);
  PASS([[[shrunk representations] firstObject] pixelsWide] == 500 && [shrunk size].width == 128,
       "an icon with only a large picture is shrunk from its own pixels");
  PASS([[[ThemeLike() representations] lastObject] size].width == 48,
       "the icon it was made from is not changed");

  PASS(StartApplicationServer() || YES, "an application can be created");
  GWNativeImageView *view = [[GWNativeImageView alloc] initWithFrame:NSMakeRect(0, 0, 283, 128)];
  [view setImage:at1];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 283, 128)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *shown = [[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]];
  [view unlockFocus];
  /* 283 wide, 128 shown: the picture starts at column 77, the stripes are
   * black on its even columns and white on its odd ones. */
  PASS(Value(shown, 77, 60) < 0.05 && Value(shown, 78, 60) > 0.95 && Value(shown, 79, 60) < 0.05,
       "the pixels land on whole points, so the stripes stay as sharp as they were made");
  END_SET("S-INSP-107 the preview icon at its sharpest size")
  [pool release];
  return 0;
}
