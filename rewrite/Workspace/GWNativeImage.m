/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWNativeImage.h"
#import "GWImageDrawing.h"

NSImage *GWImageAtNativeSize(NSImage *icon, CGFloat limit, CGFloat scale)
{
  scale = scale > 0 ? scale : 1.0;
  CGFloat want = limit * scale;
  NSImageRep *best = nil;
  for (NSImageRep *rep in [icon representations]) {
    NSInteger wide = [rep pixelsWide];
    NSInteger high = [rep pixelsHigh];
    if (wide <= 0 || high <= 0) {
      continue;
    }
    NSInteger bestSide = best == nil ? 0 : MAX([best pixelsWide], [best pixelsHigh]);
    NSInteger side = MAX(wide, high);
    if (best == nil || (bestSide < want ? side > bestSide : (side >= want && side < bestSide))) {
      best = rep;
    }
  }
  if (best == nil) {
    NSImage *plain = [icon copy];
    [plain setSize:NSMakeSize(limit, limit)];
    return plain;
  }
  CGFloat side = MAX([best pixelsWide], [best pixelsHigh]);
  CGFloat shown = MIN(side, want) / side / scale;
  NSImageRep *rep = [best copy];
  NSSize size = NSMakeSize([best pixelsWide] * shown, [best pixelsHigh] * shown);
  [rep setSize:size];
  NSImage *image = [[NSImage alloc] initWithSize:size];
  [image addRepresentation:rep];
  return image;
}

@implementation GWNativeImageView
- (void)setImage:(NSImage *)image
{
  _image = image;
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty
{
  NSSize size = [_image size];
  NSRect bounds = [self bounds];
  NSRect where = NSMakeRect(floor(NSMidX(bounds) - size.width / 2),
                            floor(NSMidY(bounds) - size.height / 2), size.width, size.height);
  GWDrawImageUpright(_image, where, 1.0);
}
@end
