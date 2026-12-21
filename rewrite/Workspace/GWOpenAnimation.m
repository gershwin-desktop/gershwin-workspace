/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOpenAnimation.h"

BOOL GWOpenAnimationPlays(BOOL folder, BOOL committed)
{
  return committed && !folder;
}

static const NSTimeInterval Duration = 0.25;
static const NSTimeInterval Frame = 1.0 / 60;
static const CGFloat Growth = 1.0;
static const CGFloat StartAlpha = 0.7;

@interface GWOpenAnimationView : NSView
- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon start:(NSRect)start;
@end

@implementation GWOpenAnimationView {
  NSImage *_icon;
  NSRect _start;
  NSTimeInterval _began;
  NSTimer *_timer;
}

- (instancetype)initWithFrame:(NSRect)frame icon:(NSImage *)icon start:(NSRect)start
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _icon = icon;
    _start = start;
    _began = [NSDate timeIntervalSinceReferenceDate];
  }
  return self;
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

- (CGFloat)progress
{
  return MIN(([NSDate timeIntervalSinceReferenceDate] - _began) / Duration, 1);
}

- (void)step:(NSTimer *)timer
{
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
  CGFloat scale = 1 + Growth * p;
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
  [_icon drawInRect:grown
           fromRect:NSZeroRect
          operation:NSCompositeSourceOver
           fraction:StartAlpha * (1 - p)];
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
  NSRect start = [content convertRect:rect fromView:view];
  GWOpenAnimationView *overlay = [[GWOpenAnimationView alloc] initWithFrame:[content bounds]
                                                                       icon:icon
                                                                      start:start];
  [overlay setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [content addSubview:overlay];
  [overlay begin];
}
