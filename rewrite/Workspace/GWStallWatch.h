/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Notices when the main thread stops turning its run loop (S-SHELL-350):
 * a timer on the main run loop marks each turn, and a thread of its own
 * looks at the marks.  Once no turn came for the threshold, it reports
 * with the main thread's stack where the system can take one (a signal
 * makes the main thread record its own stack), again with a new stack at
 * three and five times the threshold while the stall lasts, and once more
 * when the main thread turns at last, with how long the stall lasted.  It
 * costs a timer and a thread that wake a few times a second.
 *
 * Start and stop on the main thread.  The reports run on the watching
 * thread, as the main thread is the one that is stuck. */

#import <Foundation/Foundation.h>

/* The defaults key that turns the watch on in the application. */
extern NSString *const GWStallWatchDefaultsKey;

/* stalled is how long the main thread has not turned its run loop; stack
 * is its stack, one line a frame, innermost first, while the stall lasts
 * (empty where no stack can be taken), and nil when the stall is over. */
typedef void (^GWStallReport)(NSTimeInterval stalled, NSArray *stack);

@interface GWStallWatch : NSObject

- (instancetype)initWithThreshold:(NSTimeInterval)threshold report:(GWStallReport)report;

/* NO when it is already running. */
- (BOOL)start;
- (void)stop;

/* A report that writes the stall to the log. */
+ (GWStallReport)logReport;

@end
