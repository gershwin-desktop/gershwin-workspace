/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The monitors as the menu bar, the desktop and the Dock must all see
 * them (S-PLAT-201), asked of the server rather than of the toolkit's
 * screen list, which lags after a RandR change. */

#ifndef GW_MONITORS_H
#define GW_MONITORS_H

#import <Foundation/Foundation.h>

#import "GWGeometry.h"

@class GWWindowServer;

@interface GWMonitors : NSObject

/* scale is the toolkit's scale factor (device pixels per point). */
- (instancetype)initWithWindowServer:(GWWindowServer *)server scale:(CGFloat)scale;

/* Reads the monitors and the root size again (after a RandR change). */
- (void)refresh;

/* Lit monitors, NSValue rects in root coordinates (device pixels). */
@property (nonatomic, readonly) NSArray *monitors;
@property (nonatomic, readonly) NSSize rootSize;
@property (nonatomic, readonly) CGFloat scale;

/* S-PLAT-201: the primary monitor in root coordinates; the whole screen
 * without RandR or lit outputs, NSZeroRect without a display. */
@property (nonatomic, readonly) NSRect primaryRootFrame;

/* The same in the toolkit's screen coordinates (points, S-PLAT-202). */
- (NSRect)primaryScreenFrame;

/* S-PLAT-101: the desktop window covers the whole root; in points so its
 * icons keep a constant physical size at any scale. */
- (NSRect)desktopScreenFrame;

/* S-PLAT-202 conversions against the root size of the last refresh. */
- (NSRect)rootRectForScreenRect:(NSRect)screenRect;
- (NSRect)screenRectForRootRect:(NSRect)rootRect;

/* The monitor (root coordinates) that holds most of rootRect; the primary
 * one when it touches none. */
- (NSRect)monitorForRootRect:(NSRect)rootRect;

@end

#endif
