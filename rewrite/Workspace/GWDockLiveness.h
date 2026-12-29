/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Whether a launched application is still alive, and the names and
 * processes a tile falls back to (S-DOCK-023, S-DOCK-057, S-PLAT-504).
 * Pure decisions over a reading of the process table and the window
 * list. */

#ifndef GW_DOCK_LIVENESS_H
#define GW_DOCK_LIVENESS_H

#import <Foundation/Foundation.h>

/* Seconds a launch that left no process is given before its name is
 * checked. */
extern const NSTimeInterval GWLaunchGraceInterval;

/* Seconds an answer that walked the process table is kept. */
extern const NSTimeInterval GWLivenessCacheInterval;

/* S-DOCK-023: whether a launch lives.  processes are the launched process
 * and the ones it started (a launcher may be gone while its child runs),
 * isRunning says whether one has not ended, age is the seconds since the
 * launch, and ownNames (pid to name) are the processes of this user.  With
 * no process alive the launch has a grace period, then it lives only while
 * a process of the user is named for name. */
BOOL GWLaunchIsAlive(NSSet *processes, BOOL (^isRunning)(int pid), NSTimeInterval age,
                     NSString *name, NSDictionary *ownNames);

/* Whether a process called processName is the application name: the kernel
 * keeps 15 characters of a process name, so only those are compared. */
BOOL GWProcessNameMatches(NSString *processName, NSString *name);

/* S-DOCK-057: the name of a tile for a caller: its own name, else the bundle
 * name of path, else (a sudo re-exec has no bundle) its process name; nil
 * when there is nothing to go by. */
NSString *GWDockApplicationName(NSString *name, NSString *path, NSString *processName);

/* S-PLAT-504: the process of an application whose process may have changed
 * (a restart, a re-exec under sudo): recorded while it runs, else the
 * running process of the first window (GWClientWindow objects) whose class
 * is one of classes; 0 when there is none. */
int GWRediscoveredProcess(int recorded, BOOL (^isRunning)(int pid), NSArray *windows,
                          NSArray *classes);

/* S-DOCK-070: the process a kept program's tile follows: the lowest of pids
 * (numbers, the processes of the program's windows) that isRunning says
 * has not ended, as the lowest is the one that started the others; 0 when
 * there is none. */
int GWLivingProcess(NSSet *pids, BOOL (^isRunning)(int pid));

/* One value read at most once per GWLivenessCacheInterval. */
@interface GWLivenessCache : NSObject
- (id)valueAt:(NSTimeInterval)now load:(id (^)(void))load;
@end

#endif
