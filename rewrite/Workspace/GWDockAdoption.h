/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Applications already running when Workspace starts, found by their
 * windows (S-PLAT-504, S-PLAT-505).  Pure decisions over a reading of the
 * client list; the matching rule itself is GWApplicationMatcher's. */

#ifndef GW_DOCK_ADOPTION_H
#define GW_DOCK_ADOPTION_H

#import <Foundation/Foundation.h>

/* The application bundles in the system's application folders, one level
 * deep. */
NSArray *GWInstalledApplicationPaths(void);

/* For each bundle of bundlePaths the process of the first window (a
 * GWClientWindow, skipping taskbar-less ones and ones with no process)
 * that belongs to that bundle alone: dictionaries "path" and "pid" (an
 * NSNumber).  A window whose class fits no bundle or several is left out
 * (S-PLAT-504). */
NSArray *GWAdoptionsForWindows(NSArray *windows, NSArray *bundlePaths);

/* S-PLAT-505: what of adoptions is still to be applied.  Nothing when the
 * scan that read them (scan) was superseded by current; entries whose
 * path already has a known process (knownPids, path to NSNumber) drop. */
NSArray *GWAdoptionsToApply(NSArray *adoptions,
                            NSUInteger scan,
                            NSUInteger current,
                            NSDictionary *knownPids);

/* S-PLAT-505: a launch notice for a tile that already knows its process is
 * ignored. */
BOOL GWLaunchNoticeIsRedundant(int knownPid);

#endif
