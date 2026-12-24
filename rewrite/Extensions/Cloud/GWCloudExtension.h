/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Cloud extension (Extensions.md, S-EXT-201 to S-EXT-209): while Cloud
 * Storage is turned on in the system's Sharing preferences, which it
 * follows without a restart, the context menu of a
 * selection has a Cloud submenu that copies to a storage, opens a storage
 * as a folder, disconnects it, and adds and removes storages.  The work is
 * done by rclone's remote control daemon through CloudRCClient, always off
 * the main thread. */

#import "GWExtension.h"

@interface GWCloudExtension : NSObject <GWWorkspaceExtension>
@end
