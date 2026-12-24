/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where desktop icons may go on the primary monitor (S-DESK-011): pure
 * functions over rectangles in the layout's coordinates (origin top left). */

#ifndef GW_DESKTOP_AREA_H
#define GW_DESKTOP_AREA_H

#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

/* The primary monitor without the menu bar strip at its top and without the
 * edge the Dock takes: its thickness at that edge.  A hidden Dock has
 * thickness 0 and takes nothing. */
NSRect GWDesktopUsableArea(NSRect primary, CGFloat menuBarHeight, GWScreenEdge dockEdge,
                           CGFloat dockThickness);

/* The usable area less the grid margins: a small one at the top and the
 * bottom, a side margin on the left. */
NSRect GWDesktopIconArea(NSRect usable);

/* Clean Up's order (S-VIEW-021): the root volume first, then the other
 * mounted volumes in their order, then the rest in the order given. */
NSArray *GWDesktopCleanUpOrder(NSArray *disks, NSArray *others, BOOL (^isRoot)(id disk));

/* Where icons are to lie when the set of items changes (S-DESK-019): each
 * item that is shown and has no stored place keeps the one it lies at, so
 * the others do not close up and a new item takes a free cell; a place of a
 * name that has gone is forgotten (S-VIEW-035 d).  stored and shown are
 * places by name, names those of the new set.  The names held this way are
 * added to kept, so a change of the screen can let them go again. */
NSDictionary *GWDesktopKeptPlaces(NSDictionary *stored, NSDictionary *shown, NSArray *names,
                                  NSMutableSet *kept);

/* Whether an event on the desktop window activates the application: only a
 * click on an inactive application does (S-DESK-004). */
BOOL GWDesktopEventActivates(NSEventType type, BOOL applicationActive);

/* Whether an event on the desktop window is reported to the window manager
 * as making Workspace the frontmost application: every press is, active or
 * not.  The window manager never sees a press on the desktop, and the menu
 * bar follows its frontmost application, not the focus (S-DESK-004). */
BOOL GWDesktopEventReportsFrontmost(NSEventType type);

/* The window manager's client message that makes an application frontmost
 * by its process id (S-PLAT-302). */
extern NSString *const GWDesktopActivateApplicationMessage;

/* Whether the press at point (screen) that put away a Dock stack, and went
 * no further, fell on the empty desktop and so clears the desktop's
 * selection as a press there does (S-DESK-005): not in any of ownFrames,
 * the screen rectangles where other windows of ours take the pointer, not
 * on a window of another program and not on a desktop icon, which the press
 * does not select either.  A name being edited is left alone. */
BOOL GWDesktopStackPressClearsSelection(NSPoint point, NSArray *ownFrames, BOOL overForeignWindow,
                                        BOOL overIcon, BOOL renaming);

/* Makes the folders the desktop needs in home when missing; the path of the
 * first one that cannot be made, or nil (S-DESK-014). */
NSString *GWDesktopEnsureFolders(NSString *home, NSArray *names);

/* The names among names that a drop is still waiting for (S-DESK-022), taken
 * out of awaited.  Their wanted positions are written when they arrive: the
 * write scheduled at the drop runs before an operation slower than its
 * delay brings them, and skips names that are not there yet. */
NSArray *GWDesktopTakeArrivals(NSMutableSet *awaited, NSArray *names);

#endif
