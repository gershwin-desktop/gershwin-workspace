/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_LISTENER_MODES_H
#define GW_LISTENER_MODES_H

/**
 * Lets the application's listener connection, through which other
 * processes reach NSWorkspace's workspace application, take requests while
 * a modal panel runs as well.
 *
 * By default it only takes them in the default mode. While an alert is up,
 * the main run loop is in NSModalPanelRunLoopMode, so a client such as gopen
 * gets no answer, gives up after five seconds and starts a second Workspace,
 * which then replaces this one. Connections accepted later inherit the
 * listener's modes.
 *
 * Call it after every -[NSApplication setServicesProvider:], which replaces
 * the listener connection.
 */
void GWListenerServesModalPanels(void);

#endif
