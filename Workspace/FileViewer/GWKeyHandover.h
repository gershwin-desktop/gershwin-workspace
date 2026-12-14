/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* How long the window manager may go on passing the keyboard focus around
 * after a window took over from the key window. */
extern const NSTimeInterval GWKeyHandoverTime;

/* Keeps a window that has just taken over from the key window key while the
 * window manager settles where the focus goes.  The window it replaces may
 * still hold the focus as it closes; the window manager then passes it to a
 * window of its own choosing, and an offer it made before the replacement
 * was there can arrive after the replacement has had its own.  Run with
 * --GNU-Debug=Focus to log what the handover does. */
void GWHandKeyTo(NSWindow *window);

/* Whether @p event settles where the focus is: a click, which is the user
 * choosing a window. */
BOOL GWKeyHandoverEndsWithEvent(NSEvent *event);

/* Called by a window for every event it is sent, before it handles it.
 * Answers YES for the window manager's offer of the focus to @p window while
 * the focus is being handed to another window, and gives the focus back to
 * that one; the window then drops the event, so it never becomes key, not
 * even for the moment in which a menu command would go to it. */
BOOL GWKeyHandoverRefusesEvent(NSWindow *window, NSEvent *event);
