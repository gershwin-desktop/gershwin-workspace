/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GSIconFamily.h"

#include <math.h>
#include <string.h>

/* The run-length coded sizes and the types of their image and mask. */
static const struct {
  const char *image;
  const char *mask;
  NSInteger side;
} kPackedKinds[] = {
  { "is32", "s8mk", 16 },
  { "il32", "l8mk", 32 },
  { "ih32", "h8mk", 48 },
  { "it32", "t8mk", 128 },
};

/* The PNG sizes written for systems that draw icons larger than 128 px. */
static const struct {
  const char *type;
  NSInteger side;
} kPNGKinds[] = {
  { "ic08", 256 },
  { "ic09", 512 },
};

/* ARGB elements: four channels run-length coded after an "ARGB" tag. */
static const struct {
  const char *type;
  NSInteger side;
} kARGBKinds[] = {
  { "ic04", 16 },
  { "ic05", 32 },
};

static const uint8_t kPNGSignature[8] = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n' };

static uint32_t readBE32(const uint8_t *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static void appendBE32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { v >> 24, v >> 16, v >> 8, v };

  [d appendBytes:b length:4];
}

static void appendElement(NSMutableData *family, const char *type, NSData *data)
{
  [family appendBytes:type length:4];
  appendBE32(family, (uint32_t)([data length] + 8));
  [family appendData:data];
}

/* An empty 8-bit RGBA bitmap holding colors as they are, not multiplied by
 * alpha: the form PNG and the icon elements store, and the one GNUstep's own
 * PNG and icns readers produce. */
static NSBitmapImageRep *newRGBABitmap(NSInteger side)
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
                                            bitmapFormat:NSAlphaNonpremultipliedBitmapFormat
                                             bytesPerRow:side * 4
                                            bitsPerPixel:32];

  memset([rep bitmapData], 0, side * side * 4);
  return rep;
}

@implementation GSIconFamily

#pragma mark - Run-length code

+ (NSData *)packedChannel:(const uint8_t *)bytes length:(NSUInteger)length
{
  NSMutableData *out = [NSMutableData dataWithCapacity:length + length / 128 + 1];
  NSUInteger i = 0;

  while (i < length) {
    NSUInteger run = 1;

    while (i + run < length && run < 130 && bytes[i + run] == bytes[i]) {
      run++;
    }
    if (run >= 3) {
      uint8_t head[2] = { (uint8_t)(run - 3 + 0x80), bytes[i] };

      [out appendBytes:head length:2];
      i += run;
    }
    else {
      /* Take bytes as they are up to the next run of three, which is worth
       * coding as a run. */
      NSUInteger n = 0;
      uint8_t head;

      while (i + n < length && n < 128) {
        if (i + n + 2 < length && bytes[i + n] == bytes[i + n + 1] &&
            bytes[i + n] == bytes[i + n + 2]) {
          break;
        }
        n++;
      }
      head = (uint8_t)(n - 1);
      [out appendBytes:&head length:1];
      [out appendBytes:bytes + i length:n];
      i += n;
    }
  }
  return out;
}

+ (NSUInteger)unpackChannelInto:(uint8_t *)out
                          count:(NSUInteger)count
                      fromBytes:(const uint8_t *)bytes
                         length:(NSUInteger)length
{
  NSUInteger in = 0, done = 0;

  while (done < count) {
    uint8_t head;

    if (in >= length) {
      return 0;
    }
    head = bytes[in++];
    if (head < 0x80) {
      NSUInteger n = head + 1;

      if (in + n > length || done + n > count) {
        return 0;
      }
      memcpy(out + done, bytes + in, n);
      in += n;
      done += n;
    }
    else {
      NSUInteger n = head - 0x80 + 3;

      if (in >= length || done + n > count) {
        return 0;
      }
      memset(out + done, bytes[in++], n);
      done += n;
    }
  }
  return in;
}

/* Unpacks one plane of count bytes per channel, the planes one after the
 * other; NO when the data runs short or overflows a plane. */
