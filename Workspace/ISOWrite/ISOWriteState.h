/* ISOWriteState.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef ISOWRITESTATE_H
#define ISOWRITESTATE_H

#import <Foundation/Foundation.h>

/* Where writing an image to a device stands. Changed on the main thread
 * only: the thread that runs the helper reports to the main thread instead
 * of setting it, so the state read by the progress row and the Stop button
 * is never half way between two writers.
 *
 * Transitions:
 *   Validate      Idle -> Validating
 *   Confirm       Validating -> Confirming
 *   Decline       Confirming -> Cancelled
 *   Unmount       Confirming -> Unmounting
 *   Write         Unmounting -> Writing
 *   Verify        Writing -> Verifying
 *   Succeed       Writing, Verifying -> Completed (the helper finished the
 *                 image: a Stop asked for at the last moment came too late)
 *   Stopped       Writing -> Cancelled
 *   Fail          any unfinished state -> Failed
 * Completed, Failed and Cancelled are final; every other combination
 * leaves the state unchanged.
 *
 * Foundation-only so the table can be walked headless (t_ISOWriteState). */

typedef NS_ENUM(NSInteger, ISOWriteState) {
  ISOWriteStateIdle = 0,
  ISOWriteStateValidating,
  ISOWriteStateConfirming,
  ISOWriteStateUnmounting,
  ISOWriteStateWriting,
  ISOWriteStateVerifying,
  ISOWriteStateCompleted,
  ISOWriteStateFailed,
  ISOWriteStateCancelled
};

typedef NS_ENUM(NSInteger, ISOWriteEvent) {
  ISOWriteEventValidate,
  ISOWriteEventConfirm,
  ISOWriteEventDecline,
  ISOWriteEventUnmount,
  ISOWriteEventWrite,
  ISOWriteEventVerify,
  ISOWriteEventSucceed,
  ISOWriteEventStopped,
  ISOWriteEventFail
};

static inline BOOL
ISOWriteStateIsFinished(ISOWriteState state)
{
  return state == ISOWriteStateCompleted || state == ISOWriteStateFailed
         || state == ISOWriteStateCancelled;
}

static inline ISOWriteState
ISOWriteStateAfterEvent(ISOWriteState state, ISOWriteEvent event)
{
  switch (event) {
    case ISOWriteEventValidate:
      return (state == ISOWriteStateIdle) ? ISOWriteStateValidating : state;
    case ISOWriteEventConfirm:
      return (state == ISOWriteStateValidating) ? ISOWriteStateConfirming : state;
    case ISOWriteEventDecline:
      return (state == ISOWriteStateConfirming) ? ISOWriteStateCancelled : state;
    case ISOWriteEventUnmount:
      return (state == ISOWriteStateConfirming) ? ISOWriteStateUnmounting : state;
    case ISOWriteEventWrite:
      return (state == ISOWriteStateUnmounting) ? ISOWriteStateWriting : state;
    case ISOWriteEventVerify:
      return (state == ISOWriteStateWriting) ? ISOWriteStateVerifying : state;
    case ISOWriteEventSucceed:
      return (state == ISOWriteStateWriting || state == ISOWriteStateVerifying)
               ? ISOWriteStateCompleted
               : state;
    case ISOWriteEventStopped:
      return (state == ISOWriteStateWriting) ? ISOWriteStateCancelled : state;
    case ISOWriteEventFail:
      return ISOWriteStateIsFinished(state) ? state : ISOWriteStateFailed;
  }
  return state;
}

#endif
