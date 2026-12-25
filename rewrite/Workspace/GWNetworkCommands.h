/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The network and image commands of the application (Network.md): the
 * discovery that fills the Network folder, Go > Connect to Server, a
 * server's shares and whom it is connected as, opening a share, and File >
 * Write Image to Disk. */

#import "GWAppDelegate.h"

/* Posted when the user a server is connected as changed; the object is the
 * server's entry path. */
extern NSString *const GWNetworkUserDidChangeNotification;

@interface GWNetworkCommands : NSObject
/* S-NET-103: connects to the share an entry of the Network folder names,
 * showing it in window when that is a folder window.  NO for anything else
 * (a server or a workgroup opens as the folder it is). */
+ (BOOL)openNetworkEntry:(NSString *)path fromWindow:(NSWindow *)window;
+ (BOOL)openNetworkEntry:(NSString *)path;
/* S-NET-206: an sftp link from another program opens the Connect to Server
 * window filled in, on a later turn; a link that cannot be used shows why.
 * NO for any other link, which the caller handles. */
+ (BOOL)openLink:(NSString *)link;

/* S-NET-112: a folder window shows path; a server's shares are listed. */
+ (void)folderShown:(NSString *)path;
/* Whether path is a server entry, whose window shows the bar of S-NET-113. */
+ (BOOL)isServerFolder:(NSString *)path;
/* S-NET-113: whom the server is connected as, nil for the guest. */
+ (NSString *)userOfServer:(NSString *)server;
/* Connect As...: asks for a name and a password in a sheet on window. */
+ (void)connectAsToServer:(NSString *)server inWindow:(NSWindow *)window;

/* S-NET-114: the mount points of a server's shares that are mounted, which
 * the eject button of its sidebar row unmounts. */
+ (NSArray *)mountPointsOfServer:(NSString *)server;
+ (void)ejectServer:(NSString *)server;

/* For the test protocol: servers shown beside the ones discovery finds,
 * each a dictionary of "name", "address", "protocols" ("smb", "sftp",
 * "printing"), and optionally "model" and "workgroup". */
+ (void)addTestHosts:(NSArray *)descriptions;
@end

@interface GWAppDelegate (GWNetwork)
/* S-NET-002: started once at launch; discovery begins a few seconds later. */
- (void)startNetworkBrowsing;
/* Go > Connect to Server (S-NET-201). */
- (void)connectToServer:(id)sender;
/* The same with text in the address field (nil: the last server). */
- (void)connectToServerStartingWith:(NSString *)text;
/* The toolkit's call for a link handed to the application (S-NET-206). */
- (BOOL)application:(NSApplication *)application openURL:(NSURL *)url;
/* File > Write Image to Disk (S-ISO-001). */
- (void)writeImageToDisk:(id)sender;
- (BOOL)canWriteImageToDisk;
@end