+ (BOOL)unpackChannels:(NSUInteger)channels
                  into:(uint8_t *)planes
                 count:(NSUInteger)count
             fromBytes:(const uint8_t *)bytes
                length:(NSUInteger)length
{
  NSUInteger c;

  for (c = 0; c < channels; c++) {
    NSUInteger used = [self unpackChannelInto:planes + c * count
                                        count:count
                                    fromBytes:bytes
                                       length:length];

    if (used == 0) {
      return NO;
    }
    bytes += used;
    length -= used;
  }
  return YES;
}

#pragma mark - Reading

/* An element's data, given its type; nil when absent. */
+ (NSData *)elementOfType:(const char *)type inElements:(NSDictionary *)elements
{
  return [elements objectForKey:[NSString stringWithFormat:@"%.4s", type]];
}

+ (NSBitmapImageRep *)bitmapOfPackedRGB:(NSData *)rgb mask:(NSData *)mask side:(NSInteger)side
{
  NSUInteger count = side * side, length = [rgb length], c, i;
  const uint8_t *bytes = [rgb bytes];
  NSMutableData *planes = [NSMutableData dataWithLength:count * 3];
  uint8_t *plane = [planes mutableBytes];
  NSBitmapImageRep *rep;
  uint8_t *px;

  if (side == 128 && length >= 4 && readBE32(bytes) == 0) {
    /* it32 opens with four zero bytes nobody has explained. */
    bytes += 4;
    length -= 4;
  }
  if (length == count * 4) {
    /* Some writers store the pixels unpacked, as ARGB with A unused. */
    for (i = 0; i < count; i++) {
      for (c = 0; c < 3; c++) {
        plane[c * count + i] = bytes[i * 4 + 1 + c];
      }
    }
  }
  else if ([self unpackChannels:3 into:plane count:count fromBytes:bytes length:length] == NO) {
    return nil;
  }

  rep = [newRGBABitmap(side) autorelease];
  px = [rep bitmapData];
  for (i = 0; i < count; i++) {
    px[i * 4] = plane[i];
    px[i * 4 + 1] = plane[count + i];
    px[i * 4 + 2] = plane[2 * count + i];
    px[i * 4 + 3] = [mask length] == count ? ((const uint8_t *)[mask bytes])[i] : 255;
  }
  return rep;
}

+ (NSBitmapImageRep *)bitmapOfARGB:(NSData *)data side:(NSInteger)side
{
  static const int order[4] = { 3, 0, 1, 2 };
  NSUInteger count = side * side, length = [data length] - 4, c, i;
  const uint8_t *bytes = (const uint8_t *)[data bytes] + 4;
  NSMutableData *planes = [NSMutableData dataWithLength:count * 4];
  uint8_t *plane = [planes mutableBytes];
  NSBitmapImageRep *rep;
  uint8_t *px;

  if ([self unpackChannels:4 into:plane count:count fromBytes:bytes length:length] == NO) {
    return nil;
  }
  rep = [newRGBABitmap(side) autorelease];
  px = [rep bitmapData];
  for (i = 0; i < count; i++) {
    for (c = 0; c < 4; c++) {
      px[i * 4 + order[c]] = plane[c * count + i];
    }
  }
  return rep;
}

/* The elements of a family by type; the first of a type wins. */
+ (NSDictionary *)elementsOfICNSData:(NSData *)data
{
  const uint8_t *bytes = [data bytes];
  NSUInteger length = [data length], at = 8;
  NSMutableDictionary *elements = [NSMutableDictionary dictionary];

  if (length < 8 || memcmp(bytes, "icns", 4) != 0) {
    return nil;
  }
  /* The stated length is trusted only as far as the data goes. */
  length = MIN(length, (NSUInteger)readBE32(bytes + 4));
  while (at + 8 <= length) {
    NSUInteger size = readBE32(bytes + at + 4);
    NSString *type;

    if (size < 8 || at + size > length) {
      break;
    }
    type = [NSString stringWithFormat:@"%.4s", (const char *)bytes + at];
    if ([elements objectForKey:type] == nil) {
      [elements setObject:[data subdataWithRange:NSMakeRange(at + 8, size - 8)] forKey:type];
    }
    at += size;
  }
  return elements;
}

