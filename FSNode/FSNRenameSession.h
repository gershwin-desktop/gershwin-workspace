/* FSNRenameSession.h - where renaming an item in place stands.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_RENAME_SESSION_H
#define FSN_RENAME_SESSION_H

#import <Foundation/Foundation.h>

/* One phase for the whole session rather than a timer, an editor and a
 * committing view that were each tested for nil: the combinations those
 * allowed included a scheduled rename firing while the alert of the last one
 * was still up, and one starting in a view that was gone.
 *
 *   Idle        nothing is being renamed
 *   Scheduled   a click on the name of the only selected item waits the
 *               double-click interval (a second click opens it instead)
 *   Editing     the name is open for typing
 *   Committing  the typed name is being checked and applied; its alerts run
 *               a modal loop
 *
 * Transitions:
 *   Schedule     Idle, Scheduled -> Scheduled; Editing, Committing stay
 *                (a press ends editing before a view schedules)
 *   Cancel       Scheduled -> Idle (another press, a double click, the view
 *                going away); the others stay
 *   Begin        Idle, Scheduled -> Editing (the timer fired or Return was
 *                pressed, and the view gave an editor); Editing and
 *                Committing stay
 *   EndKeeping   Editing -> Idle (Escape, the view going away)
 *   EndCommitting Editing -> Committing (Return, a click elsewhere, another
 *                window)
 *   Applied      Committing -> Idle
 *
 * Foundation-only so the table can be walked headless (t_FSNRenameSession). */

typedef enum FSNRenamePhase {
  FSNRenameIdle = 0,
  FSNRenameScheduled,
  FSNRenameEditing,
  FSNRenameCommitting
} FSNRenamePhase;

typedef enum FSNRenameEvent {
  FSNRenameEventSchedule = 0,
  FSNRenameEventCancel,
  FSNRenameEventBegin,
  FSNRenameEventEndKeeping,
  FSNRenameEventEndCommitting,
  FSNRenameEventApplied
} FSNRenameEvent;

static inline FSNRenamePhase FSNRenamePhaseAfterEvent(FSNRenamePhase phase, FSNRenameEvent event)
{
  switch (event) {
    case FSNRenameEventSchedule:
      return (phase == FSNRenameIdle || phase == FSNRenameScheduled) ? FSNRenameScheduled : phase;
    case FSNRenameEventCancel:
      return (phase == FSNRenameScheduled) ? FSNRenameIdle : phase;
    case FSNRenameEventBegin:
      return (phase == FSNRenameIdle || phase == FSNRenameScheduled) ? FSNRenameEditing : phase;
    case FSNRenameEventEndKeeping:
      return (phase == FSNRenameEditing) ? FSNRenameIdle : phase;
    case FSNRenameEventEndCommitting:
      return (phase == FSNRenameEditing) ? FSNRenameCommitting : phase;
    case FSNRenameEventApplied:
      return (phase == FSNRenameCommitting) ? FSNRenameIdle : phase;
  }
  return phase;
}

#endif
