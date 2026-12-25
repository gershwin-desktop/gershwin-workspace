/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The bounce of a launching tile (S-DOCK-022): how high the icon is at a
 * moment, and when the bounce ends.  The bounce is its own small state
 * beside the launch state of the tile (S-DOCK-021): it starts with the
 * launch request and ends at the first window of the application, so a
 * tile can show the running dot of a registered application while its
 * window is still on its way.  Pure rules, no window, tested alone. */

#ifndef GW_DOCK_BOUNCE_H
#define GW_DOCK_BOUNCE_H

#import <Foundation/Foundation.h>

/* Seconds from one hop to the next: a hop, then a pause. */
extern const NSTimeInterval GWDockBouncePeriod;
/* Seconds the icon is in the air in each period. */
extern const NSTimeInterval GWDockBounceHopTime;
/* Points the icon rises at the top of a hop, at every scale. */
extern const CGFloat GWDockBounceHeight;
/* Seconds a registered application that shows no window keeps bouncing. */
extern const NSTimeInterval GWDockBounceRegisteredGrace;
/* Seconds after which a launch that never showed anything stops bouncing. */
extern const NSTimeInterval GWDockBounceTimeout;

typedef NS_ENUM(NSInteger, GWDockBounceEvent) {
  /* The application announced itself (its did-launch notice). */
  GWDockBounceEventRegistered = 0,
  /* A window of it is on the screen. */
  GWDockBounceEventWindowShown,
  /* Its process ended, or the launch failed. */
  GWDockBounceEventEnded
};

/* Points above its resting place of an icon elapsed seconds into its
 * bounce: a thrown body's arc for the hop, rest for the pause. */
CGFloat GWDockBounceLift(NSTimeInterval elapsed);

/* The rectangle an icon at rest in icon is drawn in when lifted: away from
 * the screen edge the Dock stands on, which is sideways for a Dock on the
 * left or right.  edge is a GWScreenEdge. */
NSRect GWDockBouncedRect(NSRect icon, CGFloat lift, NSInteger edge);

/* The windows (GWClientWindow objects) show one of the application: a
 * window on the screen, not minimized and not skipping the taskbar, of one
 * of processes or, when its process is not one of them, whose class or
 * instance names one of names (S-DOCK-025). */
BOOL GWDockBounceWindowShown(NSArray *windows, NSSet *processes, NSArray *names);

@interface GWDockBounce : NSObject
/* A bounce that starts at start (seconds since the reference date). */
- (instancetype)initWithStart:(NSTimeInterval)start;
@property (nonatomic, readonly) NSTimeInterval start;
/* Whether a window of the application was seen or the launch ended:
 * nothing more is looked for. */
@property (nonatomic, readonly) BOOL settled;
/* Applies event, which happened at now.  A window lets the hop in the air
 * land and starts no other; the end of the process stops at once; a
 * registration lets the bounce go on for the grace period, waiting for a
 * window. */
- (void)handleEvent:(GWDockBounceEvent)event at:(NSTimeInterval)now;
/* Whether the icon still moves at now. */
- (BOOL)isBouncingAt:(NSTimeInterval)now;
/* GWDockBounceLift at now, 0 once the bounce is over. */
- (CGFloat)liftAt:(NSTimeInterval)now;
@end

#endif
