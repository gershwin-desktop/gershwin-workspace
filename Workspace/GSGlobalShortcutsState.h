/* GSGlobalShortcutsState.h - whether the global shortcuts are in force.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GS_GLOBAL_SHORTCUTS_STATE_H
#define GS_GLOBAL_SHORTCUTS_STATE_H

/* One state rather than a running flag next to an X connection, a run loop
 * watcher and grabs that were each only released when the flag was set: a
 * start that failed halfway, as one with no shortcuts configured did, left
 * the connection open, its grab of Alt+W in force and its events unread, and
 * no shortcut added later was ever grabbed.
 *
 *   Stopped    no X connection; nothing grabbed
 *   Running    the shortcuts are grabbed and their key presses handled
 *   Suspended  the shortcuts are let go for a while (the preferences record
 *              a new key combination), the connection stays
 *
 * Transitions:
 *   Started       Stopped -> Running; Running, Suspended stay
 *   Stop          any -> Stopped
 *   Disable       Running -> Suspended; the others stay
 *   Enable        Suspended -> Running; the others stay
 *   Reconfigured  Suspended -> Running (the new shortcuts are grabbed);
 *                 the others stay
 *
 * Plain C so the table can be walked headless (t_GSGlobalShortcutsState). */

typedef enum GSGlobalShortcutsState {
  GSGlobalShortcutsStopped = 0,
  GSGlobalShortcutsRunning,
  GSGlobalShortcutsSuspended
} GSGlobalShortcutsState;

typedef enum GSGlobalShortcutsEvent {
  GSGlobalShortcutsEventStarted = 0,
  GSGlobalShortcutsEventStop,
  GSGlobalShortcutsEventDisable,
  GSGlobalShortcutsEventEnable,
  GSGlobalShortcutsEventReconfigured
} GSGlobalShortcutsEvent;

static inline GSGlobalShortcutsState GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsState state,
                                                                      GSGlobalShortcutsEvent event)
{
  switch (event) {
    case GSGlobalShortcutsEventStarted:
      return (state == GSGlobalShortcutsStopped) ? GSGlobalShortcutsRunning : state;
    case GSGlobalShortcutsEventStop:
      return GSGlobalShortcutsStopped;
    case GSGlobalShortcutsEventDisable:
      return (state == GSGlobalShortcutsRunning) ? GSGlobalShortcutsSuspended : state;
    case GSGlobalShortcutsEventEnable:
    case GSGlobalShortcutsEventReconfigured:
      return (state == GSGlobalShortcutsSuspended) ? GSGlobalShortcutsRunning : state;
  }
  return state;
}

#endif
