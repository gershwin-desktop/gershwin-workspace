/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderBackground.h"

@implementation GWFolderIconLayout {
  NSImage *_picture;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    self.wideCells = YES;
  }
  return self;
}

- (void)setBackgroundType:(GWFolderBackgroundType)type
{
  _backgroundType = type;
  [self setNeedsDisplay:YES];
}

- (void)setBackgroundColor:(NSColor *)color
{
  _backgroundColor = [color copy];
  [self setNeedsDisplay:YES];
}

- (void)setBackgroundPicturePath:(NSString *)path
{
  if ([path isEqual:_backgroundPicturePath]) {
    return;
  }
  _backgroundPicturePath = [path copy];
  _picture = [path length] > 0 ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
  [self setNeedsDisplay:YES];
}

- (void)drawBackgroundInRect:(NSRect)rect
{
  NSColor *fill = [NSColor whiteColor];
  if (_backgroundType == GWFolderBackgroundColor && _backgroundColor != nil) {
    fill = _backgroundColor;
  }
  [fill set];
  NSRectFill(rect);
  if (_backgroundType != GWFolderBackgroundPicture || _picture == nil) {
    return;
  }
  NSSize size = [_picture size];
  NSRect place = NSMakeRect(0, 0, size.width, size.height);
  if (NSIntersectsRect(place, rect)) {
    /* The view is flipped; the picture stays upright. */
    [_picture drawInRect:place
                fromRect:NSZeroRect
               operation:NSCompositeSourceOver
                fraction:1.0
          respectFlipped:YES
                   hints:nil];
  }
}

@end
