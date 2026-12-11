/* t_GWDesktopBackImageBitmap.m - the desktop picture's bitmap is handed to
 * the backend without format flags it would convert pixel by pixel.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "../../Workspace/Desktop/GWDesktopBackImageBitmap.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSBitmapImageRep *bitmap(BOOL alpha, NSBitmapFormat format)
{
  NSInteger spp = alpha ? 4 : 3;
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:3
                                              pixelsHigh:2
                                           bitsPerSample:8
                                         samplesPerPixel:spp
                                                hasAlpha:alpha
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                            bitmapFormat:format
                                             bytesPerRow:0
                                            bitsPerPixel:0];
  unsigned char *data = [rep bitmapData];

  for (NSInteger i = 0; i < [rep bytesPerRow] * 2; i++) {
    data[i] = (unsigned char)(i * 7);
  }
  [rep setSize:NSMakeSize(6, 4)];
  return AUTORELEASE(rep);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  {
    /* What the PNG reader returns for a picture without alpha. */
    NSBitmapImageRep *read = bitmap(NO, NSAlphaNonpremultipliedBitmapFormat);
    NSBitmapImageRep *plain = GWDesktopPlainBitmap(read);

    PASS([plain bitmapFormat] == 0, "a bitmap without alpha loses the alpha flag");
    PASS(memcmp([plain bitmapData], [read bitmapData], [read bytesPerRow] * 2) == 0 &&
             [plain pixelsWide] == 3 && [plain pixelsHigh] == 2 && [plain samplesPerPixel] == 3 &&
             ![plain hasAlpha] && [[plain colorSpaceName] isEqual:NSCalibratedRGBColorSpace],
         "its pixels are the same");
    PASS(NSEqualSizes([plain size], NSMakeSize(6, 4)), "its size in points is the same");
  }

  {
    NSBitmapImageRep *alpha = bitmap(YES, NSAlphaNonpremultipliedBitmapFormat);
    NSBitmapImageRep *flagless = bitmap(NO, 0);

    PASS(GWDesktopPlainBitmap(alpha) == alpha,
         "a bitmap whose alpha is not premultiplied is kept as it is");
    PASS(GWDesktopPlainBitmap(flagless) == flagless, "a bitmap without flags is kept as it is");
  }

  [arp release];
  return 0;
}
