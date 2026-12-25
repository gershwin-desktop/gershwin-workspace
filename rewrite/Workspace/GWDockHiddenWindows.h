/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The windows Hide put away (S-DOCK-061, S-DOCK-014).  Hide is not
 * minimize: the windows an application's Hide takes off the screen get no
 * miniature, and the click that shows the application again brings back
 * exactly those, not the ones that were minimized before.
 *
 * Nobody reports a Hide.  A GNUstep application that keeps no icon of its
 * own (GSSuppressAppIcon, as on this desktop) hides by minimizing all its
 * windows, and tells nobody, not even when asked whether it is hidden.  So
 * the windows are judged as the window manager lists them as being
 * minimized: each newly listed window waits a moment, so that the windows
 * one Hide minimizes together are seen together, and the windows of a
 * process are put away when two or more came at once and left it no
 * window on the screen.  A single window is taken as minimized: one window
 * minimized and one hidden look alike, and a miniature too many loses
 * nothing.  The windows the Dock's own Hide puts away are told to it.
 * Window numbers are NSNumbers. */

#ifndef GW_DOCK_HIDDEN_WINDOWS_H
#define GW_DOCK_HIDDEN_WINDOWS_H

#import <Foundation/Foundation.h>

/* How long a newly listed window waits for the rest of its Hide. */
extern const NSTimeInterval GWDockHideSettleInterval;

@interface GWDockHiddenWindows : NSObject

/* Windows the Dock's own Hide is about to put away: put away whatever
 * comes of them. */
- (void)noteWindows:(NSArray *)windows;

/* listed is the window manager's list of windows being minimized or shown
 * as miniatures, show the ones that would get a tile.  Each window newly
 * in listed waits GWDockHideSettleInterval, then is decided once:
 * processOf gives its process and showsWindows whether that process still
 * has a window on the screen that is not listed.  A window that leaves the
 * list keeps its decision, since the window manager also drops a window it
 * minimized the old way.  Returns show without the waiting windows and
 * those put away. */
- (NSArray *)miniaturesToShow:(NSArray *)show
                       listed:(NSArray *)listed
                          now:(NSTimeInterval)now
                    processOf:(int (^)(NSNumber *window))processOf
                 showsWindows:(BOOL (^)(int pid))showsWindows;

/* When the next waiting window is due, 0 when none waits. */
@property (nonatomic, readonly) NSTimeInterval nextDecision;

/* The processes the last call put windows of away (NSNumber). */
@property (nonatomic, readonly, copy) NSSet *processesPutAway;

/* Windows found put away when the Dock started (S-DOCK-071): like any
 * other, minimized again on its own a window is decided anew. */
- (void)addPutAwayWindows:(NSArray *)windows;

/* Every window put away. */
@property (nonatomic, readonly, copy) NSSet *windows;

/* The windows put away among windows, in their order. */
- (NSArray *)windowsAmong:(NSArray *)windows;

/* Windows brought back. */
- (void)forgetWindows:(NSArray *)windows;

/* Forgets every window not in existing: it is gone, and the X server may
 * give its number to a new one. */
- (void)keepOnlyWindowsIn:(NSArray *)existing;

@end

#endif
