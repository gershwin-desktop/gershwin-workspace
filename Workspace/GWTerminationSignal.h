/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_TERMINATION_SIGNAL_H
#define GW_TERMINATION_SIGNAL_H

/**
 * Makes SIGTERM and SIGINT end the application from the main run loop.
 *
 * The X11 backend's own handler sends -[NSApplication terminate:] from
 * inside the signal handler.  When the signal lands while the main thread
 * is in Xlib, terminate: calls back into Xlib and waits forever for the
 * display lock the interrupted call holds.  Here the handler only writes a
 * byte to a pipe; the run loop reads it and sends terminate:, in the
 * default, modal panel and event tracking modes.
 *
 * Call it once NSApp exists, after the backend has set up its handler.
 * Does nothing on Windows.
 */
void GWTerminateOnSignalsFromRunLoop(void);

#endif
