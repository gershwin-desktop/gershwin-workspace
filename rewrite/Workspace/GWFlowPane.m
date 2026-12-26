/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFlowPane.h"
#import "GWImageDrawing.h"
#import "GWLayoutHost.h"
#import <GWCore/GWItem.h>
#import <ItemFlow/ItemFlow.h>

/* The strip under the carousel holds the name, the kind and the scroller,
 * measured from the pane's bottom edge as the earlier Workspace has them. */
static const CGFloat StripHeight = 62;
static const CGFloat NameBottom = 42;
static const CGFloat KindBottom = 26;
static const CGFloat LabelHeight = 16;
static const CGFloat ScrollerBottom = 4;
static const CGFloat ScrollerHeight = 11;
static const CGFloat ScrollerShare = 0.64;
/* The divider is the black edge under the scroller: thin to the eye, a
 * few points to grab. */
static const CGFloat DividerGrip = 4;
/* The framework draws square pictures; Workspace hands them over at this
 * size, the item standing on the bottom edge. */
static const CGFloat PictureSize = 256;
/* Only the items around the front one get pictures: the others are too
 * far to the side to be seen, and a big folder would make thousands. */
static const NSUInteger PictureReach = 15;

@interface GWFlowPane () <ItemFlowViewDataSource, ItemFlowViewDelegate>
- (void)openFrontItem;
- (void)carouselDidDrawFirst;
- (void)passKeyDown:(NSEvent *)event;
- (void)scrubToFraction:(CGFloat)fraction;
- (void)dividerAskedForHeight:(CGFloat)height done:(BOOL)done;
- (NSUInteger)itemCount;
- (NSUInteger)frontIndex;
@end

#pragma mark - Carousel

/* The framework's carousel turns on a click to either side, on the arrow
 * keys and the wheel; Workspace adds the double click that opens and hands
 * every other key to the list (S-VIEW-344). */
@interface GWItemFlowView : ItemFlowView
@property (nonatomic, weak) GWFlowPane *pane;
@end

@implementation GWItemFlowView {
  BOOL _drawn;
}

- (void)drawRect:(NSRect)dirty
{
  [super drawRect:dirty];
  if (!_drawn) {
    _drawn = YES;
    [_pane carouselDidDrawFirst];
  }
}

- (BOOL)inFront:(NSPoint)point
{
  /* The framework turns on the outer thirds; the middle one is the front
   * item's. */
  CGFloat width = NSWidth([self bounds]);
  return point.x >= width * 0.35 && point.x <= width * 0.65;
}

/* A click turns the carousel also when it brings the window forward,
 * as a click on a row selects it. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  if ([event clickCount] >= 2 && [self inFront:point]) {
    [_pane openFrontItem];
    return;
  }
  [super mouseDown:event];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *chars = [event charactersIgnoringModifiers];
  unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
  if (c == NSLeftArrowFunctionKey || c == NSRightArrowFunctionKey) {
    [super keyDown:event];
    return;
  }
  [_pane passKeyDown:event];
}

@end

#pragma mark - Scroller

/* A dark scroller through the items, as wide as most of the pane. */
@interface GWFlowScroller : NSView
@property (nonatomic, weak) GWFlowPane *pane;
@end

@implementation GWFlowScroller

- (NSRect)knobRect
{
  NSRect bounds = NSInsetRect([self bounds], 1, 1);
  NSUInteger count = [_pane itemCount];
  if (count == 0) {
    return NSZeroRect;
  }
  CGFloat width = MAX(NSHeight(bounds) * 2, NSWidth(bounds) / count);
  CGFloat travel = NSWidth(bounds) - width;
  CGFloat t = count > 1 ? (CGFloat)[_pane frontIndex] / (count - 1) : 0;
  return NSMakeRect(round(NSMinX(bounds) + travel * t), NSMinY(bounds), width, NSHeight(bounds));
}

- (void)drawRect:(NSRect)dirty
{
  NSRect track = NSInsetRect([self bounds], 0.5, 0.5);
  CGFloat radius = NSHeight(track) / 2;
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:track xRadius:radius yRadius:radius];
  [[NSColor colorWithCalibratedWhite:0.12 alpha:1] setFill];
  [path fill];
  [[NSColor colorWithCalibratedWhite:0.38 alpha:1] setStroke];
  [path stroke];
  NSRect knob = [self knobRect];
  if (NSIsEmptyRect(knob)) {
    return;
  }
  knob = NSInsetRect(knob, 0.5, 0.5);
  radius = NSHeight(knob) / 2;
  path = [NSBezierPath bezierPathWithRoundedRect:knob xRadius:radius yRadius:radius];
  [[NSColor colorWithCalibratedWhite:0.52 alpha:1] setFill];
  [path fill];
  [[NSColor colorWithCalibratedWhite:0.72 alpha:1] setStroke];
  [path stroke];
}

