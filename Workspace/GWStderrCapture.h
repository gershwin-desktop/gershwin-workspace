/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_STDERR_CAPTURE_H
#define GW_STDERR_CAPTURE_H

#import <Foundation/Foundation.h>

/* Gets each complete, non-empty line written to standard error, without
 * its newline, on the capture's own thread. */
typedef void (*GWStderrLineFunction)(NSString *line);

/**
 * Sends standard error through a pipe that a thread of its own reads: the
 * thread copies everything to the original standard error and hands each
 * line to lineFunction, which the test protocol keeps the last lines of.
 * NO when it runs already or could not be set up, standard error then
 * stays as it was.  Does nothing on Windows.
 */
BOOL GWStderrCaptureStart(GWStderrLineFunction lineFunction);

/**
 * Hands the lines already written to the function, ends the thread and
 * gives standard error back.  Runs by itself at exit, before Foundation's
 * own clean-up, which must not find the thread still at work.
 */
void GWStderrCaptureStop(void);

#endif
