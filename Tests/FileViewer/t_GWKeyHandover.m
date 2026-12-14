/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * Switching a folder window between Browsing and Spatial replaces the key
 * window with a new one.  The old window still held the keyboard focus as
 * it went, so the application lost it, and the window manager handed it to
 * whichever window it liked - at times the Desktop, which then took Select
 * All and Duplicate meant for the folder.
 *
 * Taking the key back once another window had it left a moment in which a
 * menu command went to that window, and the focus reaching the replacement
 * did not mean the window manager was done: its choice for the window that
 * went away can come after it.  The windows of Workspace now turn such an
 * offer down as it arrives.
 */
#include "GWKeyHandover.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Asks the handover about every event, as the windows of Workspace do. */
@interface TestWindow : NSWindow {
@public
  unsigned timesKey;
}
@end

@implementation TestWindow
- (void)sendEvent:(NSEvent *)event
{
  if (GWKeyHandoverRefusesEvent(self, event) == NO) {
    [super sendEvent:event];
  }
}

- (void)becomeKeyWindow
{
  timesKey++;
  [super becomeKeyWindow];
}
@end

static NSWindow *newWindow(CGFloat x)
{
  NSWindow *window = [[TestWindow alloc] initWithContentRect:NSMakeRect(x, 100, 200, 150)
                                                   styleMask:NSTitledWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];

  [window setReleasedWhenClosed:NO];
  [window orderFront:nil];
  return window;
}

static NSEvent *mouseDownIn(NSWindow *window)
{
  return [NSEvent mouseEventWithType:NSLeftMouseDown
                            location:NSMakePoint(10, 10)
                       modifierFlags:0
                           timestamp:0
                        windowNumber:[window windowNumber]
                             context:nil
                         eventNumber:0
                          clickCount:1
                            pressure:1];
}

static NSEvent *focusInOf(NSWindow *window)
{
  return [NSEvent otherEventWithType:NSAppKitDefined
                            location:NSZeroPoint
                       modifierFlags:0
                           timestamp:0
                        windowNumber:[window windowNumber]
                             context:nil
                             subtype:GSAppKitWindowFocusIn
                               data1:0
                               data2:0];
}

/* Delivers @p event as the application does, so it is the current event. */
static void deliver(NSEvent *event)
{
  NSEvent *next;

  [NSApp postEvent:event atStart:YES];
  next = [NSApp nextEventMatchingMask:NSAnyEventMask
                            untilDate:[NSDate distantPast]
                               inMode:NSDefaultRunLoopMode
                              dequeue:YES];
  [NSApp sendEvent:next];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSWindow *replacement;
  TestWindow *other;

  [NSApplication sharedApplication];
  /* The application follows the key window from here on: before, every
   * window that was ever made key stays key. */
  [NSApp finishLaunching];
  [NSApp activateIgnoringOtherApps:YES];
  replacement = newWindow(100);
  other = (TestWindow *)newWindow(400);

  [replacement makeKeyWindow];
  GWHandKeyTo(replacement);
  /* The focus leaves the application with the closing window, and the
   * window manager gives it to another one. */
  [replacement resignKeyWindow];
  [other makeKeyWindow];
  runFor(0.1);
  PASS([replacement isKeyWindow],
       "a window that took over from the key window gets the focus back from"
       " the one the window manager gave it to");

  PASS(GWKeyHandoverEndsWithEvent(mouseDownIn(other)),
       "a click into another window is the user's choice and ends the handover");
  PASS(GWKeyHandoverEndsWithEvent(focusInOf(replacement)) == NO,
       "the focus reaching the replacement does not end it: the window manager"
       " may still pass on the focus of the window that went away");
  PASS(GWKeyHandoverEndsWithEvent(focusInOf(other)) == NO,
       "the window manager focusing another window does not end it");

  other->timesKey = 0;
  deliver(focusInOf(other));
  PASS([replacement isKeyWindow] && other->timesKey == 0,
       "a window the window manager offers the focus to turns it down, without"
       " being key for a moment, in which a menu command would go to it");

  deliver(focusInOf(replacement));
  deliver(focusInOf(other));
  PASS([replacement isKeyWindow] && other->timesKey == 0,
       "an offer that comes after the focus has reached the replacement is"
       " turned down as well");

  runFor(GWKeyHandoverTime * 0.7);
  deliver(focusInOf(other));
  runFor(GWKeyHandoverTime * 0.7);
  deliver(focusInOf(other));
  PASS([replacement isKeyWindow] && other->timesKey == 0,
       "the handover lasts while the window manager is still offering the"
       " focus elsewhere");

  runFor(GWKeyHandoverTime + 0.2);
  deliver(focusInOf(other));
  PASS([other isKeyWindow], "once the focus has settled, other windows take it as usual");

  [replacement makeKeyWindow];
  GWHandKeyTo(replacement);
  deliver(mouseDownIn(other));
  deliver(focusInOf(other));
  PASS([other isKeyWindow], "after a click, the window manager's offer is taken");

  [replacement close];
  [other close];
  [replacement release];
  [other release];
  [pool release];
  return 0;
}
