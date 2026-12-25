/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOpenAnimation.h"
#import "GWImageDrawing.h"

BOOL GWOpenAnimationPlays(BOOL folder, BOOL committed)
{
  return committed && !folder;
}

/* The size, curves and length match the old application, measured on the
 * screen at scale factors 1 and 1.5: about 16 frames in 0.27 seconds, to
 * 4.375 times the icon. */
const NSTimeInterval GWOpenAnimationDuration = 0.27;
static const NSTimeInterval Frame = 1.0 / 60;
static const CGFloat Growth = 3.375;

/* Fast at first and slowing to a stop, so the picture leaps out of the
 * icon and settles. */
CGFloat GWOpenAnimationScale(CGFloat progress)
{
  CGFloat rest = 1 - progress;
  return 1 + Growth * (1 - rest * rest);
}

/* Fully opaque at first, fading slowly at both ends, so the leap is seen
 * before the picture thins out. */
CGFloat GWOpenAnimationAlpha(CGFloat progress)
{
  return (1 + cos(M_PI * progress)) / 2;
}

@interface GWOpenAnimationView : NSView
- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon;
- (void)setStart:(NSRect)start;
@end

@implementation GWOpenAnimationView {
  NSImage *_icon;
  NSRect _start;
  NSTimeInterval _began;
  NSTimer *_timer;
}

- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _icon = icon;
  }
  return self;
}

- (void)setStart:(NSRect)start
{
  _start = start;
}

- (BOOL)isOpaque
{
  return NO;
}

- (NSView *)hitTest:(NSPoint)point
{
  return nil;
}

- (void)begin
{
  _timer = [NSTimer timerWithTimeInterval:Frame
                                   target:self
                                 selector:@selector(step:)
                                 userInfo:nil
                                  repeats:YES];
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
  }
}

/* The clock starts at the first frame, not when the animation is asked
 * for: the open that follows keeps the main thread busy for a moment, and
 * the picture would otherwise first be seen already grown. */
- (CGFloat)progress
{
  if (_began == 0) {
    return 0;
  }
  return MIN(([NSDate timeIntervalSinceReferenceDate] - _began) / GWOpenAnimationDuration, 1);
}

- (void)step:(NSTimer *)timer
{
  if (_began == 0) {
    _began = [NSDate timeIntervalSinceReferenceDate];
  }
  if ([self progress] >= 1) {
    [_timer invalidate];
    _timer = nil;
    [self removeFromSuperview];
    return;
  }
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty
{
  CGFloat p = [self progress];
  CGFloat scale = GWOpenAnimationScale(p);
  NSRect grown = NSMakeRect(NSMidX(_start) - NSWidth(_start) * scale / 2,
                            NSMidY(_start) - NSHeight(_start) * scale / 2, NSWidth(_start) * scale,
                            NSHeight(_start) * scale);
  /* Fitted to the picture's own proportions, never stretched. */
  NSSize size = [_icon size];
  if (size.width > 0 && size.height > 0) {
    CGFloat fit = MIN(NSWidth(grown) / size.width, NSHeight(grown) / size.height);
    grown = NSMakeRect(NSMidX(grown) - size.width * fit / 2, NSMidY(grown) - size.height * fit / 2,
                       size.width * fit, size.height * fit);
  }
  GWDrawImageUpright(_icon, grown, GWOpenAnimationAlpha(p));
}

@end

BOOL GWReducedMotion(void)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  return [defaults boolForKey:@"GSReduceMotion"] ||
         ([defaults objectForKey:@"GSWindowAnimationEnabled"] != nil &&
          ![defaults boolForKey:@"GSWindowAnimationEnabled"]);
}

void GWAnimateOpening(NSImage *icon, NSRect rect, NSView *view)
{
  NSView *content = [[view window] contentView];
  if (icon == nil || content == nil || NSIsEmptyRect(rect) || GWReducedMotion()) {
    return;
  }
  /* Over the whole window, its toolbar too, as the old application draws
   * it: the toolbar is a sibling of the content view, not inside it. */
  NSView *frame = [content superview] != nil ? [content superview] : content;
  GWOpenAnimationView *overlay = [[GWOpenAnimationView alloc] initWithFrame:[frame bounds]
                                                                       icon:icon];
  [overlay setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [frame addSubview:overlay];
  /* Into the coordinates the overlay draws in, not its superview's: a
   * flipped content view (the Desktop's) has its y the other way up, and
   * the icon then grew from the mirror of its place. */
  [overlay setStart:[overlay convertRect:rect fromView:view]];
  [overlay begin];
}
