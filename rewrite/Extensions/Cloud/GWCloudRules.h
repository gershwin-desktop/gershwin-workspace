/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decisions of the Cloud extension that need no daemon (Extensions.md,
 * S-EXT-201 to S-EXT-209): how the daemon is started, where a storage is
 * opened, and what the Cloud submenu holds.  Plain functions without
 * object state, so the tests include them as they are. */

#ifndef GW_CLOUD_RULES_H
#define GW_CLOUD_RULES_H

#import <AppKit/AppKit.h>

/* The executable named name in the colon-separated search path, or nil. */
NSString *GWCloudFindExecutable(NSString *name, NSString *searchPath);

/* The arguments of rclone and the environment entries to add for the
 * daemon the settings (URL, User, Password) describe.  The password goes
 * in the environment, never on the command line, where every user can
 * read it.  NO when the settings are incomplete or the address is not on
 * this computer (S-EXT-204). */
BOOL GWCloudDaemonLaunch(NSDictionary *settings, NSArray **arguments, NSDictionary **environment);

/* The daemon's log, ~/.cache/rclone/gershwin-rcd.log: the Sharing
 * preferences start theirs with it and point the user there when it does
 * not start.  rclone does not make its folder (S-EXT-204). */
NSString *GWCloudDaemonLog(void);

/* The folder whose changes tell that the settings file at settingsPath
 * appeared or went: the file's folder, or while that is missing its
 * nearest existing ancestor, so the watch can move down as the folders
 * are made (S-EXT-209). */
NSString *GWCloudWatchedFolder(NSString *settingsPath);

/* The folder a storage is opened on: one per storage in cloudFolder. */
NSString *GWCloudMountFolder(NSString *cloudFolder, NSString *remote);

/* The Cloud submenu for a selection: storages are remotes (sorted),
 * mounts maps a storage to its folder.  Items send copyToRemote:,
 * openRemote:, disconnectRemote:, addStorage: and removeRemote: to
 * target with the storage name as represented object (S-EXT-202). */
NSMenu *GWCloudSubmenu(NSArray *remotes, NSDictionary *mounts, id target);

#endif
