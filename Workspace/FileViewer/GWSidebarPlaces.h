/*
 * GWSidebarPlaces.h - the user's own folders the sidebar lists.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_SIDEBAR_PLACES_H
#define GW_SIDEBAR_PLACES_H

#import <Foundation/Foundation.h>

/* The paths to list under the user's header, in order: the Desktop, the
 * home folder, then Applications, Documents, Downloads, Music, Pictures
 * and Videos in it.  A folder that is not there is left out; the home
 * folder always comes. */
NSArray *GWSidebarPlacePaths(NSString *home);

#endif
