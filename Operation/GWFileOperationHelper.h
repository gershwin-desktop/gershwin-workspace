/*
 * GWFileOperationHelper.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_FILE_OPERATION_HELPER_H
#define GW_FILE_OPERATION_HELPER_H

#import <Foundation/Foundation.h>

/* The root side of a file operation the user authorized: Workspace started
 * through sudo with GWFileOperationHelperFlag. It runs the same executor as
 * an ordinary operation and hands everything the executor tells its
 * FileOpInfo over the channel (GWPrivilegedChannel.h), reading the
 * operation, Stop and the answers to its questions from inFd and writing
 * to outFd. Returns the exit status. */
int GWFileOperationHelperMain(int inFd, int outFd);

#endif