+ (NSImage *)imageWithICNSData:(NSData *)data
{
  NSDictionary *elements = [self elementsOfICNSData:data];
  NSMutableDictionary *repsBySide = [NSMutableDictionary dictionary];
  NSEnumerator *e;
  NSString *type;
  NSImage *image;
  NSNumber *side;
  NSInteger largest = 0;
  NSUInteger i;

  if (elements == nil) {
    return nil;
  }

  for (i = 0; i < sizeof(kPackedKinds) / sizeof(kPackedKinds[0]); i++) {
    NSData *rgb = [self elementOfType:kPackedKinds[i].image inElements:elements];
    NSData *mask = [self elementOfType:kPackedKinds[i].mask inElements:elements];
    NSBitmapImageRep *rep;

    if (rgb == nil || [rgb length] < 8) {
      continue;
    }
    if (memcmp([rgb bytes], kPNGSignature, 8) == 0) {
      /* Left to the PNG pass below. */
      continue;
    }
    rep = [self bitmapOfPackedRGB:rgb mask:mask side:kPackedKinds[i].side];
    if (rep != nil) {
      [repsBySide setObject:rep forKey:[NSNumber numberWithInteger:kPackedKinds[i].side]];
    }
  }

  for (i = 0; i < sizeof(kARGBKinds) / sizeof(kARGBKinds[0]); i++) {
    NSData *argb = [self elementOfType:kARGBKinds[i].type inElements:elements];
    NSNumber *key = [NSNumber numberWithInteger:kARGBKinds[i].side];
    NSBitmapImageRep *rep;

    if (argb == nil || [argb length] < 4 || memcmp([argb bytes], "ARGB", 4) != 0 ||
        [repsBySide objectForKey:key] != nil) {
      continue;
    }
    rep = [self bitmapOfARGB:argb side:kARGBKinds[i].side];
    if (rep != nil) {
      [repsBySide setObject:rep forKey:key];
    }
  }

  /* Any element may hold a PNG; its size is whatever the PNG says.  The
   * order of a dictionary is arbitrary, so sort for a stable result. */
  e = [[[elements allKeys] sortedArrayUsingSelector:@selector(compare:)] objectEnumerator];
  while ((type = [e nextObject]) != nil) {
    NSData *element = [elements objectForKey:type];
    NSBitmapImageRep *rep;
    NSNumber *key;

    if ([element length] < 8 || memcmp([element bytes], kPNGSignature, 8) != 0) {
      continue;
    }
    rep = [NSBitmapImageRep imageRepWithData:element];
    if (rep == nil || [rep pixelsWide] <= 0 || [rep pixelsWide] != [rep pixelsHigh]) {
      continue;
    }
    key = [NSNumber numberWithInteger:[rep pixelsWide]];
    if ([repsBySide objectForKey:key] == nil) {
      [repsBySide setObject:rep forKey:key];
    }
  }

  if ([repsBySide count] == 0) {
    return nil;
  }
  image = [[[NSImage alloc] init] autorelease];
  e = [[[repsBySide allKeys] sortedArrayUsingSelector:@selector(compare:)] objectEnumerator];
  while ((side = [e nextObject]) != nil) {
    NSBitmapImageRep *rep = [repsBySide objectForKey:side];

    /* One point per pixel, so the image picks the representation that
     * matches the size it is drawn at. */
    [rep setSize:NSMakeSize([side integerValue], [side integerValue])];
    [image addRepresentation:rep];
    largest = [side integerValue];
  }
  [image setSize:NSMakeSize(largest, largest)];
  return image;
}

#pragma mark - Writing

/* The largest bitmap behind the image whose pixels can be read directly:
 * 8-bit chunky RGB or RGBA, alpha last. */
+ (NSBitmapImageRep *)plainBitmapOfImage:(NSImage *)image
{
  NSEnumerator *e = [[image representations] objectEnumerator];
  NSImageRep *rep;
  NSBitmapImageRep *best = nil;

  while ((rep = [e nextObject]) != nil) {
    NSBitmapImageRep *b;

    if ([rep isKindOfClass:[NSBitmapImageRep class]] == NO) {
      continue;
    }
    b = (NSBitmapImageRep *)rep;
    if ([b isPlanar] || [b bitsPerSample] != 8 || [b samplesPerPixel] < 3 ||
        [b samplesPerPixel] != ([b hasAlpha] ? 4 : 3) ||
        [b bitsPerPixel] != [b samplesPerPixel] * 8 ||
        ([b bitmapFormat] & NSAlphaFirstBitmapFormat) != 0 || [b pixelsWide] <= 0 ||
        [b pixelsHigh] <= 0) {
      continue;
    }
    if (best == nil || [b pixelsWide] > [best pixelsWide]) {
      best = b;
    }
  }
  return best;
}

