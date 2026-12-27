/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "FSNBitmapImage.h"

@implementation FSNBitmapImage

- (id)initWithSize:(NSSize)size
{
  self = [super initWithSize:size];
  if (self != nil) {
    [self setCacheMode:NSImageCacheNever];
  }
  return self;
}

- (void)drawInRect:(NSRect)dstRect
          fromRect:(NSRect)srcRect
         operation:(NSCompositingOperation)op
          fraction:(CGFloat)delta
    respectFlipped:(BOOL)respectFlipped
             hints:(NSDictionary *)hints
{
  NSImage *cached;

  if ([[NSGraphicsContext currentContext] isDrawingToScreen]) {
    [super drawInRect:dstRect
              fromRect:srcRect
             operation:op
              fraction:delta
        respectFlipped:respectFlipped
                 hints:hints];
    return;
  }
  cached = [[NSImage alloc] initWithSize:[self size]];
  [cached addRepresentations:[self representations]];
  [cached drawInRect:dstRect
            fromRect:srcRect
           operation:op
            fraction:delta
      respectFlipped:respectFlipped
               hints:hints];
  [cached release];
}

@end

NSImage *FSNWindowlessImage(NSBitmapImageRep *bitmap, NSSize size)
{
  NSImage *image = [[FSNBitmapImage alloc] initWithSize:size];

  if (bitmap != nil) {
    [image addRepresentation:bitmap];
  }
  return [image autorelease];
}

NSImage *FSNWindowlessCopy(NSImage *image)
{
  NSImage *copy = [[FSNBitmapImage alloc] initWithSize:[image size]];

  [copy addRepresentations:[image representations]];
  return [copy autorelease];
}

NSImage *FSNBeginWindowlessImage(NSSize size)
{
  NSImage *canvas = [[NSImage alloc] initWithSize:size];

  [canvas lockFocus];
  return canvas;
}

NSImage *FSNEndWindowlessImage(NSImage *canvas)
{
  NSSize size = [canvas size];
  NSBitmapImageRep *bitmap =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, size.width, size.height)];
  NSImage *image = FSNWindowlessImage(bitmap, size);

  [canvas unlockFocus];
  [canvas release];
  [bitmap release];
  return image;
}
