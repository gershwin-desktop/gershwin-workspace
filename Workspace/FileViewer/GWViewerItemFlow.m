/*
 * GWViewerItemFlow.m - the carousel of a folder window in Item Flow view.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWViewerItemFlow.h"
#import "GWViewerGeometry.h"
#import "FSNListView.h"
#import "FSNSelectionModel.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import <ItemFlow/ItemFlowView.h>

/* The side of the square picture each item is drawn into.  Every picture
 * has the same size, so the carousel shows icons and photos alike at one
 * scale, standing on the same line. */
static const CGFloat GWItemFlowPictureSide = 256;

/* A picture file larger than this shows its icon: reading it would hold
 * up the window while the user browses. */
static const unsigned long long GWItemFlowMaxPictureFileSize = 20 * 1024 * 1024;

/* How many items on each side of the front one have their pictures made
 * ahead, so they are there when the carousel turns to them. */
static const NSUInteger GWItemFlowPicturesAhead = 6;

/* The height of the name and kind lines under the carousel. */
static const CGFloat GWItemFlowCaptionHeight = 38;

/* The height of the row under the captions that holds the slider, and of
 * the slider's track in it. */
static const CGFloat GWItemFlowSliderRowHeight = 20;
static const CGFloat GWItemFlowSliderTrackHeight = 11;

/* The black the carousel is drawn on, carried on under the captions. */
@interface GWItemFlowBackdrop : NSView
@end

@implementation GWItemFlowBackdrop

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  [[NSColor blackColor] set];
  NSRectFill(rect);
}

@end

/* The carousel leaves the keyboard to the list under it: arrows, typing,
 * Return and the menu keys keep working on the selection there, and the
 * carousel follows.  A click on it turns it, a double click on the front
 * item opens it. */
@interface GWItemFlowCarousel : ItemFlowView {
  NSView *_keyView;
}

- (void)setKeyView:(NSView *)view;

@end

@implementation GWItemFlowCarousel

- (void)setKeyView:(NSView *)view
{
  _keyView = view;
}

- (BOOL)acceptsFirstResponder
{
  return NO;
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
  CGFloat width = NSWidth([self bounds]);
  BOOL onFrontItem = (p.x >= width * 0.35) && (p.x <= width * 0.65);

  [[self window] makeFirstResponder:_keyView];
  if (onFrontItem && [event clickCount] == 2) {
    [NSApp sendAction:@selector(openSelection:) to:nil from:self];
  }
  else {
    [super mouseDown:event];
  }
}

@end

@interface GWViewerItemFlow () <ItemFlowViewDataSource, ItemFlowViewDelegate>
- (void)sliderMovedToIndex:(NSUInteger)index;
@end

/* The slider under the carousel: its knob shows where the front item is
 * among all of them, and dragging it, or clicking the track, runs the
 * carousel there.  Drawn in greys on the black around it. */
@interface GWItemFlowSlider : NSView {
  GWViewerItemFlow *_owner; /* not retained, it owns the slider */
  NSUInteger _count;
  NSUInteger _index;
}

- (id)initWithFrame:(NSRect)frame owner:(GWViewerItemFlow *)owner;
- (void)setCount:(NSUInteger)count index:(NSUInteger)index;

@end

@implementation GWItemFlowSlider

- (id)initWithFrame:(NSRect)frame owner:(GWViewerItemFlow *)owner
{
  self = [super initWithFrame:frame];
  if (self) {
    _owner = owner;
  }
  return self;
}

- (void)setCount:(NSUInteger)count index:(NSUInteger)index
{
  if (count != _count || index != _index) {
    _count = count;
    _index = index;
    [self setNeedsDisplay:YES];
  }
}

/* The track runs under the middle of the carousel, as wide as its middle
 * part, and leaves the sides black. */
- (NSRect)track
{
  NSRect bounds = [self bounds];
  CGFloat inset = floor(MAX(24, NSWidth(bounds) * 0.18));

  return NSMakeRect(inset, floor((NSHeight(bounds) - GWItemFlowSliderTrackHeight) / 2),
                    MAX(0, NSWidth(bounds) - 2 * inset), GWItemFlowSliderTrackHeight);
}