/* A side x side copy of a plain bitmap, centered and scaled to fit, done by
 * hand: drawing through a graphics context needs a window server, which a
 * command line tool and the unit tests do not have.  Shrinking averages
 * every source pixel a target pixel covers, so a 512 px image still makes a
 * clean 16 px icon; enlarging interpolates.  Colors are weighted by alpha so
 * transparent pixels do not bleed into the edges. */
+ (NSBitmapImageRep *)scaledCopyOfBitmap:(NSBitmapImageRep *)src side:(NSInteger)side
{
  NSInteger sw = [src pixelsWide], sh = [src pixelsHigh], spp = [src samplesPerPixel];
  NSInteger srcRow = [src bytesPerRow];
  BOOL hasAlpha = [src hasAlpha];
  BOOL premultiplied = hasAlpha && ([src bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat) == 0;
  const uint8_t *sp = [src bitmapData];
  CGFloat scale = MIN((CGFloat)side / sw, (CGFloat)side / sh);
  NSInteger dw = MAX(1, (NSInteger)(sw * scale + 0.5)), dh = MAX(1, (NSInteger)(sh * scale + 0.5));
  NSInteger ox = (side - dw) / 2, oy = (side - dh) / 2, x, y;
  NSBitmapImageRep *dst = [newRGBABitmap(side) autorelease];
  uint8_t *dp = [dst bitmapData];

  for (y = 0; y < dh; y++) {
    for (x = 0; x < dw; x++) {
      CGFloat acc[4] = { 0, 0, 0, 0 }, total = 0;
      uint8_t *out = dp + ((oy + y) * side + ox + x) * 4;
      NSInteger sx, sy;
      int k;

      if (scale < 1) {
        CGFloat x0 = (CGFloat)x * sw / dw, x1 = (CGFloat)(x + 1) * sw / dw;
        CGFloat y0 = (CGFloat)y * sh / dh, y1 = (CGFloat)(y + 1) * sh / dh;

        for (sy = (NSInteger)y0; sy < MIN(sh, (NSInteger)ceil(y1)); sy++) {
          CGFloat wy = MIN(y1, sy + 1) - MAX(y0, sy);

          for (sx = (NSInteger)x0; sx < MIN(sw, (NSInteger)ceil(x1)); sx++) {
            CGFloat w = wy * (MIN(x1, sx + 1) - MAX(x0, sx));
            const uint8_t *px = sp + sy * srcRow + sx * spp;
            CGFloat a = hasAlpha ? px[3] / 255.0 : 1.0;

            for (k = 0; k < 3; k++) {
              acc[k] += w * (premultiplied ? px[k] : a * px[k]);
            }
            acc[3] += w * a;
            total += w;
          }
        }
      }
      else {
        CGFloat fx = (x + 0.5) * sw / dw - 0.5, fy = (y + 0.5) * sh / dh - 0.5;
        NSInteger bx = (NSInteger)floor(fx), by = (NSInteger)floor(fy);
        CGFloat tx = fx - bx, ty = fy - by;
        int j;

        for (j = 0; j < 4; j++) {
          CGFloat w = ((j & 1) ? tx : 1 - tx) * ((j >> 1) ? ty : 1 - ty);
          const uint8_t *px;
          CGFloat a;

          sx = MIN(MAX(bx + (j & 1), 0), sw - 1);
          sy = MIN(MAX(by + (j >> 1), 0), sh - 1);
          px = sp + sy * srcRow + sx * spp;
          a = hasAlpha ? px[3] / 255.0 : 1.0;
          for (k = 0; k < 3; k++) {
            acc[k] += w * (premultiplied ? px[k] : a * px[k]);
          }
          acc[3] += w * a;
          total += w;
        }
      }
      if (total <= 0 || acc[3] <= 0) {
        continue;
      }
      for (k = 0; k < 3; k++) {
        out[k] = (uint8_t)MIN(255.0, acc[k] / acc[3] + 0.5);
      }
      out[3] = (uint8_t)MIN(255.0, acc[3] / total * 255.0 + 0.5);
    }
  }
  return dst;
}

/* The image as a side x side bitmap with colors not multiplied by alpha. */
+ (NSBitmapImageRep *)bitmapOfImage:(NSImage *)image side:(NSInteger)side
{
  NSBitmapImageRep *plain = [self plainBitmapOfImage:image];
  NSBitmapImageRep *drawn;
  NSSize size = [image size];
  CGFloat scale;

  if (plain != nil) {
    return [self scaledCopyOfBitmap:plain side:side];
  }
  /* Anything else, a vector image for one, has to be drawn. */
  if (size.width <= 0 || size.height <= 0) {
    return nil;
  }
  drawn = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                   pixelsWide:side
                                                   pixelsHigh:side
                                                bitsPerSample:8
                                              samplesPerPixel:4
                                                     hasAlpha:YES
                                                     isPlanar:NO
                                               colorSpaceName:NSCalibratedRGBColorSpace
                                                  bytesPerRow:side * 4
                                                 bitsPerPixel:32] autorelease];
  memset([drawn bitmapData], 0, side * side * 4);
  scale = MIN(side / size.width, side / size.height);
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:drawn]];
  [image drawInRect:NSMakeRect((side - size.width * scale) / 2, (side - size.height * scale) / 2,
                               size.width * scale, size.height * scale)
           fromRect:NSZeroRect
          operation:NSCompositeSourceOver
           fraction:1.0];
  [NSGraphicsContext restoreGraphicsState];
  /* Drawing leaves colors multiplied by alpha; the copy undoes that. */
  return [self scaledCopyOfBitmap:drawn side:side];
}

