/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Trash flight (S-OPS-409, S-PLAT-312): after a Move to Trash has
 * started, the icons of the items fly from where they are shown to the
 * Dock's Trash icon, in a borderless window above all others that is
 * shaped to the icons on every frame and never takes a click.  The curve
 * is GWTrashFlightPath's; the position comes from the time elapsed. */

#import "GWLayoutHost.h"
#import <AppKit/AppKit.h>

@class GWItemCollectionController;

/* Where icons fly from. */
@protocol GWTrashFlightSource <NSObject>
/* Screen rectangles (NSValue) of the icons it shows of paths, by path;
 * asked once per flight for the whole set. */
- (NSDictionary *)flightRectsForPaths:(NSArray *)paths;
/* Hides the icons of paths, or shows them again for nil.  Only icon views
 * hide: list rows and browser cells keep their item until the change
 * notice removes it. */
- (void)setFlyingPaths:(NSSet *)paths;
@end

/* What a viewer window and the desktop offer to be a source. */
@protocol GWTrashFlightWindow <NSObject>
- (NSWindow *)window;
- (GWItemCollectionController *)collection;
- (id<GWLayoutView>)layout;
- (NSRect)screenRectOfPart:(GWItemPart)part forItem:(GWItem *)item;
- (BOOL)itemIsVisible:(GWItem *)item;
@end

/* A source over such a window; one that is not on screen shows nothing,
 * its rectangles would be stale. */
id<GWTrashFlightSource> GWTrashFlightSourceForWindow(id<GWTrashFlightWindow> window);

/* Each path flies from the first source in order that shows it, and from
 * that one only: pairs of source and its rectangles, sources that show
 * none left out. */
NSArray *GWTrashFlightPlan(NSArray *sources, NSArray *paths);

/* Where an icon at icon (screen device pixels, bottom left origin) shows
 * in the overlay at frame (the same space) of a window scale: shape is in
 * window pixels from the top left, as the window server shapes a window,
 * and drawn is in the view's points from the bottom left (S-PLAT-206). */
void GWTrashFlightPlace(NSRect icon, NSRect frame, CGFloat scale, NSRect *shape, NSRect *drawn);

@interface GWTrashFlight : NSObject
/* Flies the icons of paths to target (screen coordinates).  Nothing plays
 * without a target, without a visible icon, or with reduced motion; every
 * icon hidden is shown again at the end. */
+ (void)flyPaths:(NSArray *)paths fromSources:(NSArray *)sources toRect:(NSRect)target;
@end

/* The flight's clock. */
typedef struct {
  BOOL started;
  NSTimeInterval last;  /* when the last frame was drawn */
  NSTimeInterval flown; /* flight time shown so far */
} GWTrashFlightClock;

/* The flight's progress, 0 on the icon to 1 on the Trash, at now.  The
 * clock starts at the first frame drawn once the overlay is shown: a slow
 * start (the window shown late, the run loop held by the move itself)
 * skips no part of the path, the icon leaves from its place. */
CGFloat GWTrashFlightProgress(GWTrashFlightClock *clock, NSTimeInterval now, BOOL shown);