/* The keyboard stays with the list. */
- (BOOL)acceptsFirstResponder
{
  return NO;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  NSRect track = [self track];
  NSRect knob = GWItemFlowSliderKnob(track, _count, _index);
  CGFloat radius = GWItemFlowSliderTrackHeight / 2;
  NSBezierPath *path;

  if (NSIsEmptyRect(track)) {
    return;
  }
  path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(track, 0.5, 0.5)
                                         xRadius:radius
                                         yRadius:radius];
  [[NSColor colorWithCalibratedWhite:0.12 alpha:1] set];
  [path fill];
  [[NSColor colorWithCalibratedWhite:0.38 alpha:1] set];
  [path stroke];
  if (NSIsEmptyRect(knob)) {
    return;
  }
  path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(knob, 1.5, 1.5)
                                         xRadius:radius - 1.5
                                         yRadius:radius - 1.5];
  [[NSColor colorWithCalibratedWhite:0.52 alpha:1] set];
  [path fill];
  [[NSColor colorWithCalibratedWhite:0.72 alpha:1] set];
  [path stroke];
}

/* A press on the knob holds it where it was taken; a press beside it
 * brings its middle under the pointer first.  Every item the knob passes
 * comes to the front of the carousel. */
- (void)mouseDown:(NSEvent *)event
{
  NSRect track = [self track];
  NSRect knob = GWItemFlowSliderKnob(track, _count, _index);
  NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
  CGFloat grip;
  NSUInteger mask = NSLeftMouseDraggedMask | NSLeftMouseUpMask;

  if (NSIsEmptyRect(knob)) {
    return;
  }
  grip = NSPointInRect(p, knob) ? p.x - NSMinX(knob) : NSWidth(knob) / 2;
  while (event != nil && [event type] != NSLeftMouseUp) {
    NSUInteger index;

    p = [self convertPoint:[event locationInWindow] fromView:nil];
    index = GWItemFlowSliderIndexAt(track, _count, p.x - grip);
    if (index != _index) {
      [self setCount:_count index:index];
      [_owner sliderMovedToIndex:index];
    }
    event = [[self window] nextEventMatchingMask:mask];
  }
}

@end

@implementation GWViewerItemFlow

- (void)dealloc
{
  /* The carousel's animation timer can keep it alive a little longer than
   * this controller; it must not call back into a freed one. */
  [_flowView setDataSource:nil];
  [_flowView setDelegate:nil];
  /* The window can go on showing the same list in List view. */
  [_listView setSideArrowsMoveSelection:NO];
  RELEASE(_listView);
  RELEASE(_view);
  RELEASE(_nodes);
  RELEASE(_pictures);
  [super dealloc];
}

