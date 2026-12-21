/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-A-0301 (S-LOOK-404): a picture is decoded and reduced in pieces, so one
 * with more pixels than a whole bitmap may use still gets a thumbnail. */

#import "GWThumbnails.h"
#import "Testing.h"
#include <png.h>

/* A solid RGBA (or gray) PNG written one row at a time, so the test itself
 * never holds the bitmap. */
static NSString *WritePNG(NSString *folder, NSString *name, png_uint_32 w, png_uint_32 h, BOOL gray,
                          unsigned char value)
{
  NSString *path = [folder stringByAppendingPathComponent:name];
  FILE *fp = fopen([path fileSystemRepresentation], "wb");
  png_structp png = png_create_write_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
  png_infop info = png_create_info_struct(png);
  png_init_io(png, fp);
  png_set_IHDR(png, info, w, h, 8, gray ? PNG_COLOR_TYPE_GRAY : PNG_COLOR_TYPE_RGBA,
               PNG_INTERLACE_NONE, PNG_COMPRESSION_TYPE_DEFAULT, PNG_FILTER_TYPE_DEFAULT);
  png_write_info(png, info);
  png_bytep row = malloc((size_t)w * 4);
  memset(row, value, (size_t)w * 4);
  for (png_uint_32 y = 0; y < h; y++) {
    png_write_row(png, row);
  }
  png_write_end(png, info);
  png_destroy_write_struct(&png, &info);
  free(row);
  fclose(fp);
  return path;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0301 a picture is reduced in pieces")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwpieces-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  /* 48 megapixels: more than a whole bitmap is allowed to take. */
  NSBitmapImageRep *big =
      [GWThumbnails reducedImageOfPath:WritePNG(root, @"big.png", 8000, 6000, NO, 0x80) pixels:100];
  PASS(big != nil && [big pixelsWide] == 100 && [big pixelsHigh] == 75,
       "a picture beyond the whole-bitmap bound is reduced to the box")
  const unsigned char *p = [big bitmapData];
  PASS(big != nil && p[0] == 0x80 && p[3] == 0x80, "its colour and alpha are averaged")
  NSBitmapImageRep *gray =
      [GWThumbnails reducedImageOfPath:WritePNG(root, @"gray.png", 40, 20, YES, 100) pixels:512];
  p = [gray bitmapData];
  PASS(gray != nil && [gray pixelsWide] == 40 && p[0] == 100 && p[1] == 100 && p[2] == 100 &&
           p[3] == 255,
       "a gray picture comes out as opaque RGBA at its own size")
  NSString *bad = [root stringByAppendingPathComponent:@"bad.png"];
  NSMutableData *cut =
      [NSMutableData dataWithContentsOfFile:WritePNG(root, @"cut.png", 400, 400, NO, 7)];
  [cut setLength:[cut length] / 2];
  [cut writeToFile:bad atomically:NO];
  PASS([GWThumbnails reducedImageOfPath:bad pixels:100] == nil, "a cut-off file gives nothing")
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("Q-A-0301 a picture is reduced in pieces")

  [pool drain];
  return 0;
}
