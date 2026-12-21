/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockTile.h"
#import <GWPlatform/GWPlatform.h>

GWLaunchState GWNextLaunchState(GWLaunchState state, GWLaunchEvent event)
{
  switch (event) {
    case GWLaunchEventRequest:
      /* A running application is only activated; a launch already under
       * way is not started twice. */
      return state == GWLaunchStateIdle ? GWLaunchStateLaunching : state;
    case GWLaunchEventDidLaunch:
      return GWLaunchStateRunning;
    case GWLaunchEventEnded:
      return GWLaunchStateIdle;
  }
  return state;
}

void GWDockMagnifiedLengths(const CGFloat *restCentres, NSUInteger count, CGFloat restLength,
                            CGFloat largeLength, CGFloat spread, CGFloat pointer, CGFloat progress,
                            CGFloat *lengths)
{
  CGFloat growth = MAX(0, largeLength - restLength) * MIN(MAX(progress, 0), 1);
  for (NSUInteger i = 0; i < count; i++) {
    CGFloat distance = fabs(pointer - restCentres[i]) / restLength;
    CGFloat weight = 0;
    if (distance < spread) {
      /* A raised cosine: full size under the pointer, smoothly down to the
       * rest size at the edge of the region. */
      weight = (1 + cos(M_PI * distance / spread)) / 2;
    }
    lengths[i] = restLength + round(growth * weight);
  }
}

CGFloat GWDockGrowthBefore(const CGFloat *restStarts, const CGFloat *lengths, NSUInteger count,
                           CGFloat restLength, CGFloat pointer)
{
  CGFloat before = 0;
  for (NSUInteger i = 0; i < count; i++) {
    CGFloat share = (pointer - restStarts[i]) / restLength;
    before += (lengths[i] - restLength) * MIN(MAX(share, 0), 1);
  }
  return round(before);
}

/* (T-039) The scan is made at this many pixels on a side: enough to find
 * margins of a pixel at the Dock's resting size. */
static const NSInteger ArtScanPixels = 64;
/* (S-DOCK-055) Pixel sizes of icons go up in steps of this. */
static const NSUInteger IconPixelStep = 16;
/* A launched program's window is first looked for this soon (S-DOCK-030). */
static const NSTimeInterval FirstWindowLook = 0.5;
/* Alpha below this is a margin, not art: soft shadows end in it. */
static const unsigned char ArtAlphaThreshold = 24;

NSRect GWOpaqueFractionOfImage(NSImage *image)
{
  NSRect unit = NSMakeRect(0, 0, 1, 1);
  if (image == nil) {
    return unit;
  }
  NSInteger side = ArtScanPixels;
  NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, side, side), NSCompositeCopy);
  [image drawInRect:NSMakeRect(0, 0, side, side)
           fromRect:NSZeroRect
          operation:NSCompositeSourceOver
           fraction:1.0];
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, side, side)];
  [canvas unlockFocus];
  if (rep == nil || ![rep hasAlpha] || [rep bitsPerSample] != 8 || [rep isPlanar]) {
    return unit;
  }
  NSInteger wide = [rep pixelsWide], high = [rep pixelsHigh];
  NSInteger samples = [rep samplesPerPixel];
  /* GNUstep keeps alpha last unless the format says it comes first. */
  NSInteger alphaIndex = ([rep bitmapFormat] & NSAlphaFirstBitmapFormat) ? 0 : samples - 1;
  const unsigned char *data = [rep bitmapData];
  NSInteger minX = wide, maxX = -1, minRow = high, maxRow = -1;
  for (NSInteger row = 0; row < high; row++) {
    const unsigned char *line = data + row * [rep bytesPerRow];
    for (NSInteger x = 0; x < wide; x++) {
      if (line[x * samples + alphaIndex] >= ArtAlphaThreshold) {
        minX = MIN(minX, x);
        maxX = MAX(maxX, x);
        minRow = MIN(minRow, row);
        maxRow = MAX(maxRow, row);
      }
    }
  }
  if (maxX < 0) {
    return unit;
  }
  /* Bitmap row 0 is the top. */
  return NSMakeRect((CGFloat)minX / wide, (CGFloat)(high - 1 - maxRow) / high,
                    (CGFloat)(maxX - minX + 1) / wide, (CGFloat)(maxRow - minRow + 1) / high);
}

NSRect GWDockArtRect(NSSize art, NSRect box)
{
  if (art.width <= 0 || art.height <= 0) {
    return box;
  }
  CGFloat scale = MIN(NSWidth(box) / art.width, NSHeight(box) / art.height);
  NSSize size = NSMakeSize(art.width * scale, art.height * scale);
  return NSMakeRect(NSMidX(box) - size.width / 2, NSMidY(box) - size.height / 2, size.width,
                    size.height);
}

static const CGFloat ReflectionHeight = 0.25;
static const CGFloat ReflectionStrength = 0.4;

NSRect GWDockReflectionRect(NSRect art, CGFloat floor)
{
  CGFloat height = MIN(NSHeight(art) * ReflectionHeight, MAX(NSMinY(art) - floor, 0));
  return NSMakeRect(NSMinX(art), NSMinY(art) - height, NSWidth(art), height);
}

CGFloat GWDockReflectionAlpha(CGFloat depth)
{
  return ReflectionStrength * (1 - MIN(MAX(depth, 0), 1));
}

NSUInteger GWDockIconPixels(CGFloat points, CGFloat scale)
{
  CGFloat pixels = MAX(points, 1) * MAX(scale, 1);
  return (NSUInteger)ceil(pixels / IconPixelStep) * IconPixelStep;
}

