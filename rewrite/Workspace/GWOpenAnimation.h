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
/* GSReduceMotion on, or GSWindowAnimationEnabled off (Core.md 5). */
BOOL GWReducedMotion(void);
