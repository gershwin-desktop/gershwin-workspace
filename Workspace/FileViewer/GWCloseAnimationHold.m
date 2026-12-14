/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWCloseAnimationHold.h"
#import <AppKit/AppKit.h>

const NSTimeInterval GWCloseAnimationHoldTime = 0.5;

@interface GWCloseAnimationHold : NSObject
+ (void)endHold:(NSArray *)held;
@end

@implementation GWCloseAnimationHold

/* The delayed perform holds the window and the toolbar's delegate, and lets
 * them go after this returns. */
+ (void)endHold:(NSArray *)held
{
  NSWindow *window = [held objectAtIndex:0];
  NSToolbar *toolbar = [[window toolbar] retain];

  [window setToolbar:nil];
  /* Taking a delegate rebuilds the toolbar without items, and NSToolbar
   * copies a new toolbar's items from the oldest one of the same identifier:
   * only off its window and released can this one leave that list without
   * a window opened now losing its toolbar. */
  [toolbar setDelegate:nil];
  [toolbar release];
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
  id delegate = [[window toolbar] delegate];
  /* Not autoreleased: the pool of the close would hold the window past the
   * hold. */
  NSArray *held = [[NSArray alloc] initWithObjects:window, delegate, nil];

  [GWCloseAnimationHold performSelector:@selector(endHold:)
                             withObject:held
                             afterDelay:GWCloseAnimationHoldTime];
  [held release];
}
