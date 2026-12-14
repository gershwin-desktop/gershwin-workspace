/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How far a new window opens down and to the right of the key window. */
extern const CGFloat GWCascadeShift;

/* Where a folder window with no place of its own opens: down and to the
 * right of the key window (keyIndex in openRects), or at the top left of
 * area when none is key (NSNotFound); then on down and to the right past
 * any window whose top left corner is already there, so it never covers
 * one exactly; and always within area.  All rects are content rects in
 * points, origin at the bottom left; the result has proposed's size. */
NSRect GWCascadedWindowRect(NSRect proposed, NSArray *openRects, NSUInteger keyIndex, NSRect area);
