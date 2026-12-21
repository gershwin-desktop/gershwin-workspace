/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* SIGTERM and SIGINT end the application the way Quit does (S-SHELL-330,
 * Q-B-0058).  The signal handler does nothing but write the signal number
 * to a pipe; the run loop reads the pipe and calls the action on the main
 * thread.  Quitting from inside a handler that interrupted a window system
 * call can deadlock on the display lock, and a handler may call very little
 * in any case.
 *
 * Main thread only. */

#import <Foundation/Foundation.h>

@interface GWTerminationSignal : NSObject

/* Takes over SIGTERM and SIGINT.  action runs on the main run loop with the
 * signal number, once per signal received, also when an earlier action did
 * not end the application (a refused quit): the listener stays armed.
 * NO when the pipe cannot be made. */
- (BOOL)startWithAction:(void (^)(int signalNumber))action;

/* Gives both signals back their default behavior. */
- (void)stop;

@end
