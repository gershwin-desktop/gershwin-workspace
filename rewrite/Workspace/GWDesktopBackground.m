/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopBackground.h"

NSRect GWBackgroundPictureRect(NSSize imageSize, NSRect monitor, GWBackgroundStyle style)
{
  NSSize m = monitor.size;
  if (imageSize.width <= 0 || imageSize.height <= 0) {
    return NSZeroRect;
  }
  if (style == GWBackgroundTile && imageSize.width >= m.width && imageSize.height >= m.height) {
    style = GWBackgroundCenter;
  }
  switch (style) {
    case GWBackgroundFit:
      return NSMakeRect(0, 0, m.width, m.height);
    case GWBackgroundTile:
      /* The first tile sits at the top left, origin bottom left here. */
      return NSMakeRect(0, m.height - imageSize.height, imageSize.width, imageSize.height);
    case GWBackgroundScale: {
      CGFloat factor = MIN(m.width / imageSize.width, m.height / imageSize.height);
      NSSize s = NSMakeSize(floor(imageSize.width * factor), floor(imageSize.height * factor));
      return NSMakeRect(floor((m.width - s.width) / 2), floor((m.height - s.height) / 2), s.width,
                        s.height);
    }
    case GWBackgroundCenter:
    default:
      return NSMakeRect(floor((m.width - imageSize.width) / 2),
                        floor((m.height - imageSize.height) / 2), imageSize.width,
                        imageSize.height);
  }
}

/* The picture in the bitmap layout the drawing backend takes as it is:
 * 8-bit samples, RGBA, meshed.  A decoded photo has no alpha, and the
 * backend converting a screen-sized one pixel by pixel took longer than
 * all the rest of the desktop's start.  Other layouts are drawn as they
 * come. */
NSImage *GWDrawablePicture(NSImage *picture)
{
  NSArray *reps = [picture representations];
  if ([reps count] != 1 || ![[reps firstObject] isKindOfClass:[NSBitmapImageRep class]]) {
    return picture;
  }
  NSBitmapImageRep *rep = [reps firstObject];
  NSString *space = [rep colorSpaceName];
  BOOL rgb = [space isEqualToString:NSCalibratedRGBColorSpace] ||
             [space isEqualToString:NSDeviceRGBColorSpace];
  BOOL opaqueBytes = [rep samplesPerPixel] == 3 && ![rep hasAlpha] && [rep bitsPerSample] == 8 &&
                     [rep bitsPerPixel] == 24 && ![rep isPlanar] &&
                     ([rep bitmapFormat] & NSFloatingPointSamplesBitmapFormat) == 0;
  if (!rgb || !opaqueBytes) {
    return picture;
  }
  NSInteger wide = [rep pixelsWide], high = [rep pixelsHigh];
  NSBitmapImageRep *drawable = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                       pixelsWide:wide
                                                                       pixelsHigh:high
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:space
                                                                     bitmapFormat:0
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
  if (drawable == nil || [rep bitmapData] == NULL) {
    return picture;
  }
  const unsigned char *source = [rep bitmapData];
  unsigned char *target = [drawable bitmapData];
  NSInteger sourceRow = [rep bytesPerRow], targetRow = [drawable bytesPerRow];
  for (NSInteger y = 0; y < high; y++) {
    const unsigned char *from = source + y * sourceRow;
    unsigned char *to = target + y * targetRow;
    for (NSInteger x = 0; x < wide; x++) {
      to[0] = from[0];
      to[1] = from[1];
      to[2] = from[2];
      to[3] = 255;
      from += 3;
      to += 4;
    }
  }
  [drawable setSize:[rep size]];
  NSImage *result = [[NSImage alloc] initWithSize:[picture size]];
  [result addRepresentation:drawable];
  return result;
}

NSImage *GWBackgroundRendering(NSImage *picture, NSSize pictureSize, NSColor *color,
                               NSSize monitorSize, GWBackgroundStyle style)
{
  NSRect monitor = NSMakeRect(0, 0, monitorSize.width, monitorSize.height);
  NSImage *rendering = [[NSImage alloc] initWithSize:monitorSize];
  [rendering lockFocus];
  [color set];
  NSRectFill(monitor);
  NSRect place = GWBackgroundPictureRect(pictureSize, monitor, style);
  BOOL tiled = style == GWBackgroundTile && !(pictureSize.width >= monitorSize.width &&
                                              pictureSize.height >= monitorSize.height);
  if (picture != nil && tiled) {
    for (CGFloat y = NSMinY(place); y > -pictureSize.height; y -= pictureSize.height) {
      for (CGFloat x = 0; x < monitorSize.width; x += pictureSize.width) {
        [picture drawInRect:NSMakeRect(x, y, pictureSize.width, pictureSize.height)
                   fromRect:NSZeroRect
                  operation:NSCompositeSourceOver
                   fraction:1.0];
      }
    }
  }
  else if (picture != nil && !NSIsEmptyRect(place)) {
    [picture drawInRect:place fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  }
  [rendering unlockFocus];
  return rendering;
}

void GWDrawBackgroundRendering(NSImage *rendering, NSRect monitor)
{
  [rendering drawInRect:monitor
               fromRect:NSZeroRect
              operation:NSCompositeCopy
               fraction:1.0
         respectFlipped:YES
                  hints:nil];
}

NSColor *GWBackgroundColorFromRecord(NSDictionary *record)
{
  return [NSColor colorWithCalibratedRed:[[record objectForKey:@"red"] doubleValue]
                                   green:[[record objectForKey:@"green"] doubleValue]
                                    blue:[[record objectForKey:@"blue"] doubleValue]
                                   alpha:[record objectForKey:@"alpha"] != nil
                                             ? [[record objectForKey:@"alpha"] doubleValue]
                                             : 1.0];
}

NSDictionary *GWBackgroundRecordFromColor(NSColor *color)
{
  CGFloat red = 0, green = 0, blue = 0, alpha = 1;
  [[color colorUsingColorSpaceName:NSCalibratedRGBColorSpace] getRed:&red
                                                               green:&green
                                                                blue:&blue
                                                               alpha:&alpha];
  return @{ @"red" : @(red), @"green" : @(green), @"blue" : @(blue), @"alpha" : @(alpha) };
}