@implementation GWDockTile {
  NSImage *_sized;
  NSUInteger _sizedPixels;
  NSImage *_reflection;
  NSUInteger _reflectionPixels;
  GWScanSchedule *_windowLooks;
  NSTimeInterval _nextWindowLook;
}

- (instancetype)initWithKind:(GWDockTileKind)kind name:(NSString *)name path:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _kind = kind;
    _name = [name copy];
    _path = [path copy];
    _indicators = [[GWDockIndicators alloc] init];
  }
  return self;
}

- (void)setImage:(NSImage *)image
{
  _image = image;
  _sized = nil;
  _reflection = nil;
  _artFraction = GWOpaqueFractionOfImage(image);
}

- (NSImage *)imageForPixels:(NSUInteger)pixels
{
  NSSize size = [_image size];
  if (_image == nil || size.width <= 0 || size.height <= 0) {
    return _image;
  }
  if (_sized == nil || _sizedPixels != pixels) {
    CGFloat scale = pixels / MAX(size.width, size.height);
    NSSize target = NSMakeSize(size.width * scale, size.height * scale);
    _sized = [[NSImage alloc] initWithSize:target];
    [_sized lockFocus];
    [_image drawInRect:NSMakeRect(0, 0, target.width, target.height)
              fromRect:NSZeroRect
             operation:NSCompositeCopy
              fraction:1.0];
    [_sized unlockFocus];
    _sizedPixels = pixels;
  }
  return _sized;
}

- (NSRect)artRectForPixels:(NSUInteger)pixels
{
  NSSize size = [[self imageForPixels:pixels] size];
  return NSMakeRect(NSMinX(_artFraction) * size.width, NSMinY(_artFraction) * size.height,
                    NSWidth(_artFraction) * size.width, NSHeight(_artFraction) * size.height);
}

- (NSImage *)reflectionForPixels:(NSUInteger)pixels
{
  NSImage *sized = [self imageForPixels:pixels];
  if (sized == nil) {
    return nil;
  }
  if (_reflection == nil || _reflectionPixels != pixels) {
    NSRect from = [self artRectForPixels:pixels];
    NSSize target = NSMakeSize(NSWidth(from), ceil(NSHeight(from) * ReflectionHeight));
    _reflection = [[NSImage alloc] initWithSize:target];
    [_reflection lockFocus];
    /* Mirrored about the strip's top edge, so the art's bottom row comes first. */
    NSAffineTransform *flip = [NSAffineTransform transform];
    [flip translateXBy:0 yBy:target.height];
    [flip scaleXBy:1 yBy:-1];
    [flip concat];
    [sized drawInRect:NSMakeRect(0, 0, target.width, NSHeight(from))
             fromRect:from
            operation:NSCompositeCopy
             fraction:1.0];
    [flip invert];
    [flip concat];
    /* Row by row, since a gradient fill does not mask on every backend. */
    for (CGFloat row = 0; row < target.height; row++) {
      CGFloat depth = 1 - (row + 0.5) / target.height;
      [[NSColor colorWithCalibratedWhite:1 alpha:GWDockReflectionAlpha(depth)] set];
      NSRectFillUsingOperation(NSMakeRect(0, row, target.width, 1), NSCompositeDestinationIn);
    }
    [_reflection unlockFocus];
    _reflectionPixels = pixels;
  }
  return _reflection;
}

- (BOOL)running
{
  return _launchState == GWLaunchStateRunning;
}

- (BOOL)handleLaunchEvent:(GWLaunchEvent)event
{
  GWLaunchState next = GWNextLaunchState(_launchState, event);
  if (event == GWLaunchEventRequest && next == GWLaunchStateLaunching &&
      _launchState != GWLaunchStateLaunching) {
    _launchStarted = [NSDate date];
    _windowLooks = [[GWScanSchedule alloc] initWithFirstDelay:FirstWindowLook];
    _nextWindowLook = [_launchStarted timeIntervalSinceReferenceDate] + [_windowLooks nextDelay];
  }
  if (next != GWLaunchStateLaunching) {
    _windowLooks = nil;
  }
  if (next == GWLaunchStateIdle) {
    [(GWProcessWatch *)_processWatch cancel];
    _processWatch = nil;
    _pid = 0;
    _launchStarted = nil;
  }
  if (next == _launchState) {
    return NO;
  }
  _launchState = next;
  return YES;
}

- (BOOL)windowLookIsDueAt:(NSTimeInterval)now
{
  if (_windowLooks == nil || now < _nextWindowLook) {
    return NO;
  }
  NSTimeInterval delay = [_windowLooks nextDelay];
  _nextWindowLook = delay >= 0 ? now + delay : INFINITY;
  return YES;
}

- (BOOL)matchesApplicationName:(NSString *)name path:(NSString *)path
{
  if (_kind != GWDockTileApplication) {
    return NO;
  }
  if (path != nil && _path != nil &&
      [[path stringByResolvingSymlinksInPath]
          isEqualToString:[_path stringByResolvingSymlinksInPath]]) {
    return YES;
  }
  NSString *mine = GWNormalizedApplicationName(_name);
  if (name != nil && [GWNormalizedApplicationName(name) isEqualToString:mine]) {
    return YES;
  }
  /* Another copy of the same application, by its bundle's name. */
  NSString *bundle = [[path lastPathComponent] stringByDeletingPathExtension];
  return bundle != nil && [GWNormalizedApplicationName(bundle) isEqualToString:mine];
}

@end
