/* t_GSIconFamily.m - ObjectTesting coverage for the icns codec.
 *
 * The unit is compiled in-process.  It needs no window server: the codec
 * scales bitmaps by hand, and these tests only hand it bitmaps.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "GSIconFamily.m"

static BOOL roundTrips(const uint8_t *bytes, NSUInteger length)
{
  NSData *packed = [GSIconFamily packedChannel:bytes length:length];
  NSMutableData *out = [NSMutableData dataWithLength:length];
  NSUInteger used = [GSIconFamily unpackChannelInto:[out mutableBytes]
                                              count:length
                                          fromBytes:[packed bytes]
                                             length:[packed length]];

  return used == [packed length] && memcmp([out bytes], bytes, length) == 0;
}

/* A side x side RGBA bitmap: opaque red on the left half, opaque blue on the
 * right, and a fully transparent top row. */
static NSBitmapImageRep *testBitmap(NSInteger side)
{
  NSBitmapImageRep *rep = newRGBABitmap(side);
  uint8_t *px = [rep bitmapData];
  NSInteger x, y;

  for (y = 1; y < side; y++) {
    for (x = 0; x < side; x++) {
      uint8_t *p = px + (y * side + x) * 4;

      p[0] = x < side / 2 ? 255 : 0;
      p[2] = x < side / 2 ? 0 : 255;
      p[3] = 255;
    }
  }
  return [rep autorelease];
}

static NSImage *imageOfBitmap(NSBitmapImageRep *rep)
{
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize([rep pixelsWide], [rep pixelsHigh])];

  [image addRepresentation:rep];
  return [image autorelease];
}

static NSBitmapImageRep *repOfSide(NSImage *image, NSInteger side)
{
  NSEnumerator *e = [[image representations] objectEnumerator];
  NSImageRep *rep;

  while ((rep = [e nextObject]) != nil) {
    if ([rep isKindOfClass:[NSBitmapImageRep class]] && [rep pixelsWide] == side) {
      return (NSBitmapImageRep *)rep;
    }
  }
  return nil;
}

static const uint8_t *pixelAt(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  return [rep bitmapData] + y * [rep bytesPerRow] + x * [rep samplesPerPixel];
}

