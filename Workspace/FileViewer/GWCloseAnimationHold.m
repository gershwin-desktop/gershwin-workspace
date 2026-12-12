/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWCloseAnimationHold.h"
#import <AppKit/AppKit.h>

const NSTimeInterval GWCloseAnimationHoldTime = 0.5;

@interface GWCloseAnimationHold : NSObject
+ (void)releaseWindow:(id)window;
@end

@implementation GWCloseAnimationHold
/* The delayed perform below holds the window; this only marks its end. */
+ (void)releaseWindow:(id)window
{
}
@end

void GWHoldWindowThroughCloseAnimation(id window)
{
  [GWCloseAnimationHold performSelector:@selector(releaseWindow:)
                             withObject:window
                             afterDelay:GWCloseAnimationHoldTime];
}

void GWRemoveToolbarAfterCloseAnimation(NSWindow *window)
{
  [window performSelector:@selector(setToolbar:)
               withObject:nil
               afterDelay:GWCloseAnimationHoldTime];
}