- (void)scrubAt:(NSPoint)point grab:(CGFloat)grab
{
  NSRect bounds = NSInsetRect([self bounds], 1, 1);
  CGFloat width = NSWidth([self knobRect]);
  CGFloat travel = NSWidth(bounds) - width;
  if (travel <= 0) {
    return;
  }
  [_pane scrubToFraction:(point.x - grab - NSMinX(bounds)) / travel];
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  NSRect knob = [self knobRect];
  /* A press on the knob keeps the place it was taken at; on the track the
   * knob's middle jumps there. */
  CGFloat grab = NSPointInRect(point, knob) ? point.x - NSMinX(knob) : NSWidth(knob) / 2;
  [self scrubAt:point grab:grab];
  for (;;) {
    NSEvent *next =
        [[self window] nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask];
    [self scrubAt:[self convertPoint:[next locationInWindow] fromView:nil] grab:grab];
    if ([next type] == NSLeftMouseUp) {
      return;
    }
    [[self window] displayIfNeeded];
  }
}

@end

#pragma mark - Divider

/* The edge between the pane and the list; dragging it sets the pane's
 * height (S-VIEW-381). */
@interface GWFlowDivider : NSView
@property (nonatomic, weak) GWFlowPane *pane;
@end

@implementation GWFlowDivider

- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor blackColor] set];
  NSRectFill(dirty);
  /* A thin line marks the edge against the list's header. */
  [[NSColor colorWithCalibratedWhite:0.25 alpha:1] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth([self bounds]), 1));
}

- (void)resetCursorRects
{
  [self addCursorRect:[self bounds] cursor:[NSCursor resizeUpDownCursor]];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  NSView *above = [_pane superview];
  /* The pane's top stays; the height is what lies between it and the
   * pointer, less where in the grip the press was. */
  CGFloat top = NSMaxY([_pane frame]);
  CGFloat grab = [self convertPoint:[event locationInWindow] fromView:nil].y;
  NSEvent *current = event;
  for (;;) {
    NSPoint point = [above convertPoint:[current locationInWindow] fromView:nil];
    BOOL done = [current type] == NSLeftMouseUp;
    [_pane dividerAskedForHeight:top - point.y + grab done:done];
    if (done) {
      return;
    }
    /* Live: the window does not draw while this loop has the events. */
    [[self window] displayIfNeeded];
    current = [[self window] nextEventMatchingMask:NSLeftMouseDraggedMask | NSLeftMouseUpMask];
  }
}

@end

#pragma mark - Pane

@implementation GWFlowPane {
  GWItemFlowView *_flow;
  GWFlowScroller *_scroller;
  GWFlowDivider *_divider;
  NSArray *_items;
  /* Icon -> the picture made of it: icons are shared by kind, so are the
   * pictures, and the framework skips a picture it already holds. */
  NSMapTable *_pictures;
  /* The same, dimmed, for cut items and those of a running operation
   * (S-OPS-007a), and which of the items are drawn so. */
  NSMapTable *_dimmedPictures;
  NSIndexSet *_dimmed;
  /* Set while the pane follows the selection, so that the turn it makes
   * is not reported as the user's. */
  BOOL _following;
  BOOL _drawn;
  BOOL _loaded;
  /* The item the selection wants in front; kept until the items are
   * loaded into the framework, which cannot turn to an item before. */
  GWItem *_wanted;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self == nil) {
    return nil;
  }
  _items = @[];
  _pictures = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory |
                                                 NSPointerFunctionsObjectPointerPersonality
                                    valueOptions:NSPointerFunctionsStrongMemory];
  _dimmedPictures = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory |
                                                       NSPointerFunctionsObjectPointerPersonality
                                          valueOptions:NSPointerFunctionsStrongMemory];
  _dimmed = [NSIndexSet indexSet];
  _flow = [[GWItemFlowView alloc] initWithFrame:NSMakeRect(0, StripHeight, 100, 100)];
  _flow.pane = self;
  [_flow setDataSource:self];
  [_flow setDelegate:self];
  [self addSubview:_flow];
  _scroller = [[GWFlowScroller alloc] initWithFrame:NSMakeRect(0, 0, 100, ScrollerHeight)];
  _scroller.pane = self;
  [self addSubview:_scroller];
  _divider = [[GWFlowDivider alloc] initWithFrame:NSMakeRect(0, 0, 100, DividerGrip)];
  _divider.pane = self;
  [self addSubview:_divider];
  [self layoutParts];
  return self;
}