+ (NSData *)icnsDataWithImage:(NSImage *)image
{
  NSMutableData *body = [NSMutableData data];
  NSMutableData *family = [NSMutableData data];
  NSBitmapImageRep *largest;
  NSUInteger i;

  if (image == nil) {
    return nil;
  }
  /* Every size is made from the one bitmap, so drawing happens once. */
  largest = [self bitmapOfImage:image side:kPNGKinds[1].side];
  if (largest == nil) {
    return nil;
  }

  for (i = 0; i < sizeof(kPackedKinds) / sizeof(kPackedKinds[0]); i++) {
    NSInteger side = kPackedKinds[i].side;
    NSUInteger count = side * side, p, c;
    NSBitmapImageRep *rep = [self scaledCopyOfBitmap:largest side:side];
    const uint8_t *px = [rep bitmapData];
    NSMutableData *channel = [NSMutableData dataWithLength:count];
    NSMutableData *rgb = [NSMutableData data];
    NSMutableData *mask = [NSMutableData dataWithLength:count];
    uint8_t *ch = [channel mutableBytes], *m = [mask mutableBytes];

    if (side == 128) {
      appendBE32(rgb, 0);
    }
    for (c = 0; c < 3; c++) {
      for (p = 0; p < count; p++) {
        ch[p] = px[p * 4 + c];
      }
      [rgb appendData:[self packedChannel:ch length:count]];
    }
    for (p = 0; p < count; p++) {
      m[p] = px[p * 4 + 3];
    }
    appendElement(body, kPackedKinds[i].image, rgb);
    appendElement(body, kPackedKinds[i].mask, mask);
  }

  for (i = 0; i < sizeof(kPNGKinds) / sizeof(kPNGKinds[0]); i++) {
    NSBitmapImageRep *rep = kPNGKinds[i].side == [largest pixelsWide]
                                ? largest
                                : [self scaledCopyOfBitmap:largest side:kPNGKinds[i].side];
    NSData *png = [rep representationUsingType:NSPNGFileType properties:[NSDictionary dictionary]];

    if (png == nil) {
      return nil;
    }
    appendElement(body, kPNGKinds[i].type, png);
  }

  [family appendBytes:"icns" length:4];
  appendBE32(family, (uint32_t)([body length] + 8));
  [family appendData:body];
  return family;
}

@end
