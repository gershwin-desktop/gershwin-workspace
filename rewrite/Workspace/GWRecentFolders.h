/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Recent Folders: the folders the windows showed last, newest first,
 * kept in the user defaults.  The submenu is filled each time it opens, so
 * a folder that is gone by then is left out and dropped from the list. */

#import <AppKit/AppKit.h>

/* The name the menu shows for a folder: its display name, and "System Disk"
 * for the root. */
NSString *GWRecentFolderTitle(NSString *path);

@interface GWRecentFolders : NSObject
+ (GWRecentFolders *)sharedRecentFolders;
/* The submenu it keeps filled; its last item stays (Clear Menu). */
- (void)attachToMenu:(NSMenu *)menu;
/* A window showed path. */
- (void)noteFolder:(NSString *)path;
- (void)clear;
@property (nonatomic, readonly) NSArray *paths;
@end
