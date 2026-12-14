/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Cloud Storage in Workspace: once the Cloud tab of the Sharing
 * preferences has turned it on, the context menu of files and folders has
 * a "Cloud" submenu.  It copies the selection to a cloud storage, opens a
 * storage as a folder (mounted under ~/Cloud) and disconnects it again,
 * and adds and removes storages.  The work is done by rclone's remote
 * control daemon through CloudRCClient; nothing of it is in Workspace. */

#import "CloudRCClient.h"
#import "CloudSignIn.h"
#import "GWProgressPanel.h"
#import "GWorkspaceExtension.h"
#import <AppKit/AppKit.h>

@interface CloudContextMenu : NSObject <GWorkspaceExtension, GWProgressRowDelegate> {
  NSString *_settingsPath;
  NSString *_cloudFolder;
  NSDate *_lastDaemonStart;
  NSMutableArray *_signIns;
}

/* Reads the settings at settingsPath and mounts storages in cloudFolder;
 * -init takes the defaults (CloudRCClient's settings path and ~/Cloud). */
- (instancetype)initWithSettingsPath:(NSString *)settingsPath cloudFolder:(NSString *)cloudFolder;

/* The client of the daemon, or nil while Cloud Storage is turned off. */
- (CloudRCClient *)client;

/* The folder the storage is mounted on when it is opened. */
- (NSString *)folderForRemote:(NSString *)remote;

/* Mounts the storage (unless it already is) in the background and opens
 * its folder. */
- (void)openRemote:(NSString *)remote;

/* Mounts the storage the same way and copies the paths into it with
 * Workspace's own Copy, whose progress, conflict and error panels then
 * show how the upload goes. */
- (void)uploadPaths:(NSArray *)paths toRemote:(NSString *)remote;

- (void)disconnectRemote:(NSString *)remote;

/* Sets up a storage and then checks in the background that it can be
 * reached, asking whether to keep it when it cannot; nil when it was
 * added, else why not. */
- (NSString *)addRemote:(NSString *)name
                   kind:(CloudStorageKind)kind
                 server:(NSString *)server
                   user:(NSString *)user
               password:(NSString *)password;

/* For a kind the user signs in to in the web browser: checks the name,
 * opens the sign-in page, shows the sign-in as a row in the progress panel
 * (its Stop ends it), and sets the storage up and checks it once the user
 * is done.  server is the one field such a kind may take (Zoho's region).
 * nil when the sign-in started, else why not. */
- (NSString *)signInAndAddRemote:(NSString *)name
                            kind:(CloudStorageKind)kind
                          server:(NSString *)server;

/* Starts the daemon for the stored settings when it is not running, at
 * most every half minute: the Sharing preferences start it when Cloud
 * Storage is turned on, but nothing does after the next login. */
- (BOOL)startDaemonIfNeeded;

/* Where results go, and the rclone run for sign-ins; tests replace these. */
- (NSString *)rclonePath;
- (void)openLink:(NSURL *)link;
- (void)reportError:(NSString *)message title:(NSString *)title;
- (void)openFolder:(NSString *)path;
- (void)copyFiles:(NSArray *)names from:(NSString *)source to:(NSString *)folder;

@end
