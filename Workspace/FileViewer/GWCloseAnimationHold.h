/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class NSWindow;

/* How long the WindowManager's close animation runs, with room to spare. */
extern const NSTimeInterval GWCloseAnimationHoldTime;

/* Keeps a closing window alive, toolbar and its delegate and all, until its
 * close animation has played, then takes its toolbar off and lets it go.  The WindowManager
 * animates the closed window's own picture, drops the animation of a window
 * that changes size before it is ordered out (as taking the toolbar off
 * does), and ends it when the window is destroyed, which a window freed as
 * it closes is at once. */
void GWHoldWindowThroughCloseAnimation(NSWindow *window);
