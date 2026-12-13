/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWCloseAnimationHold.h"
#import <AppKit/AppKit.h>

const NSTimeInterval GWCloseAnimationHoldTime = 0.5;

@interface GWCloseAnimationHold : NSObject
+ (void)endHoldOfWindow:(NSWindow *)window;
@end

@implementation GWCloseAnimationHold

/* The delayed perform holds the window and lets it go after this returns. */
+ (void)endHoldOfWindow:(NSWindow *)window
{
  [window setToolbar:nil];
  /* The hold ends while the application waits for input, and the events it
   * handled meanwhile left the window in the autorelease pool of that wait,
   * which is emptied only once an event has been dispatched.  Without one of
   * its own, the window and its views would live on until the user next
   * touched Workspace. */
  [NSApp postEvent:[NSEvent otherEventWithType:NSApplicationDefined
                                      location:NSZeroPoint
                                 modifierFlags:0
                                     timestamp:0
                                  windowNumber:0
                                       context:nil
                                       subtype:0
                                         data1:0
                                         data2:0]
           atStart:NO];
}

@end

void GWHoldWindowThroughCloseAnimation(NSWindow *window)
{
  [GWCloseAnimationHold performSelector:@selector(endHoldOfWindow:)
                             withObject:window
                             afterDelay:GWCloseAnimationHoldTime];
}
