/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * A browser window is freed as it closes, which destroyed its X window
 * before the WindowManager could play the close animation on it: only
 * spatial windows, which live on, shrank into their icon.
 */
#include "GWCloseAnimationHold.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

static BOOL freed = NO;

@interface ClosingWindow : NSObject
@end

@implementation ClosingWindow
- (void)dealloc
{
  freed = YES;
  [super dealloc];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  ClosingWindow *window = [ClosingWindow new];

  GWHoldWindowThroughCloseAnimation(window);
  [window release];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  PASS(freed == NO, "a closed window lives on while its close animation plays");
  [[NSRunLoop currentRunLoop]
      runUntilDate:[NSDate dateWithTimeIntervalSinceNow:GWCloseAnimationHoldTime + 0.2]];
  PASS(freed, "it is let go once the animation is over");

  {
    NSWindow *win;
    NSToolbar *toolbar =
        [[[NSToolbar alloc] initWithIdentifier:@"t_GWCloseAnimationHold"] autorelease];
    NSRect frame;

    [NSApplication sharedApplication];
    win = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                      styleMask:NSTitledWindowMask | NSClosableWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
    [win setReleasedWhenClosed:NO];
    [win setToolbar:toolbar];
    frame = [win frame];
    GWRemoveToolbarAfterCloseAnimation(win);
    PASS([win toolbar] == toolbar && NSEqualRects([win frame], frame),
         "a closing window keeps its toolbar and size until it is off the screen");
    [[NSRunLoop currentRunLoop]
        runUntilDate:[NSDate dateWithTimeIntervalSinceNow:GWCloseAnimationHoldTime + 0.2]];
    PASS([win toolbar] == nil, "the toolbar comes off once the animation is over");
    [win release];
  }

  [pool release];
  return 0;
}
