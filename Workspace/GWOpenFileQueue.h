/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * Files waiting for an application that runs but cannot take them yet.
 *
 * Workspace opens a selection one file at a time.  The first file starts
 * the application with -GSFilePath; the next ones follow a moment later,
 * while the application is still starting and has not registered its
 * connection.  They wait here, per application and in the order they came,
 * and go out once the application can be asked.  A file that comes while
 * others wait joins them, so none overtakes another, and none overtakes the
 * file the application was started with: until the application reports
 * that it finished launching, which is after it opened that one, the files
 * wait even when its connection is up.
 *
 * A timer on the main run loop tries again; nothing here blocks.  The files
 * are given up, and the delegate is told, when the process ends or when the
 * application does not connect in time.
 */
#import <Foundation/Foundation.h>

@class GWOpenFileQueue;

typedef enum {
  GWOpenRequestFile,          /* -application:openFile:, then deactivate */
  GWOpenRequestFileWithoutUI, /* -application:openFileWithoutUI: */
  GWOpenRequestTempFile       /* -application:openTempFile:, then deactivate */
} GWOpenRequestKind;

typedef enum {
  GWOpenGiveUpExited,        /* the process ended */
  GWOpenGiveUpTimedOut,      /* no connection within the timeout */
  GWOpenGiveUpDeliveryFailed /* the application could not be reached */
} GWOpenGiveUpReason;

@protocol GWOpenFileQueueDelegate
/* The application's connection, or nil while it has none.  Must not run
 * the run loop for long. */
- (id)openFileQueue:(GWOpenFileQueue *)queue applicationForKey:(NSString *)key;
- (BOOL)openFileQueue:(GWOpenFileQueue *)queue isProcessAliveForKey:(NSString *)key;
/* Hands one file to the application; NO when that failed. */
- (BOOL)openFileQueue:(GWOpenFileQueue *)queue
          deliverPath:(NSString *)path
                 kind:(GWOpenRequestKind)kind
        toApplication:(id)application
               forKey:(NSString *)key;
/* A file has joined the waiting ones.  The application cannot take it yet,
 * but whatever of it already runs should come forward now, not once the
 * file goes out: a program that never connects (an X11 program in a
 * bundle) would otherwise not come forward at all. */
- (void)openFileQueue:(GWOpenFileQueue *)queue didQueuePath:(NSString *)path forKey:(NSString *)key;
- (void)openFileQueue:(GWOpenFileQueue *)queue
     didGiveUpOnPaths:(NSArray *)paths
               forKey:(NSString *)key
               reason:(GWOpenGiveUpReason)reason;
@end

/* YES when the application at path is a GNUstep application, which
 * registers a connection once it has started.  Other programs (X11
 * programs in a wrapper, AppImages, plain executables) never do. */
BOOL GWOpenFileQueueApplicationWillConnect(NSString *appPath);

/* Words for a reason, for the log. */
NSString *GWOpenFileQueueReasonDescription(GWOpenGiveUpReason reason);

@interface GWOpenFileQueue : NSObject {
  id<GWOpenFileQueueDelegate> _delegate;
  NSMutableDictionary *_entries;   /* key -> GWOpenFileQueueEntry */
  NSMutableDictionary *_launching; /* key -> NSDate of the launch */
  NSTimer *_timer;
  NSArray *_modes;
  NSTimeInterval _retryInterval;
  NSTimeInterval _timeout;
  NSTimeInterval _launchGrace;
  BOOL _pumping;
}

/* The delegate is not retained. */
- (instancetype)initWithDelegate:(id<GWOpenFileQueueDelegate>)delegate;

/* The run loop modes the tries run in (default: the default mode). */
- (void)setRunLoopModes:(NSArray *)modes;
/* Seconds between tries (default 0.2). */
- (void)setRetryInterval:(NSTimeInterval)interval;
/* Seconds a file waits for a connection before it is given up (default
 * 30); also how long a launch counts as unfinished. */
- (void)setTimeout:(NSTimeInterval)timeout;
/* Seconds after its launch that the files wait for an application that
 * does not report that it finished launching, before it is asked for its
 * connection all the same (default 3). */
- (void)setLaunchGrace:(NSTimeInterval)grace;

/* The application was just started with a file of its own. */
- (void)noteLaunchForKey:(NSString *)key;
/* The application reported that it finished launching. */
- (void)applicationDidFinishLaunchingForKey:(NSString *)key;
/* The process ended: the waiting files are given up. */
- (void)applicationTerminatedForKey:(NSString *)key;

/* YES when a file for this application must wait rather than go out now:
 * others wait, or the application has not finished launching. */
- (BOOL)mustQueueForKey:(NSString *)key;
- (void)enqueuePath:(NSString *)path kind:(GWOpenRequestKind)kind forKey:(NSString *)key;
/* The files waiting for this application, in order. */
- (NSArray *)pendingPathsForKey:(NSString *)key;
/* YES when nothing waits and no timer runs. */
- (BOOL)isIdle;

/* One try for every application now, as the timer does. */
- (void)pump;

/* Gives up nothing and drops the timer; the delegate is not called again. */
- (void)invalidate;
@end
