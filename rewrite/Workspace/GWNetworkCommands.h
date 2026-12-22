/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The network and image commands of the application (Network.md): the
 * discovery that fills the Network folder, Go > Connect to Server, opening
 * a server from the Network window, and File > Write Image to Disk. */

#import "GWAppDelegate.h"

@interface GWNetworkCommands : NSObject
/* S-NET-103: connects to the server an entry of the Network folder names.
 * NO for anything that is not such an entry, which then opens as usual. */
+ (BOOL)openNetworkEntry:(NSString *)path;
/* S-NET-206: an sftp link from another program opens the Connect to Server
 * dialog filled in, on a later turn; a link that cannot be used shows why.
 * NO for any other link, which the caller handles. */
+ (BOOL)openLink:(NSString *)link;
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