/* The element types of a family, in order. */
static NSArray *typesOf(NSData *icns)
{
  NSMutableArray *types = [NSMutableArray array];
  const uint8_t *b = [icns bytes];
  NSUInteger at = 8;

  while (at + 8 <= [icns length]) {
    [types addObject:[NSString stringWithFormat:@"%.4s", (const char *)b + at]];
    at += readBE32(b + at + 4);
  }
  return types;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [NSApplication sharedApplication];

  START_SET("run-length code")
  {
    uint8_t buf[600];
    NSUInteger i;

    memset(buf, 7, sizeof(buf));
    PASS(roundTrips(buf, 1), "a single byte");
    PASS(roundTrips(buf, 2), "two equal bytes");
    PASS(roundTrips(buf, 3), "the shortest run");
    PASS(roundTrips(buf, 130), "the longest run");
    PASS(roundTrips(buf, 131), "a run one longer than fits");
    PASS([[GSIconFamily packedChannel:buf length:130] length] == 2,
         "130 equal bytes pack into two bytes");
    for (i = 0; i < sizeof(buf); i++) {
      buf[i] = (uint8_t)(i * 37 + (i >> 3));
    }
    PASS(roundTrips(buf, 128), "128 bytes taken as they are");
    PASS(roundTrips(buf, 129), "129 bytes taken as they are");
    PASS(roundTrips(buf, sizeof(buf)), "a long stretch without runs");
    for (i = 0; i < sizeof(buf); i++) {
      buf[i] = (i % 50 < 20) ? 9 : (uint8_t)i;
    }
    PASS(roundTrips(buf, sizeof(buf)), "runs and plain bytes mixed");
    {
      uint8_t out[8];
      const uint8_t shortRun[2] = { 0x85, 1 };
      const uint8_t cut[2] = { 0x05, 1 };

      PASS([GSIconFamily unpackChannelInto:out count:8 fromBytes:shortRun length:2] == 2,
           "a run of eight");
      PASS([GSIconFamily unpackChannelInto:out count:4 fromBytes:shortRun length:2] == 0,
           "a run past the end is refused");
      PASS([GSIconFamily unpackChannelInto:out count:8 fromBytes:cut length:2] == 0,
           "data that ends early is refused");
    }
  }
  END_SET("run-length code")

  START_SET("writing")
  {
    NSData *icns = [GSIconFamily icnsDataWithImage:imageOfBitmap(testBitmap(64))];
    NSArray *expected = [NSArray arrayWithObjects:@"is32", @"s8mk", @"il32", @"l8mk", @"ih32",
                                                  @"h8mk", @"it32", @"t8mk", @"ic08", @"ic09", nil];
    const uint8_t *b = [icns bytes];

    PASS(icns != nil && memcmp(b, "icns", 4) == 0, "the family is tagged icns");
    PASS(readBE32(b + 4) == [icns length], "the family length is the data length");
    PASS_EQUAL(typesOf(icns), expected, "16, 32, 48 and 128 px coded with masks, 256 and 512 PNG");
    PASS([GSIconFamily icnsDataWithImage:nil] == nil, "no image, no family");
    {
      /* GNUstep's own reader takes only the run-length coded elements; it
       * must read them as written, so other programs here show the icon. */
      NSImage *own = [[[NSImage alloc] initWithData:icns] autorelease];
      NSBitmapImageRep *rep = repOfSide(own, 128);

      PASS(rep != nil, "GNUstep's own reader finds the 128 px image");
      PASS(rep != nil && pixelAt(rep, 10, 64)[0] == 255 && pixelAt(rep, 10, 64)[2] == 0 &&
               pixelAt(rep, 10, 64)[3] == 255,
           "and reads red where red was");
    }
  }
  END_SET("writing")

  START_SET("reading")
  {
    NSData *icns = [GSIconFamily icnsDataWithImage:imageOfBitmap(testBitmap(64))];
    NSImage *image = [GSIconFamily imageWithICNSData:icns];
    NSInteger sides[] = { 16, 32, 48, 128, 256, 512 };
    NSUInteger i;
    BOOL all = YES;

    PASS(image != nil, "the family written reads back");
    for (i = 0; i < sizeof(sides) / sizeof(sides[0]); i++) {
      NSBitmapImageRep *rep = repOfSide(image, sides[i]);

      all = all && rep != nil && NSEqualSizes([rep size], NSMakeSize(sides[i], sides[i]));
    }
    PASS(all, "every size comes back, one point per pixel");
    PASS(NSEqualSizes([image size], NSMakeSize(512, 512)), "the image has the largest size");
    {
      NSBitmapImageRep *rep = repOfSide(image, 32);
      const uint8_t *red = pixelAt(rep, 4, 16), *blue = pixelAt(rep, 28, 16);

      PASS(red[0] == 255 && red[2] == 0 && red[3] == 255, "red stays red");
      PASS(blue[0] == 0 && blue[2] == 255 && blue[3] == 255, "blue stays blue");
      PASS(pixelAt(rep, 16, 0)[3] < 255, "the transparent edge is not opaque");
    }
    {
      NSBitmapImageRep *rep = repOfSide(image, 512);

      PASS(pixelAt(rep, 40, 256)[0] == 255 && pixelAt(rep, 40, 256)[3] == 255,
           "the PNG at 512 px holds the image");
    }

    /* A family of PNG alone, as current systems write. */
    {
      NSData *png = [testBitmap(128) representationUsingType:NSPNGFileType
                                                  properties:[NSDictionary dictionary]];
      NSMutableData *family = [NSMutableData dataWithBytes:"icns\0\0\0\0" length:8];
      NSImage *read;

      appendElement(family, "ic07", png);
      appendElement(family, "TOC ", [NSData dataWithBytes:"ic07\0\0\0\0" length:8]);
      ((uint8_t *)[family mutableBytes])[7] = (uint8_t)[family length];
      ((uint8_t *)[family mutableBytes])[6] = (uint8_t)([family length] >> 8);
      ((uint8_t *)[family mutableBytes])[5] = (uint8_t)([family length] >> 16);
      read = [GSIconFamily imageWithICNSData:family];
      PASS(read != nil && repOfSide(read, 128) != nil, "a PNG-only family reads");
      PASS([[read representations] count] == 1, "the table of contents is skipped");
    }

    /* An ARGB element: the 16 px image of current systems. */
    {
      uint8_t plane[256];
      NSMutableData *argb = [NSMutableData dataWithBytes:"ARGB" length:4];
      NSMutableData *family = [NSMutableData dataWithBytes:"icns\0\0\0\0" length:8];
      NSBitmapImageRep *rep;
      int c;

      for (c = 0; c < 4; c++) {
        memset(plane, c == 0 ? 128 : (c == 2 ? 200 : 0), sizeof(plane));
        [argb appendData:[GSIconFamily packedChannel:plane length:sizeof(plane)]];
      }
      appendElement(family, "ic04", argb);
      ((uint8_t *)[family mutableBytes])[7] = (uint8_t)[family length];
      rep = repOfSide([GSIconFamily imageWithICNSData:family], 16);
      PASS(rep != nil && pixelAt(rep, 3, 3)[1] == 200 && pixelAt(rep, 3, 3)[3] == 128,
           "ARGB reads into green at half alpha");
    }

    PASS([GSIconFamily imageWithICNSData:[NSData dataWithBytes:"icns" length:4]] == nil,
         "a cut header gives no image");
    PASS([GSIconFamily imageWithICNSData:[NSData dataWithBytes:"abcdefgh" length:8]] == nil,
         "other data gives no image");
    PASS([GSIconFamily imageWithICNSData:[icns subdataWithRange:NSMakeRange(0, 300)]] != nil,
         "a cut family gives what it holds");
  }
  END_SET("reading")

  [arp release];
  return 0;
}
