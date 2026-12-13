/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Runs a helper tool and follows what it writes to its standard error, line
 * by line. Whether it worked is its exit status alone: sudo refusing the
 * password, or a helper that is killed, writes no error line. */
@interface GWHelperTask : NSObject

/* Launches task and waits for it, handing each line it writes to standard
 * error to handler (on the calling thread). shouldStop is asked about ten
 * times a second; once it says YES, the task is terminated. YES when the
 * task ran to the end and exited with status 0. Otherwise error gets the
 * text of the first "ERROR: " line, or else the last line written that is
 * not a "PROGRESS:" or "INFO:" report, or else the exit status; it gets nil
 * when the task was stopped. Its standard output is discarded. */
+ (BOOL)runTask:(NSTask *)task
    lineHandler:(void (^)(NSString *line))handler
     shouldStop:(BOOL (^)(void))shouldStop
          error:(NSString **)error;

@end
