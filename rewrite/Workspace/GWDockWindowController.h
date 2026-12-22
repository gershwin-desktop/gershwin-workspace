/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock (Desktop.md section 2): a bar of tiles at one edge of the
 * primary monitor with the Workspace tile, the kept and the running
 * applications, the kept folders and the Trash.  It starts and activates
 * applications, follows them to their end, magnifies under the pointer,
 * takes drops and keeps its configuration in the defaults. */

#import <AppKit/AppKit.h>

@protocol GWDockOwner <NSObject>
/* Opens a folder in a window, as a double click on it would. */
- (void)dockOpenFolder:(NSString *)path;
/* Shows path selected in its folder's window. */
- (void)dockRevealPath:(NSString *)path;
/* Ejects the volumes mounted at paths (a drop of disks on the Trash). */
- (void)dockEjectPaths:(NSArray *)paths;
@end

@interface GWDockWindowController : NSWindowController
/* Vends the icon service under GWDockIconServiceName. */
- (instancetype)init;
/* Vends it under serviceName instead: the name is one per user, so a
 * second Dock in the same session (a test) needs a name of its own. */
- (instancetype)initWithIconServiceName:(NSString *)serviceName;

@property (nonatomic, weak) id<GWDockOwner> dockOwner;
/* When something last changed on screen; the idle check waits for quiet. */
@property (nonatomic, readonly, strong) NSDate *lastActivity;

/* Shows the Dock with all its tiles, once (S-DOCK-062). */
- (void)showDock;
/* The application became active: the Dock is shown again (S-DOCK-007). */
- (void)applicationDidActivate;

/* A launcher entry update from the session bus for
 * application://name.desktop (S-DOCK-058, S-PLAT-706). */
- (void)launcherEntry:(NSString *)applicationID didUpdate:(NSDictionary *)properties;

/* The menu a right click at point (screen coordinates) opens, for the test
 * protocol; nil when there is none. */
- (NSMenu *)protocolMenuAtScreenPoint:(NSPoint)point;

/* The tiles in order for the test protocol: name, path, running, frame,
 * and the badge text, progress (-2 when hidden) and urgency. */
- (NSArray *)protocolTiles;

/* (T-036) The Trash tile in screen coordinates, or NSZeroRect when it is
 * not on screen (S-OPS-409). */
- (NSRect)trashScreenFrame;
@end
