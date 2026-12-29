/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWImageAtlas.h"

/* A page is about this many points a side; a larger picture has a page of
 * its own. */
static const CGFloat PageSide = 1024;
/* Transparent points around every picture, so one drawn scaled does not
 * take color from its neighbors. */
static const CGFloat Gutter = 1;

/* One offscreen window of equal cells. */
@interface GWAtlasPage : NSObject
- (instancetype)initWithCellSize:(NSSize)size;
@property (nonatomic, readonly) NSCachedImageRep *rep;
@property (nonatomic, readonly) NSUInteger used;
/* The index of a free cell taken, NSNotFound when the page is full. */
- (NSUInteger)takeCell;
- (void)freeCell:(NSNumber *)index;
- (NSRect)rectOfCell:(NSUInteger)index;
@end

/* Page key (cell size) -> pages with that cell size. */
static NSMutableDictionary *Pages;

@implementation GWAtlasPage {
  NSSize _cell;
  NSUInteger _columns, _rows;
  NSMutableIndexSet *_free;
  NSString *_key;
}

static NSString *KeyOfSize(NSSize size)
{
  return [NSString stringWithFormat:@"%dx%d", (int)size.width, (int)size.height];
}

- (instancetype)initWithCellSize:(NSSize)size
{
  self = [super init];
  if (self != nil) {
    _cell = size;
    _key = KeyOfSize(size);
    CGFloat pitchX = size.width + 2 * Gutter, pitchY = size.height + 2 * Gutter;
    _columns = MAX(1, (NSUInteger)floor(PageSide / pitchX));
    _rows = MAX(1, (NSUInteger)floor(PageSide / pitchY));
    _free = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, _columns * _rows)];
    _rep = [[NSCachedImageRep alloc] initWithSize:NSMakeSize(_columns * pitchX, _rows * pitchY)
                                            depth:[[NSScreen mainScreen] depth]
                                         separate:YES
                                            alpha:YES];
  }
  return self;
}

- (NSUInteger)used
{
  return _columns * _rows - [_free count];
}

- (NSUInteger)takeCell
{
  NSUInteger index = [_free firstIndex];
  if (index != NSNotFound) {
    [_free removeIndex:index];
  }
  return index;
}

/* Called by a picture that is released, wherever that happens: the page
 * itself is only touched on the main thread. */
- (void)freeCell:(NSNumber *)index
{
  if (![NSThread isMainThread]) {
    [self performSelectorOnMainThread:_cmd withObject:index waitUntilDone:NO];
    return;
  }
  [_free addIndex:[index unsignedIntegerValue]];
  /* An empty page gives its window back, but for one page of its kind:
   * pictures come and go in bursts. */
  NSMutableArray *pages = [Pages objectForKey:_key];
  if (self.used == 0 && [pages count] > 1) {
    [pages removeObjectIdenticalTo:self];
  }
}

- (NSRect)rectOfCell:(NSUInteger)index
{
  CGFloat pitchX = _cell.width + 2 * Gutter, pitchY = _cell.height + 2 * Gutter;
  return NSMakeRect((index % _columns) * pitchX + Gutter, (index / _columns) * pitchY + Gutter,
                    _cell.width, _cell.height);
}

@end

/* One picture on a page: draws itself from the page's window. */
@interface GWAtlasCellRep : NSImageRep
- (instancetype)initWithPage:(GWAtlasPage *)page cell:(NSUInteger)index;
@end

@implementation GWAtlasCellRep {
  GWAtlasPage *_page;
  NSUInteger _index;
  NSRect _cell;
}

- (instancetype)initWithPage:(GWAtlasPage *)page cell:(NSUInteger)index
{
  self = [super init];
  if (self != nil) {
    _page = page;
    _index = index;
    _cell = [page rectOfCell:index];
    [self setSize:_cell.size];
    [self setPixelsWide:(NSInteger)_cell.size.width];
    [self setPixelsHigh:(NSInteger)_cell.size.height];
    [self setBitsPerSample:8];
    [self setAlpha:YES];
    [self setColorSpaceName:NSCalibratedRGBColorSpace];
  }
  return self;
}

