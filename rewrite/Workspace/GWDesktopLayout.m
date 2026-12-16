/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopLayout.h"

@implementation GWDesktopGrid

- (NSUInteger)rows
{
  return MAX((NSUInteger)1, (NSUInteger)floor(NSHeight(_area) / self.cellHeight));
}

- (NSPoint)placeOfCell:(NSUInteger)index
{
  NSUInteger rows = [self rows];
  NSUInteger column = index / rows, row = index % rows;
  /* Centred cells keep half a gap to the edge as to each other. */
  return NSMakePoint(NSMaxX(_area) - (column + 0.5) * self.cellWidth,
                     NSMinY(_area) + row * self.cellHeight + self.iconOffset.y);
}

- (NSUInteger)cellNearestPoint:(NSPoint)point
{
  NSUInteger rows = [self rows];
  CGFloat column = round((NSMaxX(_area) - self.cellWidth / 2 - point.x) / self.cellWidth);
  CGFloat row = round((point.y - NSMinY(_area) - self.iconOffset.y) / self.cellHeight);
  column = MAX(column, 0);
  row = MIN(MAX(row, 0), (CGFloat)(rows - 1));
  return (NSUInteger)column * rows + (NSUInteger)row;
}

@end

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
static NSImage *DrawablePicture(NSImage *picture)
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

@implementation GWDesktopLayout {
  /* One rendering per monitor, kept until picture, style or geometry
   * change, so the picture is resampled once (S-DESK-028). */
  NSMutableDictionary *_renderings;
  NSImage *_drawablePicture;
}

+ (Class)gridClass
{
  return [GWDesktopGrid class];
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _renderings = [NSMutableDictionary dictionary];
    _backgroundColor = [NSColor colorWithCalibratedRed:0.37 green:0.40 blue:0.44 alpha:1];
    self.lightNames = YES;
  }
  return self;
}

- (void)setIconArea:(NSRect)area
{
  [(GWDesktopGrid *)self.grid setArea:area];
}

- (void)setMonitorRects:(NSArray *)monitorRects
{
  if (![monitorRects isEqual:_monitorRects]) {
    _monitorRects = [monitorRects copy];
    [_renderings removeAllObjects];
    [self setNeedsDisplay:YES];
  }
}

- (void)setPicture:(NSImage *)picture
{
  if (picture != _picture) {
    _picture = picture;
    _drawablePicture = nil;
    [_renderings removeAllObjects];
    [self setNeedsDisplay:YES];
  }
}

- (void)setPictureStyle:(GWBackgroundStyle)style
{
  if (style != _pictureStyle) {
    _pictureStyle = style;
    [_renderings removeAllObjects];
    [self setNeedsDisplay:YES];
  }
}

- (void)setBackgroundColor:(NSColor *)color
{
  _backgroundColor = color;
  [_renderings removeAllObjects];
  [self setNeedsDisplay:YES];
}

/* The picture's own size: its pixels at the toolkit's scale, so a centred
 * or tiled picture keeps its physical size (S-DESK-028). */
- (NSSize)pictureSize
{
  NSImageRep *rep = [_picture bestRepresentationForDevice:nil];
  CGFloat scale = [[self window] userSpaceScaleFactor];
  if (rep == nil || [rep pixelsWide] <= 0 || scale <= 0) {
    return [_picture size];
  }
  return NSMakeSize([rep pixelsWide] / scale, [rep pixelsHigh] / scale);
}

- (NSImage *)renderingForMonitor:(NSRect)monitor
{
  NSString *key = NSStringFromRect(monitor);
  NSImage *rendering = [_renderings objectForKey:key];
  if (rendering != nil) {
    return rendering;
  }
  rendering = [[NSImage alloc] initWithSize:monitor.size];
  [rendering lockFocus];
  [_backgroundColor set];
  NSRectFill(NSMakeRect(0, 0, NSWidth(monitor), NSHeight(monitor)));
  NSSize size = [self pictureSize];
  NSRect place = GWBackgroundPictureRect(size, monitor, _pictureStyle);
  if (_drawablePicture == nil) {
    _drawablePicture = DrawablePicture(_picture);
  }
  BOOL tiled = _pictureStyle == GWBackgroundTile &&
               !(size.width >= NSWidth(monitor) && size.height >= NSHeight(monitor));
  if (tiled) {
    for (CGFloat y = NSMinY(place); y > -size.height; y -= size.height) {
      for (CGFloat x = 0; x < NSWidth(monitor); x += size.width) {
        [_drawablePicture drawInRect:NSMakeRect(x, y, size.width, size.height)
                            fromRect:NSZeroRect
                           operation:NSCompositeSourceOver
                            fraction:1.0];
      }
    }
  }
  else if (!NSIsEmptyRect(place)) {
    [_drawablePicture drawInRect:place
                        fromRect:NSZeroRect
                       operation:NSCompositeSourceOver
                        fraction:1.0];
  }
  [rendering unlockFocus];
  [_renderings setObject:rendering forKey:key];
  return rendering;
}

- (void)drawBackgroundInRect:(NSRect)rect
{
  [_backgroundColor set];
  NSRectFill(rect);
  if (_picture == nil) {
    return;
  }
  for (NSValue *value in _monitorRects) {
    NSRect monitor = [value rectValue];
    if (NSIntersectsRect(monitor, rect)) {
      [[self renderingForMonitor:monitor] drawInRect:monitor
                                            fromRect:NSZeroRect
                                           operation:NSCompositeCopy
                                            fraction:1.0];
    }
  }
}

@end
