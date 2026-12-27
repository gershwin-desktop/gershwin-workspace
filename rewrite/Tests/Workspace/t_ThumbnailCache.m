/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-653: the thumbnails kept are bounded, and none holds an X window.
 * GNUstep keeps an image it draws, or draws into, in an unmapped X window
 * for as long as the image lives (an NSCachedImageRep), so a session that
 * kept every thumbnail it showed kept two X windows for each.  The squares
 * draw exactly as the ones drawn into such a window did. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWImageDrawing.h"
#import "GWThumbnails.h"
#import "Testing.h"

@interface GWThumbnails (Test)
+ (instancetype)shared;
- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size;
- (NSString *)keyOfItem:(GWItem *)item;
- (NSImage *)squareOf:(NSImage *)picture size:(CGFloat)size;
- (NSImage *)imageWithRep:(NSBitmapImageRep *)rep;
- (void)deliver:(NSArray *)results;
@end

/* A picture of w by h pixels with colour and alpha changing across it, so
 * any difference in scaling or blending shows. */
static NSBitmapImageRep *Gradient(NSInteger w, NSInteger h)
{
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:w
                                               pixelsHigh:h
                                            bitsPerSample:8
                                          samplesPerPixel:4
                                                 hasAlpha:YES
                                                 isPlanar:NO
                                           colorSpaceName:NSCalibratedRGBColorSpace
                                             bitmapFormat:NSAlphaNonpremultipliedBitmapFormat
                                              bytesPerRow:w * 4
                                             bitsPerPixel:32] autorelease];
  unsigned char *p = [rep bitmapData];
  for (NSInteger y = 0; y < h; y++) {
    for (NSInteger x = 0; x < w; x++) {
      unsigned char *q = p + (y * w + x) * 4;
      q[0] = (unsigned char)(x * 255 / w);
      q[1] = (unsigned char)(y * 255 / h);
      q[2] = (unsigned char)((x * 7 + y * 13) & 0xFF);
      q[3] = (unsigned char)(64 + (x + y) * 191 / (w + h));
    }
  }
  return rep;
}

/* The square as it was made before: drawn into an image's own window. */
static NSImage *WindowSquare(NSImage *picture, CGFloat size)
{
  NSSize own = [picture size];
  CGFloat scale = MIN(size / own.width, size / own.height);
  NSSize fitted = NSMakeSize(own.width * scale, own.height * scale);
  NSImage *square = [[[NSImage alloc] initWithSize:NSMakeSize(size, size)] autorelease];
  [square lockFocus];
  GWDrawImageUpright(picture,
                     NSMakeRect((size - fitted.width) / 2, (size - fitted.height) / 2, fitted.width,
                                fitted.height),
                     1.0);
  [square unlockFocus];
  return square;
}

/* The pixels of image drawn over a grey ground at fraction, as a view
 * draws an icon (dimmed at 0.4). */
static NSData *Shown(NSImage *image, CGFloat fraction)
{
  NSSize size = [image size];
  NSBitmapImageRep *rep = GWBitmapByDrawing(NSMakeSize(size.width + 4, size.height + 4), ^{
    [[NSColor colorWithCalibratedWhite:0.7 alpha:1] set];
    NSRectFill(NSMakeRect(0, 0, size.width + 4, size.height + 4));
    GWDrawImageUpright(image, NSMakeRect(2, 2, size.width, size.height), fraction);
  });
  return [NSData dataWithBytes:[rep bitmapData] length:[rep bytesPerRow] * [rep pixelsHigh]];
}

/* Whether image keeps an X window: a representation cached in one. */
static BOOL HoldsWindow(NSImage *image)
{
  for (NSImageRep *rep in [image representations]) {
    if ([rep isKindOfClass:[NSCachedImageRep class]]) {
      return YES;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-PLAT-653 the thumbnails kept are bounded and hold no X windows")
  if (!StartApplicationServer()) {
    return 1;
  }
  GWThumbnails *thumbnails = [GWThumbnails shared];

  NSImage *picture = [thumbnails imageWithRep:Gradient(150, 97)];
  NSImage *before = WindowSquare([thumbnails imageWithRep:Gradient(150, 97)], 64);
  NSImage *square = [thumbnails squareOf:picture size:64];
  NSImage *empty = [[[NSImage alloc] initWithSize:NSMakeSize(64, 64)] autorelease];
  PASS(![Shown(square, 1.0) isEqual:Shown(empty, 1.0)], "the square shows its picture")
  PASS([Shown(square, 1.0) isEqual:Shown(before, 1.0)] &&
           [Shown(square, 0.4) isEqual:Shown(before, 0.4)],
       "a square draws exactly as one drawn in a window did, plain and dimmed")
  PASS(!HoldsWindow(square) && !HoldsWindow(picture),
       "neither the square nor its picture keeps an X window once drawn")

  /* Every picture kept for an item (label dots, custom, classic and link icons) is made by the
   * same helper: a picture with a stroked dot, as a label dot is drawn. */
  void (^draw)(void) = ^{
    GWDrawImageUpright(picture, NSMakeRect(0, 0, 48, 48), 1.0);
    NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(36.5, 2.5, 9, 9)];
    [[NSColor redColor] set];
    [dot fill];
    [[NSColor blackColor] set];
    [dot stroke];
  };
  NSImage *drawn = GWImageByDrawing(NSMakeSize(48, 48), draw);
  NSImage *windowed = [[[NSImage alloc] initWithSize:NSMakeSize(48, 48)] autorelease];
  [windowed lockFocus];
  draw();
  [windowed unlockFocus];
  PASS([Shown(drawn, 1.0) isEqual:Shown(windowed, 1.0)] &&
           [Shown(drawn, 0.4) isEqual:Shown(windowed, 0.4)] && !HoldsWindow(drawn),
       "a picture made by drawing draws as one drawn in a window did, and keeps no X window")

  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwthumbcache-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSImage *small = [thumbnails imageWithRep:Gradient(8, 6)];
  const int shown = 1500;
  BOOL all = YES;
  for (int i = 0; i < shown; i++) {
    NSString *path =
        [root stringByAppendingPathComponent:[NSString stringWithFormat:@"p%d.png", i]];
    [[NSData data] writeToFile:path atomically:NO];
    GWItem *item = [GWItem itemAtPath:path];
    [thumbnails deliver:@[ @[ [thumbnails keyOfItem:item], small ] ]];
    all = all && [thumbnails imageForItem:item size:32] != nil;
  }
  PASS(all, "every picture delivered is shown")
  NSUInteger pictures = [[thumbnails valueForKey:@"_pictures"] count];
  NSUInteger squares = [[thumbnails valueForKey:@"_squares"] count];
  PASS(pictures > 0 && pictures <= 1024 && squares > 0 && squares <= 1024,
       "after %d pictures shown, at most 1024 pictures and squares are kept (%lu, %lu)", shown,
       (unsigned long)pictures, (unsigned long)squares)
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-PLAT-653 the thumbnails kept are bounded and hold no X windows")
  [pool drain];
  return 0;
}
