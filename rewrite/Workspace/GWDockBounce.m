/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockBounce.h"
#import "GWDockWindowMatch.h"
#import <GWPlatform/GWGeometry.h>
#import <GWPlatform/GWWindowServer.h>
#include <math.h>

/* The figures of the earlier Workspace, measured frame by frame on the
 * screen: a hop every 0.9 s, 0.4 s in the air, 17 points high (26 pixels at
 * scale 1.5). */
const NSTimeInterval GWDockBouncePeriod = 0.9;
const NSTimeInterval GWDockBounceHopTime = 0.4;
const CGFloat GWDockBounceHeight = 17;
/* An application on a global menu bar may show no window at all; it gets
 * about two hops more once it announced itself. */
const NSTimeInterval GWDockBounceRegisteredGrace = 2;
/* Longer than any start that ends in a window, short enough that a launch
 * whose program never shows does not hop on for long. */
const NSTimeInterval GWDockBounceTimeout = 30;

CGFloat GWDockBounceLift(NSTimeInterval elapsed)
{
  if (elapsed < 0) {
    return 0;
  }
  NSTimeInterval phase = fmod(elapsed, GWDockBouncePeriod);
  if (phase >= GWDockBounceHopTime) {
    return 0;
  }
  /* A thrown body's arc: fast off the tile, slow at the top, fast back;
   * the measured hop follows it within a pixel. */
  double part = phase / GWDockBounceHopTime;
  return 4 * part * (1 - part) * GWDockBounceHeight;
}

NSRect GWDockBouncedRect(NSRect icon, CGFloat lift, NSInteger edge)
{
  switch (edge) {
    case GWScreenEdgeLeft:
      return NSOffsetRect(icon, lift, 0);
    case GWScreenEdgeRight:
      return NSOffsetRect(icon, -lift, 0);
    default:
      return NSOffsetRect(icon, 0, lift);
  }
}

BOOL GWDockBounceWindowShown(NSArray *windows, NSSet *processes, NSArray *names)
{
  for (GWClientWindow *window in windows) {
    if (!window.mapped || window.hidden || window.skipsTaskbar) {
      continue;
    }
    if (window.pid > 0 && [processes containsObject:@(window.pid)]) {
      return YES;
    }
    if ([names containsObject:GWFoldedWindowClass(window.windowClass)] ||
        [names containsObject:GWFoldedWindowClass(window.windowInstance)]) {
      return YES;
    }
  }
  return NO;
}

@implementation GWDockBounce {
  NSTimeInterval _start;
  /* When the icon comes to rest for good. */
  NSTimeInterval _end;
  BOOL _settled;
}

@synthesize start = _start;
@synthesize settled = _settled;

/* The first moment at or after time when the icon is at rest. */
- (NSTimeInterval)landingAt:(NSTimeInterval)time
{
  NSTimeInterval phase = fmod(MAX(time - _start, 0), GWDockBouncePeriod);
  return phase < GWDockBounceHopTime ? time + GWDockBounceHopTime - phase : time;
}

- (instancetype)initWithStart:(NSTimeInterval)start
{
  if ((self = [super init])) {
    _start = start;
    _end = [self landingAt:start + GWDockBounceTimeout];
  }
  return self;
}

- (void)handleEvent:(GWDockBounceEvent)event at:(NSTimeInterval)now
{
  switch (event) {
    case GWDockBounceEventRegistered:
      _end = MIN(_end, [self landingAt:now + GWDockBounceRegisteredGrace]);
      break;
    case GWDockBounceEventWindowShown:
      _settled = YES;
      _end = MIN(_end, [self landingAt:now]);
      break;
    case GWDockBounceEventEnded:
      _settled = YES;
      _end = MIN(_end, now);
      break;
  }
}

- (BOOL)isBouncingAt:(NSTimeInterval)now
{
  return now < _end;
}

- (CGFloat)liftAt:(NSTimeInterval)now
{
  return [self isBouncingAt:now] ? GWDockBounceLift(now - _start) : 0;
}

@end
