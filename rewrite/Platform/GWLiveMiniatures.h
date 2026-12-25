/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock's side of the window manager's live miniature protocol
 * (S-DOCK-060, S-DOCK-061).  The window manager advertises
 * _WINDOW_LIVE_MINIATURE in _NET_SUPPORTED and lists the client windows
 * being minimized or shown live in the root's _WINDOW_LIVE_MINIATURES.  For
 * each window the Dock shows, it writes the tile's rectangle to the
 * client's _NET_WM_ICON_GEOMETRY and then names its own window in the
 * client's _WINDOW_LIVE_MINIATURE; the compositor paints the window there.
 *
 * The list is read on a connection of its own, whose socket the run loop
 * watches, so there is no polling timer and the toolkit's own event queue
 * is never touched. */

#ifndef GW_LIVE_MINIATURES_H
#define GW_LIVE_MINIATURES_H

#import "GWWindowServer.h"

@class GWLiveMiniatures;

@protocol GWLiveMiniaturesDelegate <NSObject>
/* The listed windows or the window manager's support changed. */
- (void)liveMiniaturesDidChange:(GWLiveMiniatures *)miniatures;
@optional
/* A window came or went: the window manager's client list changed. */
- (void)clientListDidChange;
/* Another window is active: a minimized window restored comes back
 * active. */
- (void)activeWindowDidChange;
@end

@interface GWLiveMiniatures : NSObject

/* nil: $DISPLAY. */
- (instancetype)initWithDisplayName:(NSString *)displayName;

@property (nonatomic, weak) id<GWLiveMiniaturesDelegate> delegate;

/* Starts watching the root window; NO without an X display. */
- (BOOL)start;
/* Stops watching and closes the connection; the windows answered so far
 * keep their answer until the window manager drops them. */
- (void)stop;

/* Whether the window manager advertises the protocol now. */
@property (nonatomic, readonly) BOOL supported;

/* The windows (NSNumber) the window manager lists, in its order. */
@property (nonatomic, readonly, copy) NSArray *listedWindows;

/* Decides which listed windows get a tile, at most limit of them, with
 * the rule of S-DOCK-060, and remembers the decision: a window left out
 * stays out while it is listed.  Returns the windows to show in tile
 * order.  A limit of 0 shows none. */
- (NSArray *)windowsToShowWithLimit:(NSUInteger)limit;

/* The windows the last decision showed. */
@property (nonatomic, readonly, copy) NSArray *shownWindows;

/* Writes the tile's rectangle (root pixels) when it changed and, the
 * first time, the answer naming dockWindow, after the rectangle
 * (S-DOCK-061).  NO when window is not shown or nothing could be
 * written. */
- (BOOL)placeWindow:(GWWindowID)window atRect:(NSRect)rootRect aboveWindow:(GWWindowID)dockWindow;

/* The window's title, for the tile's label. */
- (NSString *)titleOfWindow:(GWWindowID)window;

@end

#endif
