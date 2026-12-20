/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Hide, unhide and quit of an application that does not announce itself
 * (S-PLAT-305): which windows the requests reach and how long the process
 * gets to close them. */

#ifndef GW_DOCK_APP_CONTROL_H
#define GW_DOCK_APP_CONTROL_H

#import <Foundation/Foundation.h>

/* Seconds a process gets to close its windows before it is ended. */
extern const NSTimeInterval GWDockQuitGraceInterval;

/* The window ids (NSNumber) of the objects in windows (GWClientWindow)
 * whose process is in pids. */
NSArray *GWDockWindowIDsOfProcesses(NSArray *windows, NSSet *pids);

#endif
