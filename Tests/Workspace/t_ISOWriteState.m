/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_ISOWriteState - writing an image to a device moves through its states
 * in one order only, and a finished write stays finished. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../Workspace/ISOWrite/ISOWriteState.h"

static ISOWriteState
run(ISOWriteState state, const ISOWriteEvent *events, int count)
{
  int i;

  for (i = 0; i < count; i++) {
    state = ISOWriteStateAfterEvent(state, events[i]);
  }
  return state;
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  ISOWriteEvent written[] = {ISOWriteEventValidate, ISOWriteEventConfirm, ISOWriteEventUnmount,
                             ISOWriteEventWrite, ISOWriteEventVerify, ISOWriteEventSucceed};
  ISOWriteEvent declined[] = {ISOWriteEventValidate, ISOWriteEventConfirm, ISOWriteEventDecline};
  ISOWriteEvent stopped[] = {ISOWriteEventValidate, ISOWriteEventConfirm, ISOWriteEventUnmount,
                             ISOWriteEventWrite, ISOWriteEventStopped};

  PASS(run(ISOWriteStateIdle, written, 6) == ISOWriteStateCompleted,
       "validate, confirm, unmount, write and verify end completed");
  PASS(run(ISOWriteStateIdle, written, 4) == ISOWriteStateWriting, "the write runs after unmounting");
  PASS(run(ISOWriteStateIdle, declined, 3) == ISOWriteStateCancelled,
       "declining the confirmation cancels");
  PASS(run(ISOWriteStateIdle, stopped, 5) == ISOWriteStateCancelled, "Stop while writing cancels");

  PASS(ISOWriteStateAfterEvent(ISOWriteStateUnmounting, ISOWriteEventStopped)
         == ISOWriteStateUnmounting,
       "there is nothing to stop before the write runs");
  PASS(ISOWriteStateAfterEvent(ISOWriteStateCompleted, ISOWriteEventStopped)
         == ISOWriteStateCompleted,
       "a Stop after the image was written does not turn it into a cancelled write");
  PASS(ISOWriteStateAfterEvent(ISOWriteStateWriting, ISOWriteEventSucceed)
         == ISOWriteStateCompleted,
       "a write without verification completes");

  PASS(ISOWriteStateAfterEvent(ISOWriteStateUnmounting, ISOWriteEventFail) == ISOWriteStateFailed,
       "an unfinished write can fail");
  PASS(ISOWriteStateAfterEvent(ISOWriteStateCancelled, ISOWriteEventFail) == ISOWriteStateCancelled
         && ISOWriteStateAfterEvent(ISOWriteStateCompleted, ISOWriteEventFail)
              == ISOWriteStateCompleted,
       "a finished write stays as it finished");
  PASS(ISOWriteStateAfterEvent(ISOWriteStateIdle, ISOWriteEventWrite) == ISOWriteStateIdle,
       "nothing is written without being confirmed and unmounted first");
  PASS(ISOWriteStateIsFinished(ISOWriteStateVerifying) == NO
         && ISOWriteStateIsFinished(ISOWriteStateFailed),
       "only completed, failed and cancelled are finished");

  [pool release];
  return 0;
}
