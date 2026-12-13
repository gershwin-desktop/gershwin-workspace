/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* How long the window manager may take to give the keyboard focus to a
 * window that took over from the key window. */
extern const NSTimeInterval GWKeyHandoverTime;

/* Keeps a window that has just taken over from the key window key until the
 * window manager has given it the keyboard focus.  The window it replaces
 * still holds the focus as it closes; the application then loses it, and
 * the window manager passes it to a window of its own choosing. */
void GWHandKeyTo(NSWindow *window);

/* Whether @p event, which made a window key, settles where the focus is:
 * the focus reaching @p replacement itself, or a click, which is the user
 * choosing a window. */
BOOL GWKeyHandoverEndsWithEvent(NSEvent *event, NSWindow *replacement);
