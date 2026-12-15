/* MDExtractionState.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef MD_EXTRACTION_STATE_H
#define MD_EXTRACTION_STATE_H

#import <Foundation/Foundation.h>

/* Whether mdextractor is walking the indexed folders. A walk turns the run
 * loop between files, so a change of settings arrives in the middle of
 * one. It used to start a second walk inside the first when indexing was
 * switched off and on again before the first noticed, and a walk ended by
 * starting the next one from within itself.
 *
 * Phases: Idle, Running, Stopping (asked to stop, not out of the walk yet).
 * Transitions:
 *   Request    Idle -> a walk begins (the caller runs it);
 *              Running, Stopping -> another walk follows this one
 *   Stop       Running -> Stopping; no walk follows
 *   BeginWalk  -> Running, nothing follows yet
 *   WalkEnded  -> Running again when a walk is to follow, else Idle
 *
 * Foundation-only so the table can be walked headless
 * (t_MDExtractionState). */

typedef enum {
  MDExtractionIdle = 0,
  MDExtractionRunning,
  MDExtractionStopping
} MDExtractionPhase;

typedef struct {
  MDExtractionPhase phase;
  BOOL walkFollows;
} MDExtraction;

/* YES when the caller is to run a walk now; otherwise the running one is
 * followed by another. */
static inline BOOL
MDExtractionRequest(MDExtraction *extraction)
{
  if (extraction->phase == MDExtractionIdle) {
    return YES;
  }
  extraction->walkFollows = YES;
  return NO;
}

static inline void
MDExtractionStop(MDExtraction *extraction)
{
  if (extraction->phase == MDExtractionRunning) {
    extraction->phase = MDExtractionStopping;
  }
  extraction->walkFollows = NO;
}

static inline void
MDExtractionBeginWalk(MDExtraction *extraction)
{
  extraction->phase = MDExtractionRunning;
  extraction->walkFollows = NO;
}

/* YES when another walk is to run now. */
static inline BOOL
MDExtractionWalkEnded(MDExtraction *extraction)
{
  if (extraction->walkFollows) {
    return YES;
  }
  extraction->phase = MDExtractionIdle;
  return NO;
}

/* Whether the walk is to go on: a walk asked to stop leaves at the next
 * file, and changes seen meanwhile are not held back for it. */
static inline BOOL
MDExtractionIsRunning(MDExtraction extraction)
{
  return extraction.phase == MDExtractionRunning;
}

#endif