- (void)dealloc
{
  [_flow setDataSource:nil];
  [_flow setDelegate:nil];
}

- (BOOL)isOpaque
{
  return YES;
}

- (void)layoutParts
{
  NSRect bounds = [self bounds];
  CGFloat width = NSWidth(bounds);
  CGFloat strip = MIN(StripHeight, NSHeight(bounds));
  [_flow setFrame:NSMakeRect(0, strip, width, MAX(NSHeight(bounds) - strip, 0))];
  CGFloat scrollerWidth = round(width * ScrollerShare);
  [_scroller setFrame:NSMakeRect(round((width - scrollerWidth) / 2), ScrollerBottom, scrollerWidth,
                                 ScrollerHeight)];
  [_divider setFrame:NSMakeRect(0, 0, width, DividerGrip)];
  [[self window] invalidateCursorRectsForView:_divider];
  /* The labels move with the bottom edge, and the carousel is framed
   * anew for its height. */
  [self setNeedsDisplay:YES];
  [_flow setNeedsDisplay:YES];
}

- (void)resizeSubviewsWithOldSize:(NSSize)size
{
  [self layoutParts];
}

- (void)setFrame:(NSRect)frame
{
  [super setFrame:frame];
  [self layoutParts];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor blackColor] set];
  NSRectFill(dirty);
  GWItem *item = self.frontItem;
  if (item == nil) {
    return;
  }
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  [centred setLineBreakMode:NSLineBreakByTruncatingMiddle];
  CGFloat width = NSWidth([self bounds]);
  [item.displayName drawInRect:NSMakeRect(8, NameBottom, width - 16, LabelHeight)
                withAttributes:@{
                  NSFontAttributeName : [NSFont boldSystemFontOfSize:12],
                  NSForegroundColorAttributeName : [NSColor whiteColor],
                  NSParagraphStyleAttributeName : centred
                }];
  [(item.kindDescription ?: @"") drawInRect:NSMakeRect(8, KindBottom, width - 16, LabelHeight)
                             withAttributes:@{
                               NSFontAttributeName : [NSFont systemFontOfSize:11],
                               NSForegroundColorAttributeName :
                                   [NSColor colorWithCalibratedWhite:0.65 alpha:1],
                               NSParagraphStyleAttributeName : centred
                             }];
}

/* The toolkit places the carousel's GL subwindow where the view is when
 * it first draws, and follows the view's moves only from then on: a
 * context made earlier (loading items makes one) would leave the picture
 * where the view was before the window was laid out.  So the items are
 * loaded once it has drawn. */
- (void)carouselDidDrawFirst
{
  _drawn = YES;
  [self performSelector:@selector(reload) withObject:nil afterDelay:0];
}

- (void)viewWillMoveToWindow:(NSWindow *)window
{
  [super viewWillMoveToWindow:window];
  /* The subwindow goes with the pane, at once. */
  if (window == nil) {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    /* The framework retries pictures later; out of a window it would make
     * a new context there is no subwindow for. */
    [NSObject cancelPreviousPerformRequestsWithTarget:_flow];
    [_flow clearGLContext];
  }
}

#pragma mark Items

- (NSUInteger)itemCount
{
  return [_items count];
}

- (NSUInteger)frontIndex
{
  NSUInteger index = [_flow selectedIndex];
  return index < [_items count] ? index : 0;
}

- (GWItem *)frontItem
{
  return [_items count] > 0 ? [_items objectAtIndex:[self frontIndex]] : nil;
}

- (void)reload
{
  _loaded = YES;
  [_flow reloadData];
  [self turnToWanted];
}

- (void)turnToWanted
{
  if (!_loaded || _wanted == nil) {
    [self frontChanged];
    return;
  }
  NSUInteger index = [_items indexOfObjectIdenticalTo:_wanted];
  if (index == NSNotFound) {
    index = [[_items valueForKey:@"identity"] indexOfObject:_wanted.identity];
  }
  /* An item that is gone, as in another folder, leaves the first in
   * front. */
  if (index == NSNotFound) {
    _wanted = nil;
    index = 0;
  }
  if (index != [_flow selectedIndex]) {
    _following = YES;
    [_flow setSelectedIndex:index];
    _following = NO;
  }
  [self frontChanged];
}

