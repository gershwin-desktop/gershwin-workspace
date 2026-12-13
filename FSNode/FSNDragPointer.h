/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_DRAG_POINTER_H
#define FSN_DRAG_POINTER_H

#import <AppKit/AppKit.h>

/* The pointer a drag shows where a drop would do operation.  A copy and a
 * link show the pointer of the user's cursor theme, the one a move shows,
 * with a badge at its foot: a plus for a copy, a bent arrow for a link.  The
 * pointer keeps its shape when a key pressed mid-drag changes the badge, and
 * the user keeps the tip they aim with.  Each is made once and kept. */
NSCursor *FSNDragPointerForOperation(NSDragOperation operation);

/* Where the badge goes on a pointer of size, counted from the top left like
 * the pointer's hot spot. */
NSRect FSNDragPointerBadgeRect(NSSize size);

#endif
