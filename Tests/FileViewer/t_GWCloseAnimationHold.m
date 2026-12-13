/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * A browser window is freed as it closes, which destroyed its X window
 * before the WindowManager could play the close animation on it: only
 * spatial windows, which live on, shrank into their icon.  Held instead,
 * the window was then kept until the user next touched Workspace, together
 * with its views.
 */
#include "GWCloseAnimationHold.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL freed = NO;

@interface ClosingWindow : NSWindow
@end

@implementation ClosingWindow
- (void)dealloc
{
  freed = YES;
  [super dealloc];
}
@end

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSToolbar *toolbar;
  ClosingWindow *window;
  NSRect frame;
  NSEvent *wake;

  [NSApplication sharedApplication];
  toolbar = [[[NSToolbar alloc] initWithIdentifier:@"t_GWCloseAnimationHold"] autorelease];
  window = [[ClosingWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                            styleMask:NSTitledWindowMask | NSClosableWindowMask
                                              backing:NSBackingStoreBuffered
                                                defer:NO];
  [window setReleasedWhenClosed:NO];
  [window setToolbar:toolbar];
  frame = [window frame];

  [window orderFront:nil];
  /* As the viewer does when its window is about to close. */
  GWHoldWindowThroughCloseAnimation(window);
  [window close];
  [window release];
  runFor(0.1);
  PASS(freed == NO, "a closed window lives on while its close animation plays");
  PASS([window toolbar] == toolbar && NSEqualRects([window frame], frame),
       "it keeps its toolbar and size until it is off the screen");

  runFor(GWCloseAnimationHoldTime + 0.2);
  PASS(freed, "it is let go once the animation is over");

  wake = [NSApp nextEventMatchingMask:NSApplicationDefinedMask
                            untilDate:[NSDate date]
                               inMode:NSDefaultRunLoopMode
                              dequeue:YES];
  PASS(wake != nil, "and the event loop is woken, so a window that an event of the wait still"
                    " holds is freed then and not at the next user input");

  [pool release];
  return 0;
}
