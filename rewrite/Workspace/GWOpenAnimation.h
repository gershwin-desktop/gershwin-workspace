/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The open-item animation (S-PLAT-311): the icon grows and fades in a
 * transparent overlay inside the window that shows it. */

#import <AppKit/AppKit.h>

/* rect is in view's coordinates.  Nothing plays without a window, for an
 * empty rectangle, or when the user asked for reduced motion. */
void GWAnimateOpening(NSImage *icon, NSRect rect, NSView *view);
/* Whether the animation of an open plays: the open must be committed (not
 * cancelled, failed or still being asked about), and folders have the birth
 * animation of their own windows (S-VIEW-339). */
BOOL GWOpenAnimationPlays(BOOL folder, BOOL committed);
/* How long the animation plays, in seconds. */
extern const NSTimeInterval GWOpenAnimationDuration;
/* The size of the picture against the icon's, and its opacity, at a
 * progress from 0 (the start) to 1 (the end). */
CGFloat GWOpenAnimationScale(CGFloat progress);
CGFloat GWOpenAnimationAlpha(CGFloat progress);
/* GSReduceMotion on, or GSWindowAnimationEnabled off (Core.md 5). */
BOOL GWReducedMotion(void);
