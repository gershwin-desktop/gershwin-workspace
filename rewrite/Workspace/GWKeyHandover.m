/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWKeyHandover.h"

/* Long enough for the manager's focus offers to the closing window to have
 * come and gone, short enough that a deliberate click on another window is
 * not ignored for noticeable time. */
static const NSTimeInterval DefaultQuietInterval = 0.5;
static const NSTimeInterval DefaultLongestHandover = 2;

@implementation GWKeyHandover {
  __weak id _taker;
  BOOL _inForce;
  NSTimeInterval _lastOffer;
  NSTimeInterval _began;
}

+ (GWKeyHandover *)sharedHandover
{
  static GWKeyHandover *shared;
  if (shared == nil) {
    shared = [[GWKeyHandover alloc] init];
  }
  return shared;
}

+ (NSTimeInterval)now
{
  return [NSDate timeIntervalSinceReferenceDate];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _quietInterval = DefaultQuietInterval;
    _longestHandover = DefaultLongestHandover;
  }
  return self;
}

- (void)beginForTaker:(id)taker at:(NSTimeInterval)now
{
  _taker = taker;
  _inForce = taker != nil;
  _lastOffer = now;
  _began = now;
}

- (void)end
{
  _inForce = NO;
  _taker = nil;
}

- (void)noteKeyWindow:(id)window
{
  if (_inForce && window != _taker) {
    [self end];
  }
}

- (BOOL)refusesOfferTo:(id)window at:(NSTimeInterval)now
{
  if (!_inForce) {
    return NO;
  }
  if (now - _lastOffer >= _quietInterval || now - _began >= _longestHandover) {
    [self end];
    return NO;
  }
  if (window == _taker) {
    return NO;
  }
  _lastOffer = now;
  return YES;
}

@end

@implementation GWViewerWindow

- (void)sendEvent:(NSEvent *)event
{
  GWKeyHandover *handover = [GWKeyHandover sharedHandover];
  NSEventType type = [event type];
  /* A press is the user choosing this window, which no handover overrides. */
  if (type == NSLeftMouseDown || type == NSRightMouseDown || type == NSOtherMouseDown) {
    [handover end];
  }
  /* The window manager's focus offer arrives as this event; the toolkit
   * would make the window key from it, so a refused offer stops here. */
  if (type == NSAppKitDefined && [event subtype] == GSAppKitWindowFocusIn &&
      [handover refusesOfferTo:self at:[GWKeyHandover now]]) {
    return;
  }
  [super sendEvent:event];
}

- (void)makeKeyWindow
{
  [[GWKeyHandover sharedHandover] noteKeyWindow:self];
  [super makeKeyWindow];
}

@end
