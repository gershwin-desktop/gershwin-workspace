/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolRun.h"

@implementation GWToolRun

- (id)initWithTarget:(id)target makeTask:(SEL)makeTask ended:(SEL)ended
{
  self = [super init];
  if (self != nil)
    {
      _target = target;
      _makeTask = makeTask;
      _ended = ended;
    }
  return self;
}

- (void)dealloc
{
  /* A task still running goes on; nobody is told when it ends. */
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_task release];
  [super dealloc];
}

- (GWToolRunState)state
{
  return _state;
}

- (void)launch
{
  NSTask *task = [_target performSelector: _makeTask];

  _state = GWToolRunIdle;
  if (task == nil)
    {
      return;
    }
  [[NSNotificationCenter defaultCenter] addObserver: self
                                           selector: @selector(taskDidTerminate:)
                                               name: NSTaskDidTerminateNotification
                                             object: task];
  NS_DURING
    {
      [task launch];
      _task = [task retain];
      _state = GWToolRunRunning;
    }
  NS_HANDLER
    {
      [[NSNotificationCenter defaultCenter] removeObserver: self
                                                      name: NSTaskDidTerminateNotification
                                                    object: task];
      NSLog(@"GWToolRun: cannot start %@: %@", [task launchPath], localException);
    }
  NS_ENDHANDLER;
}

- (void)request
{
  switch (_state)
    {
    case GWToolRunIdle:
      [self launch];
      break;
    case GWToolRunRunning:
    case GWToolRunRunningThenAgain:
      _state = GWToolRunRunningThenAgain;
      break;
    }
}

- (void)taskDidTerminate:(NSNotification *)notification
{
  NSTask *task = [[_task retain] autorelease];
  BOOL again = (_state == GWToolRunRunningThenAgain);

  [[NSNotificationCenter defaultCenter] removeObserver: self
                                                  name: NSTaskDidTerminateNotification
                                                object: task];
  [_task release];
  _task = nil;
  _state = GWToolRunIdle;
  [_target performSelector: _ended withObject: task];
  /* As a request: the target may have asked for a run itself meanwhile. */
  if (again)
    {
      [self request];
    }
}

@end
