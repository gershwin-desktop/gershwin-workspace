/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWKeyHandover.h"

const NSTimeInterval GWKeyHandoverTime = 1.0;

BOOL GWKeyHandoverEndsWithEvent(NSEvent *event, NSWindow *replacement)
{
  switch ([event type])
    {
      case NSLeftMouseDown:
      case NSRightMouseDown:
      case NSOtherMouseDown:
        return YES;
      case NSAppKitDefined:
        return [event subtype] == GSAppKitWindowFocusIn
               && [event windowNumber] == [replacement windowNumber];
      default:
        return NO;
    }
}

@interface GWKeyHandover : NSObject
{
  NSWindow *replacement;
}
- (id)initWithWindow:(NSWindow *)window;
- (void)end;
@end

/* One handover at a time: a newer replacement is the one to keep key. */
static GWKeyHandover *currentHandover = nil;

@implementation GWKeyHandover

- (id)initWithWindow:(NSWindow *)window
{
  self = [super init];
  if (self)
    {
      NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

      replacement = RETAIN (window);
      [nc addObserver:self
             selector:@selector(windowDidBecomeKey:)
                 name:NSWindowDidBecomeKeyNotification
               object:nil];
      [nc addObserver:self
             selector:@selector(applicationDidResignActive:)
                 name:NSApplicationDidResignActiveNotification
               object:NSApp];
      [nc addObserver:self
             selector:@selector(replacementWillClose:)
                 name:NSWindowWillCloseNotification
               object:window];
      [self performSelector:@selector(end) withObject:nil afterDelay:GWKeyHandoverTime];
    }
  return self;
}

- (void)dealloc
{
  RELEASE (replacement);
  [super dealloc];
}

- (void)end
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  if (currentHandover == self)
    {
      currentHandover = nil;
      RELEASE (self);
    }
}

- (void)reclaimKey
{
  if ([replacement isVisible] && [replacement isKeyWindow] == NO)
    {
      [replacement makeKeyAndOrderFront:nil];
    }
}

/* Given back from outside this notification: making a window key while
 * another becomes key would interleave the two. */
- (void)reclaimKeyLater
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(reclaimKey)
                                             object:nil];
  [self performSelector:@selector(reclaimKey) withObject:nil afterDelay:0];
}

- (void)windowDidBecomeKey:(NSNotification *)notification
{
  if (GWKeyHandoverEndsWithEvent([NSApp currentEvent], replacement))
    {
      [self end];
    }
  else if ([notification object] != replacement)
    {
      [self reclaimKeyLater];
    }
}

- (void)applicationDidResignActive:(NSNotification *)notification
{
  [self reclaimKeyLater];
}

- (void)replacementWillClose:(NSNotification *)notification
{
  [self end];
}

@end

void GWHandKeyTo(NSWindow *window)
{
  [currentHandover end];
  currentHandover = [[GWKeyHandover alloc] initWithWindow:window];
}
