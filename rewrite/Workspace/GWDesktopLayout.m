/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopLayout.h"

/* (T-039) Desktop columns are at least this wide, so a name of a full
 * plate (120 points) and its neighbour's never touch (S-DESK-020). */
static const CGFloat DesktopColumnWidth = 128;
/* The widest line of a name below a desktop icon: it keeps to its column
 * (S-VIEW-024). */
static const CGFloat DesktopNameWidth = 114;

CGFloat GWDesktopIconSize(CGFloat ownSize, NSDictionary *desktopInfo, CGFloat appSize)
{
  if (ownSize >= 16) {
    return ownSize;
  }
  id fallback = [desktopInfo objectForKey:@"iconsize"];
  if ([fallback respondsToSelector:@selector(doubleValue)] && [fallback doubleValue] >= 16) {
    return [fallback doubleValue];
  }
  return appSize;
}

NSDictionary *GWDesktopCellsOfPlaces(NSDictionary *places, GWIconGrid *grid)
{
  NSMutableDictionary *cells = [NSMutableDictionary dictionary];
  NSMutableDictionary *owners = [NSMutableDictionary dictionary];
  NSMutableDictionary *distances = [NSMutableDictionary dictionary];
  /* In name order, so equal distances always go the same way. */
  for (NSString *name in [[places allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    NSPoint place = [[places objectForKey:name] pointValue];
    NSNumber *cell = @([grid cellNearestPoint:place]);
    NSPoint centre = [grid placeOfCell:[cell unsignedIntegerValue]];
    double distance = hypot(place.x - centre.x, place.y - centre.y);
    NSString *owner = [owners objectForKey:cell];
    if (owner != nil && [[distances objectForKey:cell] doubleValue] <= distance) {
      continue;
    }
    if (owner != nil) {
      [cells removeObjectForKey:owner];
    }
    [owners setObject:name forKey:cell];
    [distances setObject:@(distance) forKey:cell];
    [cells setObject:cell forKey:name];
  }
  return cells;
}

NSDictionary *GWDesktopPlacesOfCells(NSDictionary *cells, GWIconGrid *grid)
{
  NSMutableDictionary *places = [NSMutableDictionary dictionaryWithCapacity:[cells count]];
  for (NSString *name in cells) {
    NSPoint place = [grid placeOfCell:[[cells objectForKey:name] unsignedIntegerValue]];
    [places setObject:[NSValue valueWithPoint:place] forKey:name];
  }
  return places;
}

@implementation GWDesktopGrid

- (void)setCellWidth:(CGFloat)width
{
  [super setCellWidth:MAX(width, DesktopColumnWidth)];
}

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
                     NSMinY(_area) + row * self.cellHeight + _iconSize / 2);
}

- (NSUInteger)cellNearestPoint:(NSPoint)point
{
  NSUInteger rows = [self rows];
  CGFloat column = round((NSMaxX(_area) - self.cellWidth / 2 - point.x) / self.cellWidth);
  CGFloat row = round((point.y - NSMinY(_area) - _iconSize / 2) / self.cellHeight);
  column = MAX(column, 0);
  row = MIN(MAX(row, 0), (CGFloat)(rows - 1));
  return (NSUInteger)column * rows + (NSUInteger)row;
}

@end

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
    _backgroundColor = GWBackgroundColorFromRecord(
        [GWPreferencesDescriptions defaultDesktopBackgroundColor]);
    self.lightNames = YES;
  }
  return self;
}

/* The desktop window lies below every other window and a click never makes
 * it key (AppKit leaves windows of the desktop level alone), so while a
 * folder window or a panel holds the key every press on the desktop is a
 * first mouse event.  A view that declines it swallows the press: the icons
 * would answer only until the first viewer opens (S-DESK-004). */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (CGFloat)plateWidth
{
  return self.labelOnRight ? [super plateWidth] : DesktopNameWidth;
}

- (void)setIconSize:(CGFloat)size
{
  [(GWDesktopGrid *)self.grid setIconSize:size];
  [super setIconSize:size];
}

- (void)setIconArea:(NSRect)area
{
  [(GWDesktopGrid *)self.grid setArea:area];
}

- (NSValue *)usablePlaceForStored:(NSValue *)stored
{
  return GWUsablePosition([stored pointValue], self.iconSize, _usableArea, NO);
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
  if (_drawablePicture == nil) {
    _drawablePicture = GWDrawablePicture(_picture);
  }
  rendering = GWBackgroundRendering(_drawablePicture, [self pictureSize], _backgroundColor,
                                    monitor.size, _pictureStyle);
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
      GWDrawBackgroundRendering([self renderingForMonitor:monitor], monitor);
    }
  }
}

@end
