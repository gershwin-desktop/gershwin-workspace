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

- (instancetype)initWithWindowServer:(GWWindowServer *)server;

/* Reads the monitors and the root size again (after a RandR change). */
- (void)refresh;

/* Lit monitors, NSValue rects in root coordinates (device pixels). */
@property (nonatomic, readonly) NSArray *monitors;
@property (nonatomic, readonly) NSSize rootSize;

/* S-PLAT-201: the primary monitor in root coordinates; the whole screen
 * without RandR or lit outputs, NSZeroRect without a display. */
@property (nonatomic, readonly) NSRect primaryRootFrame;

/* The same in the toolkit's screen coordinates (device pixels, Y up,
 * S-PLAT-202). */
- (NSRect)primaryScreenFrame;

/* S-PLAT-101: the desktop window covers the whole root, in the toolkit's
 * screen coordinates; its icons keep their size in points, as the toolkit
 * scales the window's content and not its frame (S-PLAT-206). */
- (NSRect)desktopScreenFrame;

/* S-PLAT-202 conversions against the root size of the last refresh. */
- (NSRect)rootRectForScreenRect:(NSRect)screenRect;
- (NSRect)screenRectForRootRect:(NSRect)rootRect;

/* The monitor (root coordinates) that holds most of rootRect; the primary
 * one when it touches none. */
- (NSRect)monitorForRootRect:(NSRect)rootRect;

@end

#endif
