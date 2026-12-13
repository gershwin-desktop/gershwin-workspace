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
 */
#include "GWKeyHandover.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static NSWindow *newWindow(CGFloat x)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(x, 100, 200, 150)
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

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSWindow *replacement;
  NSWindow *other;

  [NSApplication sharedApplication];
  replacement = newWindow(100);
  other = newWindow(400);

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

  PASS(GWKeyHandoverEndsWithEvent(mouseDownIn(other), replacement),
       "a click into another window is the user's choice and ends the handover");
  PASS(GWKeyHandoverEndsWithEvent(focusInOf(replacement), replacement),
       "the focus arriving at the replacement itself ends the handover");
  PASS(GWKeyHandoverEndsWithEvent(focusInOf(other), replacement) == NO,
       "the window manager focusing another window does not end it");

  runFor(GWKeyHandoverTime + 0.2);
  [replacement resignKeyWindow];
  [other makeKeyWindow];
  runFor(0.1);
  PASS([other isKeyWindow], "once the focus has settled, other windows take it as usual");

  [replacement close];
  [other close];
  [replacement release];
  [other release];
  [pool release];
  return 0;
}
