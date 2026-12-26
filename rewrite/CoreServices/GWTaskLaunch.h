/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <Foundation/Foundation.h>

/* Launches task from a thread that runs for as long as the process does
 * (S-OPS-708).  GNUstep hands a task's termination notice to the thread
 * that launched it, from whichever thread's run loop collects the task
 * first; when the launching thread ends between its check that the
 * thread still runs and the hand-over, the collecting thread gets an
 * exception.  Worker threads that run tools end at any time, so none of
 * them launches a task itself: the notice always goes to this thread,
 * whose run loop also takes it.  NSTaskDidTerminateNotification is
 * therefore posted on that thread; whoever needs it on its own thread
 * launches the task there instead (the main thread, which outlives every
 * task).  Returns NO and sets reason when the task did not start. */
FOUNDATION_EXPORT BOOL GWLaunchTask(NSTask *task, NSString **reason);
