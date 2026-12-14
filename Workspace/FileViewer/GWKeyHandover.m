/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWKeyHandover.h"
#import <GNUstepGUI/GSDisplayServer.h>

const NSTimeInterval GWKeyHandoverTime = 1.0;

/* The window manager offering a window the focus: the backend turns its
 * WM_TAKE_FOCUS into this event, unless the window is already key. */
static BOOL isFocusOffer(NSEvent *event)
{
  return [event type] == NSAppKitDefined && [event subtype] == GSAppKitWindowFocusIn;
}

BOOL GWKeyHandoverEndsWithEvent(NSEvent *event)
{
  switch ([event type]) {
    case NSLeftMouseDown:
    case NSRightMouseDown:
    case NSOtherMouseDown:
      return YES;
    default:
      return NO;
  }
}

@interface GWKeyHandover : NSObject {
  NSWindow *replacement;
}
- (id)initWithWindow:(NSWindow *)window;
- (void)endLater;
- (void)end;
- (BOOL)refusesEvent:(NSEvent *)event forWindow:(NSWindow *)window;
@end

/* One handover at a time: a newer replacement is the one to keep key. */
static GWKeyHandover *currentHandover = nil;

@implementation GWKeyHandover

- (id)initWithWindow:(NSWindow *)window
{
  self = [super init];
  if (self) {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

    replacement = RETAIN(window);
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
    [self endLater];
    NSDebugLLog(@"Focus", @"Handing the key to %d", (int)[window windowNumber]);
  }
  return self;
}

- (void)dealloc
{
  RELEASE(replacement);
  [super dealloc];
}

/* The window manager is done once it has left the focus alone for a while.
 * Counted from its last offer to another window, so a slow one is waited
 * for as long as it takes. */
- (void)endLater
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(end) object:nil];
  [self performSelector:@selector(end) withObject:nil afterDelay:GWKeyHandoverTime];
}

- (void)end
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  if (currentHandover == self) {
    NSDebugLLog(@"Focus", @"Handover to %d ends", (int)[replacement windowNumber]);
    currentHandover = nil;
    RELEASE(self);
  }
}

- (void)reclaimKey
{
  if ([replacement isVisible] && [replacement isKeyWindow] == NO) {
    NSDebugLLog(@"Focus", @"Taking the key back for %d", (int)[replacement windowNumber]);
    [replacement makeKeyAndOrderFront:nil];
  }
}

/* Given back from outside this notification: making a window key while
 * another becomes key would interleave the two. */
- (void)reclaimKeyLater
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reclaimKey) object:nil];
  [self performSelector:@selector(reclaimKey) withObject:nil afterDelay:0];
}

- (BOOL)refusesEvent:(NSEvent *)event forWindow:(NSWindow *)window
{
  if (window == replacement || isFocusOffer(event) == NO ||
      [event windowNumber] != [window windowNumber] || [replacement isVisible] == NO ||
      [NSApp modalWindow] != nil) {
    return NO;
  }

  NSDebugLLog(@"Focus", @"Turning down the focus for %d, handing it to %d",
              (int)[window windowNumber], (int)[replacement windowNumber]);
  [self endLater];
  /* What taking the offer would have done, for the replacement. */
  if ([NSApp isActive] == NO) {
    [NSApp activateIgnoringOtherApps:YES];
  }
  if ([replacement isKeyWindow]) {
    /* Still key here; only the window manager moved the focus. */
    [GSServerForWindow(replacement) setinputfocus:(int)[replacement windowNumber]];
  }
  else {
    [replacement makeKeyAndOrderFront:nil];
  }
  return YES;
}

/* A window that does not turn the offer down took the key. */
- (void)windowDidBecomeKey:(NSNotification *)notification
{
  if (GWKeyHandoverEndsWithEvent([NSApp currentEvent])) {
    [self end];
  }
  else if ([notification object] != replacement) {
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

BOOL GWKeyHandoverRefusesEvent(NSWindow *window, NSEvent *event)
{
  if (currentHandover == nil) {
    return NO;
  }
  if (GWKeyHandoverEndsWithEvent(event)) {
    [currentHandover end];
    return NO;
  }
  return [currentHandover refusesEvent:event forWindow:window];
}
