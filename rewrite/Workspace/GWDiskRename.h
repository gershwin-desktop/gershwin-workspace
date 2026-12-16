/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Renaming a disk from its Info window (S-INSP-202, S-PLAT-611).  The work
 * is GWVolumes's; the label helper of the bundle runs as root through the
 * elevation tool, on a thread of its own so the password prompt never
 * blocks the windows.  A rename is announced to the desktop and the Info
 * windows (S-INSP-301). */

#import <Foundation/Foundation.h>

/* Posted on the main thread after a disk got a new name; the info holds
 * the mount point under "path" and the name under "name". */
extern NSString *const GWDiskDidRenameNotification;

/* The disk's name as the desktop shows it: its label, else its folder's
 * name; nil when path is no mounted disk's root. */
NSString *GWDiskNameAtPath(NSString *path);
/* Only where the label can be written and read back (S-PLAT-611). */
BOOL GWCanRenameDiskAtPath(NSString *path);
/* done runs on the main thread with nil, or the reason of a failure. */
void GWRenameDiskAtPath(NSString *path, NSString *name, void (^done)(NSString *error));
