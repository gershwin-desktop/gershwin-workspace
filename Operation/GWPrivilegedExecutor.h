/*
 * GWPrivilegedExecutor.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_PRIVILEGED_EXECUTOR_H
#define GW_PRIVILEGED_EXECUTOR_H

#import "FileOpInfo.h"
#import <Foundation/Foundation.h>

@class GWPrivilegedExecutor;

/* What the operation learns about its root side beyond FileOpInfoProtocol. */
@protocol GWPrivilegedExecutorOwner <FileOpInfoProtocol>

/* The root side went away before the operation was done with it: sudo
 * did not run it (authorized NO: no password, or the wrong one) or it
 * ended early. errorText is what sudo or the process wrote to its error
 * output. */
- (void)privilegedExecutor:(GWPrivilegedExecutor *)executor
    didEndUnexpectedlyWhenAuthorized:(BOOL)authorized
                           errorText:(NSString *)errorText;

@end

/* The executor of an operation the user may do only as an administrator.
 * It starts Workspace again through sudo -A (the password is asked for by
 * the askpass program) with GWFileOperationHelperFlag, and stands in for
 * the executor there: the operation registers it and talks to it like to
 * an executor thread, and everything the executor there reports arrives
 * on the main thread as the same FileOpInfoProtocol messages. */
@interface GWPrivilegedExecutor : NSObject <FileOpExecutorProtocol, FileOpControlObserver> {
  id<GWPrivilegedExecutorOwner> _owner;
  FileOpControl *_control;
  NSTask *_task;
  NSFileHandle *_input;
  NSFileHandle *_output;
  NSPipe *_errorPipe;
  NSMutableData *_buffer;
  NSData *_operation;
  BOOL _sameName;
  BOOL _authorized;
  BOOL _closed;
}

/* The command that runs the root side: sudo with the askpass program in
 * front of the running Workspace. Tests run their own binary directly. */
+ (NSArray *)commandForHelperExecutable:(NSString *)executable;

/* The owner is kept until the root side has ended. */
- (id)initWithOwner:(id<GWPrivilegedExecutorOwner>)owner control:(FileOpControl *)control;

/* Starts command (launch path first); the root side gets the archived
 * operation dictionary once sudo has let it run. NO if it cannot start. */
- (BOOL)launchCommand:(NSArray *)command
          environment:(NSDictionary *)environment
            operation:(NSData *)opinfo;

/* The operation is done with the root side: its input closes, so the root
 * side, once done, finds nobody to report to and ends. */
- (void)close;

@end

#endif
