/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-A-0303: a thumbnail fits its box keeping the aspect ratio and never
 * scales up. */

#import "GWThumbnails.h"
#import "Testing.h"

/* A solid PNG of the given size, made the way the thumbnails are. */
static NSString *WritePicture(NSString *folder, NSString *name, NSInteger width, NSInteger height)
{
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:width
                                              pixelsHigh:height
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:width * 4
                                            bitsPerPixel:32];
  memset([rep bitmapData], 0x80, (size_t)(width * height * 4));
  NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
  [rep release];
  NSString *path = [folder stringByAppendingPathComponent:name];
  [png writeToFile:path atomically:NO];
  return path;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0303 a thumbnail never scales up")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwthumb-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSBitmapImageRep *small =
      [GWThumbnails reducedImageOfPath:WritePicture(root, @"small.png", 40, 20) pixels:512];
  PASS(small != nil && [small pixelsWide] == 40 && [small pixelsHigh] == 20,
       "a picture smaller than the box keeps its size")
  NSBitmapImageRep *wide =
      [GWThumbnails reducedImageOfPath:WritePicture(root, @"wide.png", 400, 200) pixels:100];
  PASS(wide != nil && [wide pixelsWide] == 100 && [wide pixelsHigh] == 50,
       "a wide picture is reduced to the box width with its aspect ratio")
  NSBitmapImageRep *tall =
      [GWThumbnails reducedImageOfPath:WritePicture(root, @"tall.png", 200, 400) pixels:100];
  PASS(tall != nil && [tall pixelsWide] == 50 && [tall pixelsHigh] == 100,
       "a tall picture is reduced to the box height with its aspect ratio")
  NSBitmapImageRep *exact = [GWThumbnails reducedImageOfPath:WritePicture(root, @"sq.png", 64, 64)
                                                      pixels:64];
  PASS(exact != nil && [exact pixelsWide] == 64 && [exact pixelsHigh] == 64,
       "a picture that fits exactly is left as it is")
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("Q-A-0303 a thumbnail never scales up")

  [pool release];
  return 0;
}