- (void)setItems:(NSArray *)items frontItem:(GWItem *)front
{
  items = items ?: @[];
  /* Without a selection the carousel stays where it is. */
  if (front != nil) {
    _wanted = front;
  }
  NSIndexSet *dimmed =
      [items indexesOfObjectsPassingTest:^BOOL(GWItem *item, NSUInteger i, BOOL *stop) {
        return item.dimmed;
      }];
  if (![items isEqualToArray:_items]) {
    _items = [items copy];
    _dimmed = dimmed;
    _loaded = NO;
    if (_drawn) {
      [self reload];
      return;
    }
  }
  else if (![dimmed isEqualToIndexSet:_dimmed]) {
    /* Only the pictures that dimmed or came back are made again. */
    NSMutableIndexSet *turned = [dimmed mutableCopy];
    [turned addIndexes:_dimmed];
    _dimmed = dimmed;
    if (_loaded) {
      [_flow updateTexturesForIndices:turned];
    }
  }
  [self turnToWanted];
}

/* Labels, scroller and the pictures around the item in front. */
- (void)frontChanged
{
  [self setNeedsDisplay:YES];
  [_scroller setNeedsDisplay:YES];
  NSUInteger count = [_items count];
  if (count == 0 || !_loaded) {
    return;
  }
  NSUInteger front = [self frontIndex];
  NSUInteger first = front > PictureReach ? front - PictureReach : 0;
  NSUInteger last = MIN(front + PictureReach, count - 1);
  /* The front picture first: the framework uploads a few per turn. */
  [_flow updateTexturesForIndices:[NSIndexSet indexSetWithIndex:front]];
  [_flow updateTexturesForIndices:[NSIndexSet
                                      indexSetWithIndexesInRange:NSMakeRange(first,
                                                                             last - first + 1)]];
}

- (NSImage *)pictureOfIcon:(NSImage *)icon dimmed:(BOOL)dimmed
{
  NSMapTable *pictures = dimmed ? _dimmedPictures : _pictures;
  NSImage *picture = [pictures objectForKey:icon];
  if (picture != nil) {
    return picture;
  }
  /* A bitmap with a transparent background, the form the framework turns
   * into a texture. */
  NSRect rect = NSMakeRect(0, 0, PictureSize, PictureSize);
  NSImage *canvas = [[NSImage alloc] initWithSize:rect.size];
  [canvas lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(rect, NSCompositeCopy);
  GWDrawImageUpright(icon, rect, dimmed ? 0.4 : 1.0);
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:rect];
  [canvas unlockFocus];
  picture = [[NSImage alloc] initWithSize:rect.size];
  [picture addRepresentation:rep];
  [pictures setObject:picture forKey:icon];
  return picture;
}

#pragma mark Framework

- (NSUInteger)numberOfItemsInItemFlowView:(ItemFlowView *)view
{
  return [_items count];
}

- (NSImage *)itemFlowView:(ItemFlowView *)view imageAtIndex:(NSUInteger)index
{
  if (index >= [_items count]) {
    return nil;
  }
  GWItem *item = [_items objectAtIndex:index];
  return [self pictureOfIcon:GWIconForItem(item, PictureSize) dimmed:item.dimmed];
}

- (void)itemFlowView:(ItemFlowView *)view didSelectItemAtIndex:(NSUInteger)index
{
  [self frontChanged];
  if (!_following && index < [_items count]) {
    [_delegate flowPane:self didBringItemToFront:[_items objectAtIndex:index]];
  }
}

#pragma mark Parts

- (void)openFrontItem
{
  GWItem *item = self.frontItem;
  if (item != nil) {
    [_delegate flowPane:self openItem:item];
  }
}

- (void)passKeyDown:(NSEvent *)event
{
  [_delegate flowPane:self passKeyDown:event];
}

- (void)scrubToFraction:(CGFloat)fraction
{
  NSUInteger count = [_items count];
  if (count == 0) {
    return;
  }
  fraction = MIN(MAX(fraction, 0), 1);
  [_flow setSelectedIndex:(NSUInteger)round(fraction * (count - 1))];
}

- (void)dividerAskedForHeight:(CGFloat)height done:(BOOL)done
{
  [_delegate flowPane:self dividerAskedForHeight:height done:done];
}

@end
