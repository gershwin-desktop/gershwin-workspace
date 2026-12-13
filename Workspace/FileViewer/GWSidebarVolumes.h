/*
 * GWSidebarVolumes.h - the disks the sidebar lists under Volumes.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_SIDEBAR_VOLUMES_H
#define GW_SIDEBAR_VOLUMES_H

#import <Foundation/Foundation.h>

/* The paths of the disks to list under Volumes: the startup disk first,
 * then each disk mounted directly in one of the mount roots, by name.  A
 * folder in a mount root with nothing mounted on it is left out, and so
 * is every path in excluded (the network mounts, listed under Network). */
NSArray *GWSidebarVolumePaths(NSArray *mountRoots, NSSet *excluded);

#endif
