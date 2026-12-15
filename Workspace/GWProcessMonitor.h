/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef GWPROCESSMONITOR_H
#define GWPROCESSMONITOR_H

#import <Foundation/Foundation.h>

/**
 * Monitors process lifetime using kernel-optimized mechanisms:
 *
 *  - Linux: pidfd_open() + poll()  (kernel 5.3+)
 *  - BSD:   kqueue() + EVFILT_PROC + NOTE_EXIT
 *  - Fallback: NSTimer-based kill(pid, 0) polling
 *
 * This is the primary path for detecting application termination
 * in the Dock.  It is more robust than NSWorkspace notifications
 * (which only fire for GNUstep apps cleanly launched via NSWorkspace)
 * and avoids the PID-reuse race inherent to kill(pid,0) polling.
 */
/**
 * Whether a process name as the kernel reports it names the application
 * appName, ignoring case.  The kernel keeps at most nameLimit characters of
 * a name, so a process name of exactly that length matches an application
 * whose name starts with it.  A part of the name is not enough: the process
 * "sh" is not the application "Finish".
 */
BOOL GWProcessNameMatches(NSString *processName, NSString *appName,
                          NSUInteger nameLimit);

/* Where one registration for the exit of a process stands. The exit is
 * found on the monitor's thread and reported on the main thread a moment
 * later; a registration given up in between must not hear of it, so the
 * state, not the monitor's table, decides whether the handler runs.
 *
 *   Watching   the process is watched
 *   Exited     the process exited and the handler ran (once)
 *   Cancelled  the owner gave the registration up; the handler never runs
 */
typedef enum GWProcessWatchState {
  GWProcessWatchWatching = 0,
  GWProcessWatchExited,
  GWProcessWatchCancelled
} GWProcessWatchState;

@interface GWProcessWatch : NSObject
- (pid_t)pid;
- (GWProcessWatchState)state;
/* Watching -> Cancelled; the others stay. Main thread only. */
- (void)cancel;
@end

@interface GWProcessMonitor : NSObject

+ (instancetype)sharedMonitor;


/**
 * Synchronously check whether a process or any direct child of it is still
 * running.  Used as a lightweight poll (e.g. by the Dock while an icon bounces)
 * as a complement to the event-driven addPID: monitoring, so a process that
 * dies while an animation is in flight can be detected immediately.
 */
- (BOOL)processOrChildrenAlive:(pid_t)pid;

/**
 * Synchronously check whether any live process of this session (current
 * user, current X display) matches the given app name.
 * Used by the Dock launch bounce when no PID was ever bound (a launch that
 * failed before creating a process), where there is no PID to poll.
 */
- (BOOL)processNamedAlive:(NSString *)name;

@end

/* Shared by every platform's monitor. */
@interface GWProcessMonitor (Watching)
/**
 * Watches a process for its exit.  The handler runs on the main thread when
 * the process exits, at most once and never after -cancel.  A later watch of
 * the same PID takes its place: only one is told.  nil for a PID <= 0.
 */
- (GWProcessWatch *)watchPID:(pid_t)pid handler:(void (^)(pid_t pid))handler;
@end

#endif
