/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A window the window manager gives the keyboard becomes key (S-SHELL-340).
 *
 * The toolkit's X11 back end makes a window key only when the window
 * manager's focus request (WM_TAKE_FOCUS) reaches the window and it acts
 * on it.  A focus that comes without one makes no window key: the window
 * manager focusing the frame around a window it was asked to activate (as
 * a request addressed to the frame, which a search by name finds first,
 * makes it do), or the focus set on the window directly.  The back end
 * also drops the first request after a window was shown again while
 * another window is key.  The window then has the keyboard, but typing and
 * the menu commands go elsewhere or nowhere: File > Open after the window
 * manager had brought a viewer forward did nothing.  So the window
 * manager's active window is watched as well, and a window of the
 * application it names that holds the keyboard is made key as the toolkit
 * does on a request it acts on.  This works around the back end; the fix
 * belongs there.
 *
 * Main thread only. */

#import <AppKit/AppKit.h>

@class GWWindowServer;

@interface GWKeyFocus : NSObject

/* server is a connection of its own, whose events the run loop reads. */
- (instancetype)initWithServer:(GWWindowServer *)server;

/* Starts watching the window manager's active window. */
- (void)start;

/* Makes the window the window manager names active key, when it is a
 * window of the application that holds the keyboard and could be key and
 * is not, and no key handover refuses it (S-VIEW-337).  Returns the window
 * made key, nil for none. */
- (NSWindow *)followWindowManager;

/* A connection of its own, started; nil without a window server. */
+ (GWKeyFocus *)startShared;

@end
