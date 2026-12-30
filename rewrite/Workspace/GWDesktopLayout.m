/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopLayout.h"
#import "GWRenderingCache.h"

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
  /* The decoded picture, only while renderings are being made of it. */
  NSImage *_source;
  BOOL _unreadable;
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

- (void)setPictureLoader:(NSImage * (^)(void))loader
{
  _pictureLoader = [loader copy];
  _source = nil;
  _unreadable = NO;
  [_renderings removeAllObjects];
  [self setNeedsDisplay:YES];
}

/* The picture as the back end takes it, read when a rendering needs it
 * (S-DESK-054); nil when there is none or it cannot be read, which is
 * found out once. */
- (NSImage *)source
{
  if (_source == nil && _pictureLoader != nil && !_unreadable) {
    _source = GWDrawablePicture(_pictureLoader());
    /* Drawn once per monitor: a copy of it kept by the window server
     * would be as large as the picture and never used again. */
    [_source setCacheMode:NSImageCacheNever];
    _unreadable = _source == nil;
  }
  return _source;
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
- (NSSize)sizeOfPicture:(NSImage *)picture
{
  NSImageRep *rep = [picture bestRepresentationForDevice:nil];
  CGFloat scale = [[self window] userSpaceScaleFactor];
  if (rep == nil || [rep pixelsWide] <= 0 || scale <= 0) {
    return [picture size];
  }
  return NSMakeSize([rep pixelsWide] / scale, [rep pixelsHigh] / scale);
}

/* What a kept rendering of monitor was made with, apart from the files. */
- (NSString *)keptKeyForMonitor:(NSRect)monitor
{
  if ([_pictureSources count] == 0) {
    return nil;
  }
  CGFloat red = 0, green = 0, blue = 0, alpha = 1;
  [[_backgroundColor colorUsingColorSpaceName:NSCalibratedRGBColorSpace] getRed:&red
                                                                          green:&green
                                                                           blue:&blue
                                                                          alpha:&alpha];
  return [NSString stringWithFormat:@"desktop|%@|%d|%g %g %g %g|%@|%g",
                                    [_pictureSources componentsJoinedByString:@"|"],
                                    (int)_pictureStyle, (double)red, (double)green, (double)blue,
                                    (double)alpha, NSStringFromSize(monitor.size),
                                    (double)[[self window] userSpaceScaleFactor]];
}

- (NSImage *)renderingForMonitor:(NSRect)monitor
{
  NSString *key = NSStringFromRect(monitor);
  NSImage *rendering = [_renderings objectForKey:key];
  if (rendering != nil) {
    return rendering;
  }
  NSString *keptKey = [self keptKeyForMonitor:monitor];
  NSBitmapImageRep *kept = keptKey != nil ? GWKeptRendering(keptKey, _pictureSources) : nil;
  if (kept != nil) {
    /* Into an image of the window server like a rendering made anew, so
     * the pixels are held once and an exposed part is copied from it. */
    rendering = [[NSImage alloc] initWithSize:monitor.size];
    [rendering lockFocus];
    [kept drawInRect:NSMakeRect(0, 0, monitor.size.width, monitor.size.height)];
    [rendering unlockFocus];
    [_renderings setObject:rendering forKey:key];
    return rendering;
  }
  NSImage *source = [self source];
  if (source == nil) {
    return nil;
  }
  rendering = GWBackgroundRendering(source, [self sizeOfPicture:source], _backgroundColor,
                                    monitor.size, _pictureStyle);
  [_renderings setObject:rendering forKey:key];
  if (keptKey != nil) {
    [rendering lockFocus];
    NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc]
        initWithFocusedViewRect:NSMakeRect(0, 0, monitor.size.width, monitor.size.height)];
    [rendering unlockFocus];
    GWKeepRendering(pixels, keptKey, _pictureSources);
  }
  return rendering;
}

- (void)drawBackgroundInRect:(NSRect)rect
{
  [_backgroundColor set];
  NSRectFill(rect);
  if (_pictureLoader == nil) {
    return;
  }
  for (NSValue *value in _monitorRects) {
    NSRect monitor = [value rectValue];
    NSImage *rendering = NSIntersectsRect(monitor, rect) ? [self renderingForMonitor:monitor] : nil;
    if (rendering != nil) {
      GWDrawBackgroundRendering(rendering, monitor);
    }
  }
  /* Every monitor has its rendering: the decoded picture, several times
   * their size, is not needed until one of them changes (S-DESK-054). */
  if ([_renderings count] >= [[NSSet setWithArray:_monitorRects] count]) {
    _source = nil;
  }
}

@end