- (NSTextField *)captionFieldWithFont:(NSFont *)font color:(NSColor *)color
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:NSZeroRect];

  [field setEditable:NO];
  [field setSelectable:NO];
  [field setBezeled:NO];
  [field setDrawsBackground:NO];
  [field setAlignment:NSCenterTextAlignment];
  [field setFont:font];
  [field setTextColor:color];
  [[field cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [field setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
  return AUTORELEASE(field);
}

- (id)initWithListView:(FSNListView *)listView
{
  self = [super init];
  if (self) {
    NSRect frame = NSMakeRect(0, 0, 400, 200);
    CGFloat captionLine = GWItemFlowCaptionHeight / 2;

    ASSIGN(_listView, listView);
    /* The left and right arrows turn the carousel, as a click on it does. */
    [_listView setSideArrowsMoveSelection:YES];
    _nodes = [NSArray new];
    _pictures = [NSMutableArray new];

    _view = [[GWItemFlowBackdrop alloc] initWithFrame:frame];
    [_view setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [_view setAutoresizesSubviews:YES];

    CGFloat captionsBottom = GWItemFlowSliderRowHeight;
    CGFloat carouselBottom = captionsBottom + GWItemFlowCaptionHeight;

    _flowView = [[GWItemFlowCarousel alloc]
        initWithFrame:NSMakeRect(0, carouselBottom, NSWidth(frame),
                                 NSHeight(frame) - carouselBottom)];
    [(GWItemFlowCarousel *)_flowView setKeyView:listView];
    [_flowView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [_flowView setDataSource:self];
    [_flowView setDelegate:self];
    [_view addSubview:_flowView];
    RELEASE(_flowView);

    _nameField = [self captionFieldWithFont:[NSFont boldSystemFontOfSize:12]
                                      color:[NSColor whiteColor]];
    [_nameField setFrame:NSMakeRect(8, captionsBottom + captionLine, NSWidth(frame) - 16,
                                    captionLine)];
    [_view addSubview:_nameField];

    _kindField = [self captionFieldWithFont:[NSFont systemFontOfSize:11]
                                      color:[NSColor lightGrayColor]];
    [_kindField setFrame:NSMakeRect(8, captionsBottom + 2, NSWidth(frame) - 16, captionLine)];
    [_view addSubview:_kindField];

    _slider = [[GWItemFlowSlider alloc]
        initWithFrame:NSMakeRect(0, 0, NSWidth(frame), GWItemFlowSliderRowHeight)
                owner:self];
    [_slider setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];
    [_view addSubview:_slider];
    RELEASE(_slider);
  }
  return self;
}

- (NSView *)view
{
  return _view;
}

- (NSUInteger)indexOfFirstSelectedRow
{
  NSArray *selected = [_listView selectedReps];

  if ([selected count] == 0) {
    return NSNotFound;
  }
  return [[_listView reps] indexOfObjectIdenticalTo:[selected objectAtIndex:0]];
}

- (void)showCaptionOfItemAtIndex:(NSUInteger)index
{
  FSNode *node = (index < [_nodes count]) ? [_nodes objectAtIndex:index] : nil;

  [_nameField setStringValue:(node ? [node displayName] : @"")];
  [_kindField setStringValue:(node ? [node typeDescription] : @"")];
  [(GWItemFlowSlider *)_slider setCount:[_nodes count] index:index];
}

- (void)sliderMovedToIndex:(NSUInteger)index
{
  /* The carousel tells -itemFlowView:didSelectItemAtIndex:, which selects
   * the item in the list as a click on the carousel does. */
  [_flowView setSelectedIndex:index];
}

/* Asks the carousel for the pictures around the front item; it takes the
 * ones it does not have yet from -itemFlowView:imageAtIndex:. */
- (void)showPicturesAroundIndex:(NSUInteger)index
{
  NSUInteger count = [_nodes count];
  NSUInteger first;
  NSUInteger last;

  if (count == 0) {
    return;
  }
  first = (index > GWItemFlowPicturesAhead) ? index - GWItemFlowPicturesAhead : 0;
  last = MIN(index + GWItemFlowPicturesAhead, count - 1);
  [_flowView updateTexturesForIndices:[NSIndexSet
                                          indexSetWithIndexesInRange:NSMakeRange(
                                                                         first, last - first + 1)]];
}

- (void)listDidChange
{
  NSArray *reps = [_listView reps];
  NSMutableArray *nodes = [NSMutableArray arrayWithCapacity:[reps count]];
  BOOL otherFolder;
  NSUInteger index;
  NSUInteger i;

  for (i = 0; i < [reps count]; i++) {
    [nodes addObject:[[reps objectAtIndex:i] node]];
  }

  _followingList = YES;
  otherFolder = ([nodes count] == 0) || ([_nodes count] == 0) ||
                ([[[nodes objectAtIndex:0] parentPath]
                     isEqualToString:[[_nodes objectAtIndex:0] parentPath]] == NO);
  if ([nodes isEqualToArray:_nodes] == NO) {
    ASSIGN(_nodes, [NSArray arrayWithArray:nodes]);
    [_pictures removeAllObjects];
    for (i = 0; i < [_nodes count]; i++) {
      [_pictures addObject:[NSNull null]];
    }
    [_flowView reloadData];
  }

  /* With nothing selected the carousel stays where the user left it in
   * the folder, and starts at the first item of a folder newly shown. */
  index = [self indexOfFirstSelectedRow];
  if (index == NSNotFound) {
    index = otherFolder ? 0 : [_flowView selectedIndex];
  }
  [_flowView setSelectedIndex:index];
  _followingList = NO;

  [self showPicturesAroundIndex:index];
  [self showCaptionOfItemAtIndex:index];
}

/* A picture file shows what is in it, any other item its icon, drawn in
 * the middle of a square picture and standing on its bottom edge, where
 * the carousel puts the reflection. */
- (NSImage *)pictureForNode:(FSNode *)node
{
  NSImage *source = nil;
  NSString *extension = [[[node path] pathExtension] lowercaseString];
  NSBitmapImageRep *bitmap;
  NSImage *picture;
  NSSize size;
  CGFloat scale;
  NSRect drawn;

  if ([node isPlain] && [node fileSize] <= GWItemFlowMaxPictureFileSize &&
      [[NSImage imageFileTypes] containsObject:extension]) {
    source = AUTORELEASE([[NSImage alloc] initWithContentsOfFile:[node path]]);
  }
  if (source == nil || [source isValid] == NO) {
    source = [[FSNodeRep sharedInstance] iconOfSize:(int)GWItemFlowPictureSide forNode:node];
  }
  size = [source size];
  if (source == nil || size.width <= 0 || size.height <= 0) {
    return nil;
  }

  scale = MIN(GWItemFlowPictureSide / size.width, GWItemFlowPictureSide / size.height);
  drawn = NSMakeRect(floor((GWItemFlowPictureSide - size.width * scale) / 2), 0,
                     floor(size.width * scale), floor(size.height * scale));

  /* Drawn with the image focused, then read back: the carousel needs the
   * pixels in a bitmap of their own to make a texture of. */
  picture = [[NSImage alloc] initWithSize:NSMakeSize(GWItemFlowPictureSide, GWItemFlowPictureSide)];
  [picture lockFocus];
  [source drawInRect:drawn fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  bitmap = [[NSBitmapImageRep alloc]
      initWithFocusedViewRect:NSMakeRect(0, 0, GWItemFlowPictureSide, GWItemFlowPictureSide)];
  [picture unlockFocus];
  RELEASE(picture);
  if ([bitmap bitsPerSample] == 8 && [bitmap hasAlpha] && ![bitmap isPlanar] &&
      ([bitmap bitmapFormat] & NSAlphaFirstBitmapFormat) == 0) {
    GWViewerItemFlowSettlePicture([bitmap bitmapData], [bitmap pixelsHigh], [bitmap bytesPerRow],
                                  [bitmap bitsPerPixel] / 8);
  }

  picture = [[NSImage alloc] initWithSize:NSMakeSize(GWItemFlowPictureSide, GWItemFlowPictureSide)];
  [picture addRepresentation:bitmap];
  RELEASE(bitmap);
  return AUTORELEASE(picture);
}

/* ItemFlowViewDataSource */

- (NSUInteger)numberOfItemsInItemFlowView:(ItemFlowView *)view
{
  return [_nodes count];
}

- (NSImage *)itemFlowView:(ItemFlowView *)view imageAtIndex:(NSUInteger)index
{
  id picture;

  if (index >= [_nodes count]) {
    return nil;
  }
  picture = [_pictures objectAtIndex:index];
  if (picture == [NSNull null]) {
    picture = [self pictureForNode:[_nodes objectAtIndex:index]];
    if (picture == nil) {
      return nil;
    }
    [_pictures replaceObjectAtIndex:index withObject:picture];
  }
  return picture;
}

/* ItemFlowViewDelegate */

- (void)itemFlowView:(ItemFlowView *)view didSelectItemAtIndex:(NSUInteger)index
{
  NSArray *reps = [_listView reps];

  if (_followingList || index >= [reps count]) {
    return;
  }
  [self showPicturesAroundIndex:index];
  [self showCaptionOfItemAtIndex:index];
  /* The arrow keys then go on from the item browsed to, not from the one
   * last chosen in the list. */
  [[_listView selectionModel] selectOnly:[reps objectAtIndex:index]];
  [_listView selectReps:[NSArray arrayWithObject:[reps objectAtIndex:index]]];
  [_listView scrollSelectionToVisible];
}

@end
