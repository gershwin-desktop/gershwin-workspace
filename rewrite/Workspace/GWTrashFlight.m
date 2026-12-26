/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrashFlight.h"
#import "GWImageDrawing.h"
#import "GWItemCollectionController.h"
#import "GWOpenAnimation.h"
#import "GWTrashFlightPath.h"
#import <GWPlatform/GWPlatform.h>

static const NSTimeInterval FlightDuration = 0.6;
static const NSTimeInterval FrameInterval = 1.0 / 60;
/* The most flight time one frame shows. */
static const NSTimeInterval LongestFrame = 4 * FrameInterval;
/* Samples of the curve that bound the overlay window. */
static const int BoundSamples = 24;

#pragma mark - Sources

@interface GWTrashFlightWindowSource : NSObject <GWTrashFlightSource>
@property (nonatomic, strong) id<GWTrashFlightWindow> owner;
@end

@implementation GWTrashFlightWindowSource

- (NSDictionary *)flightRectsForPaths:(NSArray *)paths
{
  NSWindow *window = [_owner window];
  NSMutableDictionary *rects = [NSMutableDictionary dictionary];
  BOOL onScreen = [window isVisible] && ![window isMiniaturized] &&
                  NSIntersectsRect([window frame], [[window screen] frame]);
  if (!onScreen) {
    return rects;
  }
  NSSet *wanted = [NSSet setWithArray:paths];
  for (GWItem *item in [[_owner collection] items]) {
    if ([wanted containsObject:item.path] && [_owner itemIsVisible:item]) {
      NSRect rect = [_owner screenRectOfPart:GWItemPartIcon forItem:item];
      if (!NSIsEmptyRect(rect)) {
        [rects setObject:[NSValue valueWithRect:rect] forKey:item.path];
      }
    }
  }
  return rects;
}

- (void)setFlyingPaths:(NSSet *)paths
{
  /* Only the icon layout hides its icons and their shared name label. */
  id layout = [_owner layout];
  if ([layout respondsToSelector:@selector(setFlyingPaths:)]) {
    [layout setFlyingPaths:paths];
  }
}

@end

id<GWTrashFlightSource> GWTrashFlightSourceForWindow(id<GWTrashFlightWindow> window)
{
  GWTrashFlightWindowSource *source = [[GWTrashFlightWindowSource alloc] init];
  source.owner = window;
  return source;
}

NSArray *GWTrashFlightPlan(NSArray *sources, NSArray *paths)
{
  NSMutableArray *plan = [NSMutableArray array];
  NSMutableArray *left = [paths mutableCopy];
  for (id<GWTrashFlightSource> source in sources) {
    if ([left count] == 0) {
      break;
    }
    NSDictionary *rects = [source flightRectsForPaths:left];
    if ([rects count] > 0) {
      [left removeObjectsInArray:[rects allKeys]];
      [plan addObject:@[ source, rects ]];
    }
  }
  return plan;
}

#pragma mark - The overlay (S-PLAT-312)

void GWTrashFlightPlace(NSRect icon, NSRect frame, CGFloat scale, NSRect *shape, NSRect *drawn)
{
  /* Pixels for the window server, points for the view: taking the pixels
   * for points put the icon scale times as far from the window's corner and
   * scale times as large, off its path and partly off the screen. */
  NSRect local = NSOffsetRect(icon, -NSMinX(frame), -NSMinY(frame));
  *shape =
      NSMakeRect(NSMinX(local), NSHeight(frame) - NSMaxY(local), NSWidth(local), NSHeight(local));
  *drawn = GWScaledRect(local, 1 / scale);
}

CGFloat GWTrashFlightProgress(GWTrashFlightClock *clock, NSTimeInterval now, BOOL shown)
{
  if (!shown) {
    return 0;
  }
  if (!clock->started) {
    clock->started = YES;
    clock->last = now;
    return 0;
  }
  /* A late frame (the run loop held mid-flight on a busy machine) moves
   * the icon on by a few frames only: counted by the time elapsed alone,
   * the flight landed unseen from halfway to the Trash. */
  clock->flown += MIN(now - clock->last, LongestFrame);
  clock->last = now;
  return (CGFloat)(clock->flown / FlightDuration);
}

@interface GWTrashFlightView : NSView
@property (nonatomic, copy) NSArray *images;
@property (nonatomic, copy) NSArray *rects; /* NSValue, view points */
@end

@implementation GWTrashFlightView

- (void)drawRect:(NSRect)dirty
{
  [[NSColor clearColor] set];
  NSRectFill(dirty);
  for (NSUInteger i = 0; i < [_rects count] && i < [_images count]; i++) {
    GWDrawImageUpright([_images objectAtIndex:i], [[_rects objectAtIndex:i] rectValue], 1);
  }
}

@end

