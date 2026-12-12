/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class NSWindow;

/* How long the WindowManager's close animation runs, with room to spare. */
extern const NSTimeInterval GWCloseAnimationHoldTime;

/* Keeps a closing window alive until its close animation has played.  The
 * WindowManager animates the closed window's own picture and ends the
 * animation when the window is destroyed, which a window freed as it closes
 * is at once. */
void GWHoldWindowThroughCloseAnimation(id window);

/* Takes a closing window's toolbar off once its close animation has played.
 * Taking it off resizes the window, and the WindowManager drops the close
 * animation of a window that changes size before it is ordered out. */
void GWRemoveToolbarAfterCloseAnimation(NSWindow *window);
