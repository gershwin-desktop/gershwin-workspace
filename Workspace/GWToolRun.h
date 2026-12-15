/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* A tool that rebuilds something from what is on disk (make_services,
 * fc-cache) runs one copy at a time. A change seen while it runs may have
 * come after it read that part of the disk, so the tool runs once more
 * when it ends, however many changes came meanwhile; copies run side by
 * side would only slow each other down and write the same files.
 *
 * States: Idle, Running, RunningThenAgain.
 * Transitions:
 *   Request   Idle -> Running (the tool is started); Running ->
 *             RunningThenAgain; RunningThenAgain stays
 *   Ended     Running -> Idle; RunningThenAgain -> Running (started again)
 * A tool that cannot be started leaves the run Idle. */

typedef enum {
  GWToolRunIdle = 0,
  GWToolRunRunning,
  GWToolRunRunningThenAgain
} GWToolRunState;

@interface GWToolRun : NSObject
{
  id _target;
  SEL _makeTask;
  SEL _ended;
  NSTask *_task;
  GWToolRunState _state;
}

/* target (not retained: it owns the run) answers makeTask, -(NSTask *)x,
 * with the task to launch or nil to skip this run, and ended,
 * -(void)x:(NSTask *)task, once a launched task has ended. */
- (id)initWithTarget:(id)target makeTask:(SEL)makeTask ended:(SEL)ended;

- (void)request;

- (GWToolRunState)state;

@end
