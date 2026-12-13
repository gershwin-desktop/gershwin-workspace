/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GWCOMMANDWINDOW_H
#define GWCOMMANDWINDOW_H

#import <AppKit/AppKit.h>

/* The window a command such as Clean Up or Label works on.  An item of a
 * window's context menu names that window as its represented object,
 * because no window of ours need be key while that menu runs.  Any other
 * command works on menuWindow, the window the menu bar acts on. */
NSWindow *GWWindowForCommand(id sender, NSWindow *menuWindow);

#endif
