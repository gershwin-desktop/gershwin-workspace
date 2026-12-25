/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which windows belong to which application, the processes behind them
 * and when they end (S-PLAT-502 to S-PLAT-507).  Pure rules plus the
 * per-system process table; no window system needed. */

#ifndef GW_APPLICATION_WINDOWS_H
#define GW_APPLICATION_WINDOWS_H

#import <Foundation/Foundation.h>

@class GWClientWindow;

/* S-PLAT-502: names compared without case, spaces, hyphens and
 * underscores. */
NSString *GWNormalizedApplicationName(NSString *name);

/* One application the Dock knows: its bundle name and the window classes
 * it declares (for wrapper applications). */
@interface GWApplicationMatcher : NSObject
@property (nonatomic, readonly, copy) NSString *bundleName;
- (instancetype)initWithBundleName:(NSString *)name windowClasses:(NSArray *)classes;

/* Whether the class hint names this application. */
- (BOOL)matchesClassOfWindow:(GWClientWindow *)window;

/* S-PLAT-502, S-PLAT-503: whether window belongs to the application whose
 * processes (it and the ones it started) are pids.  A known process
 * decides; without one (pids empty, or a window that publishes none) the
 * class hint must name the application and no other bundle in others.
 * A title alone never identifies a window. */
- (BOOL)ownsWindow:(GWClientWindow *)window processes:(NSSet *)pids others:(NSArray *)others;

/* S-PLAT-504: the one matcher among matchers whose class fits window, nil
 * when none or several fit (guessing would put the wrong icon). */
+ (GWApplicationMatcher *)uniqueMatcherForWindow:(GWClientWindow *)window
                                   amongMatchers:(NSArray *)matchers;
@end

/* S-PLAT-505: the bounded back-off of the scan for a launched
 * application's windows. */
@interface GWScanSchedule : NSObject
- (instancetype)initWithFirstDelay:(NSTimeInterval)delay;
/* The delay before the next attempt: doubling to a cap of ten seconds.  A
 * negative value after twenty attempts: give up. */
- (NSTimeInterval)nextDelay;
@property (nonatomic, readonly) NSUInteger attempts;
@end

extern const NSTimeInterval GWScanDelayCap;
extern const NSUInteger GWScanAttemptLimit;

/* S-PLAT-507: the process table, read per system through one adapter. */
@interface GWProcessTree : NSObject
/* The live table; empty where the system offers none to read. */
+ (GWProcessTree *)currentTree;
/* For tests: pid -> parent pid. */
- (instancetype)initWithParents:(NSDictionary *)parents;
- (int)parentOfPid:(int)pid;
/* pid and every process below it. */
- (NSSet *)processesStartedBy:(int)pid;
/* Whether pid is a process that has not ended.  A zombie has ended: a
 * launcher whose parent never waits for it stays in the table as one. */
+ (BOOL)processIsRunning:(int)pid;
/* pid -> process name (the kernel keeps 15 characters) of the processes
 * of user uid; of every process when uid is negative. */
+ (NSDictionary *)processNamesOfUser:(int)uid;
/* The program file pid runs, nil when the system does not tell (S-DOCK-068:
 * what a plain X11 program is kept in the Dock as when it has no desktop
 * entry).  Reads only the process table, never the program. */
+ (NSString *)executableOfProcess:(int)pid;
@end

/* S-PLAT-506: one watch of one process.  The handler runs once, on the
 * main thread, and never after -cancel. */
@interface GWProcessWatch : NSObject
/* A second watch of the same pid replaces the first, which is cancelled. */
+ (GWProcessWatch *)watchProcess:(int)pid handler:(void (^)(int pid))handler;
- (void)cancel;
@property (nonatomic, readonly) int pid;
/* "pidfd", "kqueue" or "poll": how the exit is found. */
@property (nonatomic, readonly, copy) NSString *mechanism;
@end

#endif
