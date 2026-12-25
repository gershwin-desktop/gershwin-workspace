/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The bounce of a launching tile (S-DOCK-022): how high the icon is at a
 * moment and which way it goes.  Pure rules, no window, tested alone. */

#ifndef GW_DOCK_BOUNCE_H
#define GW_DOCK_BOUNCE_H

#import <Foundation/Foundation.h>

/* Seconds from one hop to the next: a hop, then a pause. */
extern const NSTimeInterval GWDockBouncePeriod;
/* Seconds the icon is in the air in each period. */
extern const NSTimeInterval GWDockBounceHopTime;
/* Points the icon rises at the top of a hop, at every scale. */
extern const CGFloat GWDockBounceHeight;
/* Points above its resting place of an icon elapsed seconds into its
 * bounce: a thrown body's arc for the hop, rest for the pause. */
CGFloat GWDockBounceLift(NSTimeInterval elapsed);

/* The rectangle an icon at rest in icon is drawn in when lifted: away from
 * the screen edge the Dock stands on, which is sideways for a Dock on the
 * left or right.  edge is a GWScreenEdge. */
NSRect GWDockBouncedRect(NSRect icon, CGFloat lift, NSInteger edge);

#endif
