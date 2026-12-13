/* t_FSNIconRepForSide.m - an icon is drawn at a size from the page of its
 * file with the pixels for that size, not scaled up from its smallest one.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "../../FSNode/FSNIconRepForSide.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* A page of side pixels shown at 48 points, as in a theme icon file. */
static NSBitmapImageRep *page(NSInteger side)
{
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:side
                                              pixelsHigh:side
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:0
                                            bitsPerPixel:0];
  [rep setSize:NSMakeSize(48, 48)];
  return AUTORELEASE(rep);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSBitmapImageRep *small = page(48);
  NSBitmapImageRep *medium = page(128);
  NSBitmapImageRep *large = page(256);
  NSArray *pages = [NSArray arrayWithObjects:small, large, medium, nil];

  PASS(FSNIconRepForSide(pages, 48) == small, "48 points use the 48 pixel page");
  PASS(FSNIconRepForSide(pages, 32) == small,
       "smaller sizes use the smallest page that covers them");
  PASS(FSNIconRepForSide(pages, 64) == medium, "64 points use the 128 pixel page");
  PASS(FSNIconRepForSide(pages, 128) == medium, "128 points use the 128 pixel page");
  PASS(FSNIconRepForSide(pages, 200) == large, "200 points use the 256 pixel page");
  PASS(FSNIconRepForSide(pages, 512) == large, "a size above every page uses the largest");
  PASS(FSNIconRepForSide([NSArray arrayWithObject:small], 256) == small,
       "an icon with one page uses it at any size");
  PASS(FSNIconRepForSide([NSArray array], 48) == nil, "an icon without pages has none to use");

  [arp release];
  return 0;
}