- (void)dealloc
{
  [_page freeCell:@(_index)];
}

/* Never changes, and its place on the page is its own: a copy is itself. */
- (id)copyWithZone:(NSZone *)zone
{
  return self;
}

- (BOOL)drawInRect:(NSRect)destination
          fromRect:(NSRect)source
         operation:(NSCompositingOperation)operation
          fraction:(CGFloat)fraction
    respectFlipped:(BOOL)respectFlipped
             hints:(NSDictionary *)hints
{
  NSRect whole = NSMakeRect(0, 0, _cell.size.width, _cell.size.height);
  source = NSEqualRects(source, NSZeroRect) ? whole : NSIntersectionRect(source, whole);
  if (NSEqualSizes(destination.size, NSZeroSize)) {
    destination.size = _cell.size;
  }
  if (NSIsEmptyRect(source)) {
    return NO;
  }
  source.origin.x += _cell.origin.x;
  source.origin.y += _cell.origin.y;
  return [_page.rep drawInRect:destination
                      fromRect:source
                     operation:operation
                      fraction:fraction
                respectFlipped:respectFlipped
                         hints:hints];
}

- (BOOL)draw
{
  return [self drawInRect:NSMakeRect(0, 0, _cell.size.width, _cell.size.height)
                 fromRect:NSZeroRect
                operation:NSCompositeSourceOver
                 fraction:1.0
           respectFlipped:NO
                    hints:nil];
}

@end

@implementation GWImageAtlas

+ (NSImage *)imageOfSize:(NSSize)size byDrawing:(void (^)(void))draw
{
  size = NSMakeSize(MAX(1, ceil(size.width)), MAX(1, ceil(size.height)));
  if (Pages == nil) {
    Pages = [NSMutableDictionary dictionary];
  }
  NSString *key = KeyOfSize(size);
  NSMutableArray *pages = [Pages objectForKey:key];
  if (pages == nil) {
    pages = [NSMutableArray array];
    [Pages setObject:pages forKey:key];
  }
  GWAtlasPage *page = nil;
  NSUInteger index = NSNotFound;
  for (GWAtlasPage *candidate in pages) {
    index = [candidate takeCell];
    if (index != NSNotFound) {
      page = candidate;
      break;
    }
  }
  if (page == nil) {
    page = [[GWAtlasPage alloc] initWithCellSize:size];
    [pages addObject:page];
    index = [page takeCell];
  }
  NSRect cell = [page rectOfCell:index];
  NSView *canvas = [[page.rep window] contentView];
  [canvas lockFocus];
  [NSGraphicsContext saveGraphicsState];
  /* The gutter is cleared with the cell: what was there before may have
   * been drawn over its edge. */
  NSRect ground = NSInsetRect(cell, -Gutter, -Gutter);
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(ground, NSCompositeCopy);
  NSRectClip(cell);
  NSAffineTransform *place = [NSAffineTransform transform];
  [place translateXBy:cell.origin.x yBy:cell.origin.y];
  [place concat];
  draw();
  [NSGraphicsContext restoreGraphicsState];
  [canvas unlockFocus];

  NSImage *image = [[NSImage alloc] initWithSize:size];
  [image addRepresentation:[[GWAtlasCellRep alloc] initWithPage:page cell:index]];
  /* Drawn from the page as it is: no window of its own. */
  [image setCacheMode:NSImageCacheNever];
  return image;
}

+ (NSUInteger)pageCount
{
  NSUInteger count = 0;
  for (NSArray *pages in [Pages objectEnumerator]) {
    count += [pages count];
  }
  return count;
}

+ (NSUInteger)pictureCount
{
  NSUInteger count = 0;
  for (NSArray *pages in [Pages objectEnumerator]) {
    for (GWAtlasPage *page in pages) {
      count += page.used;
    }
  }
  return count;
}

@end
