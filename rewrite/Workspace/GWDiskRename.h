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

/* Posted on the main thread before a disk's label is written, with its
 * mount point under "path": a file system that must be unmounted for it
 * goes away and comes back, maybe under a new folder (S-PLAT-611), and
 * that is no removal. */
extern NSString *const GWDiskWillRenameNotification;
/* Posted on the main thread when that is over; the info holds the old mount
 * point under "path" and, after a rename, the new name under "name" and the
 * mount point it has now under "newPath", else the reason under "error". */
extern NSString *const GWDiskDidRenameNotification;

/* The disk's name as the desktop shows it: its label, else its folder's
 * name; nil when path is no mounted disk's root. */
NSString *GWDiskNameAtPath(NSString *path);
/* Only where the label can be written and read back (S-PLAT-611). */
BOOL GWCanRenameDiskAtPath(NSString *path);
/* The name is first shaped to what the disk's format takes; a name that
 * changes is shown to the user, who may cancel.  done runs on the main
 * thread with nil (also after a cancel), or the reason of a failure. */
void GWRenameDiskAtPath(NSString *path, NSString *name, void (^done)(NSString *error));