@implementation GWTrashFlight {
  NSArray *_plan;
  NSArray *_starts; /* NSValue, screen */
  NSRect _target;
  NSWindow *_overlay;
  GWTrashFlightView *_view;
  NSTimer *_timer;
  GWTrashFlightClock _clock;
  BOOL _arrived;
  /* The flight keeps itself until it has landed. */
  GWTrashFlight *_keepAlive;
}

+ (void)flyPaths:(NSArray *)paths fromSources:(NSArray *)sources toRect:(NSRect)target
{
  if (NSIsEmptyRect(target) || [paths count] == 0 || GWReducedMotion()) {
    return;
  }
  NSArray *plan = GWTrashFlightPlan(sources, paths);
  if ([plan count] == 0) {
    return;
  }
  [[[self alloc] init] flyPlan:plan toRect:target];
}

- (void)flyPlan:(NSArray *)plan toRect:(NSRect)target
{
  NSMutableArray *starts = [NSMutableArray array];
  NSMutableArray *images = [NSMutableArray array];
  NSRect bounds = target;
  for (NSArray *step in plan) {
    NSDictionary *rects = [step lastObject];
    for (NSString *path in rects) {
      NSRect start = [[rects objectForKey:path] rectValue];
      [starts addObject:[rects objectForKey:path]];
      [images addObject:GWIconForItem([GWItem itemAtPath:path], NSWidth(start))
                            ?: [[NSImage alloc] initWithSize:start.size]];
      for (int i = 0; i <= BoundSamples; i++) {
        bounds =
            NSUnionRect(bounds, GWTrashFlightRectAtTime(start, target, (CGFloat)i / BoundSamples));
      }
    }
    [[step firstObject] setFlyingPaths:[NSSet setWithArray:[rects allKeys]]];
  }
  _plan = plan;
  _starts = starts;
  _target = target;
  bounds = NSIntegralRect(NSInsetRect(bounds, -2, -2));
  _overlay = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
                                         styleMask:NSBorderlessWindowMask
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
  /* The icons' rectangles are device pixels, as a window's frame is; a
   * content rectangle would take the size for points (S-PLAT-206). */
  [_overlay setFrame:bounds display:NO];
  [_overlay setReleasedWhenClosed:NO];
  [_overlay setLevel:NSScreenSaverWindowLevel];
  [_overlay setIgnoresMouseEvents:YES];
  [_overlay setBackgroundColor:[NSColor clearColor]];
  [_overlay setOpaque:NO];
  [_overlay setHasShadow:NO];
  /* Before it is first shown: a managed window would get a drop shadow
   * around its whole rectangle, the bounds of the flight path. */
  GWWindowServer *server = [GWWindowServer sharedServer];
  [server setType:GWWindowTypeOverlay forWindow:[server windowIDForWindow:_overlay]];
  _view = [[GWTrashFlightView alloc] initWithFrame:[[_overlay contentView] frame]];
  _view.images = images;
  [_overlay setContentView:_view];
  _keepAlive = self;
  _clock = (GWTrashFlightClock){ 0 };
  /* Shaped before the first display: unshaped, the whole window would
   * show for a moment. */
  [self step:nil];
  [_overlay orderFront:nil];
  /* The window is on the server before the first frame starts the clock. */
  [server synchronize];
  _timer = [NSTimer timerWithTimeInterval:FrameInterval
                                   target:self
                                 selector:@selector(step:)
                                 userInfo:nil
                                  repeats:YES];
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
  }
}

- (void)step:(NSTimer *)timer
{
  /* The icons are shown on the Trash for a frame before they go, so the
   * flight is seen to arrive. */
  if (_arrived) {
    [self land];
    return;
  }
  CGFloat t = GWTrashFlightProgress(&_clock, [NSDate timeIntervalSinceReferenceDate], timer != nil);
  if (t >= 1) {
    t = 1;
    _arrived = YES;
  }
  NSRect frame = [_overlay frame];
  CGFloat scale = [_overlay userSpaceScaleFactor] > 0 ? [_overlay userSpaceScaleFactor] : 1;
  NSMutableArray *local = [NSMutableArray array];
  NSMutableArray *pixels = [NSMutableArray array];
  for (NSValue *start in _starts) {
    NSRect shape, drawn;
    GWTrashFlightPlace(GWTrashFlightRectAtTime([start rectValue], _target, t), frame, scale, &shape,
                       &drawn);
    [local addObject:[NSValue valueWithRect:drawn]];
    [pixels addObject:[NSValue valueWithRect:shape]];
  }
  /* The icons shrink as they go, so the shape follows every frame. */
  GWWindowServer *server = [GWWindowServer sharedServer];
  [server setShapeRects:pixels forWindow:[server windowIDForWindow:_overlay]];
  _view.rects = local;
  [_view setNeedsDisplay:YES];
}

- (void)land
{
  [_timer invalidate];
  _timer = nil;
  [_overlay orderOut:nil];
  [_overlay close];
  for (NSArray *step in _plan) {
    [[step firstObject] setFlyingPaths:nil];
  }
  _keepAlive = nil;
}

@end
