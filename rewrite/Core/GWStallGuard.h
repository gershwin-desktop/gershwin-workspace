/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* File system calls the main thread makes on a volume that can stop
 * answering (a network share, a FUSE program whose server hangs).  Such a
 * call waits for as long as the server does, and the application with it
 * (PLAN 4.3, "FUSE that hangs").  The guard runs the call on a thread of
 * its own and waits a bounded time.  A volume whose call did not come back
 * counts as stalled until it does: later calls on it give up at once, so a
 * stalled share costs one wait and one blocked thread, not one per call.
 * When the call comes back, the volume answers again and observers are
 * told, so what was left out can be read again.
 *
 * Calls on any other volume run at once on the calling thread: local disks
 * pay nothing. */

#import <Foundation/Foundation.h>

/* The mount point of the volume holding path when that volume can stop
 * answering, else nil.  Must not touch the file system: it would hang. */
typedef NSString * (^GWStallVolumeResolver)(NSString *path);

/* Posted on the main thread when a stalled volume answers again; the
 * object is its mount point. */
extern NSString *const GWStallGuardVolumeDidRecoverNotification;

@interface GWStallGuard : NSObject

/* Which paths are on a volume that can stall; by default none.  The
 * application installs the mount table's test for network shares. */
+ (void)setVolumeResolver:(GWStallVolumeResolver)resolver;

/* How long a call may take before its volume counts as stalled; 0.25 s by
 * default. */
+ (NSTimeInterval)patience;
+ (void)setPatience:(NSTimeInterval)patience;

/* YES when path is on a volume that can stall. */
+ (BOOL)mayStallAtPath:(NSString *)path;

/* The mount point of that volume, nil for a path on a volume that cannot
 * stall.  Asks the resolver alone, never the file system. */
+ (NSString *)stallVolumeOfPath:(NSString *)path;

/* YES while a call on the volume of path has not come back. */
+ (BOOL)isStalledAtPath:(NSString *)path;

/* Runs work for path.  Answers YES with its result in *result when it
 * finished within the patience (or ran at once); NO when the volume is or
 * became stalled.  Then work, if it started, goes on on its own thread,
 * and late, when given, gets its result on the main thread once it comes
 * back.  When the volume was stalled already, work does not run and late
 * is not called. */
+ (BOOL)performWork:(id (^)(void))work
            forPath:(NSString *)path
             result:(id *)result
               late:(void (^)(id result))late;

@end

/* -[NSFileManager fileExistsAtPath:isDirectory:] through the guard.  Answers
 * NO with *known NO when the volume does not answer. */
BOOL GWGuardedFileExists(NSString *path, BOOL *isDirectory, BOOL *known);
