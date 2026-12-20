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
