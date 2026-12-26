/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The window scan that gives an application with no connection to
 * Workspace (a plain X11 program in a bundle) its running dot (S-PLAT-502,
 * S-PLAT-508).  Pure functions over a reading of the client list. */

#ifndef GW_DOCK_WINDOW_MATCH_H
#define GW_DOCK_WINDOW_MATCH_H

#import <Foundation/Foundation.h>

/* The names a bundle answers to: its name and the window classes its
 * Info.plist declares under GWWindowClass or GSX11WindowClass (the key the
 * wrapper maker writes), each a string or a list, folded as
 * GWFoldedWindowClass does.  The one lookup of declared classes. */
NSArray *GWWindowClassNamesOfBundle(NSString *path);

/* Lower case, without spaces, hyphens or underscores. */
NSString *GWFoldedWindowClass(NSString *name);

/* The process of the first window of windows (GWClientWindow objects) whose
 * class or instance names one of names, that does not skip the taskbar and
 * publishes its process; 0 when there is none. */
int GWProcessOfWindowNamed(NSArray *windows, NSArray *names);

/* (T-039) The application at path asks for no Dock tile (S-DOCK-012):
 * GSSuppressAppIcon is set in its bundle's information, or in its defaults
 * domain, which GNUstep names by the bundle identifier or, without one, by
 * the executable. */
BOOL GWBundleAsksForNoDockTile(NSString *path);

#endif
