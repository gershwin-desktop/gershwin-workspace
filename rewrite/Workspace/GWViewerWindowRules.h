/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Decisions about viewer windows that need no window. */

#import <Foundation/Foundation.h>

/* Whether a folder opens in a spatial window: the stored ShowToolbar
 * (1 browsing, 0 spatial, -1 none) decides, else the user's default
 * (S-VIEW-302). */
BOOL GWViewerOpensSpatial(NSInteger storedShowToolbar, BOOL defaultSpatial);

/* Whether a window showing path closes when the volumes at mounts have gone:
 * it shows a mount point or any folder below one (S-VIEW-322).  Browsing
 * windows start at the root and navigate, so the window's own folder, not
 * its starting point, is what counts. */
BOOL GWViewerPathIsOnGoneMount(NSString *path, NSArray *mounts);

/* Which window Close Window closes: the key window, so that a panel in front
 * of a folder window goes first, and own when nothing else is key
 * (S-DESK-051).  A window without a close box, such as a modal dialog,
 * refuses and only beeps. */
id GWCloseWindowTarget(id keyWindow, id own);

/* The same with the Desktop in front or main: any other key window, such as
 * Preferences or the About panel with no folder window open, closes first;
 * with the Desktop itself key, which never closes, the frontmost folder
 * window does (S-DESK-034, S-DESK-051).  nil when there is nothing to close,
 * which dims the command. */
id GWDesktopCloseWindowTarget(id keyWindow, id desktopWindow, id frontViewerWindow);

/* A window that can be the target of a close animation (S-VIEW-338): the
 * desktop or a folder window. */
@protocol GWCloseTargetSource <NSObject>
/* Visible and not minimized. */
- (BOOL)closeTargetWindowIsShown;
/* The items it lists, each with a path. */
- (NSArray *)protocolItems;
- (BOOL)itemIsVisible:(id)item;
/* In screen coordinates. */
- (NSRect)iconScreenRectOfItem:(id)item;
@end

/* S-VIEW-338: where a window closing on path shrinks to, in screen
 * coordinates, or the empty rectangle (a plain fade) when no window shows
 * its folder.  sources are the other windows in order of preference (the
 * desktop first, then the folder windows front to back); the first shown
 * one with the folder's icon in sight wins. */
NSRect GWViewerCloseTarget(NSString *path, NSArray<id<GWCloseTargetSource>> *sources);

/* S-LOOK-012: where the Look Inside window grows from and shrinks into, in
 * screen coordinates: the icon of path in source, the window the panel was
 * opened from.  Empty (no birth, a plain fade) when there is no item, the
 * window has closed (nil) or is no window, is hidden or minimized, or no
 * longer shows the item in sight. */
NSRect GWLookInsideIconRect(NSString *path, id source);
