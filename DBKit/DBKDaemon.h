/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The background tools (ddbd, fswatcher, gmds, mdextractor) are started
 * as plain commands and detach by relaunching themselves with --daemon.
 */

#ifndef DBK_DAEMON_H
#define DBK_DAEMON_H

#import <Foundation/Foundation.h>

/* The arguments to relaunch the tool with: its own options followed by
 * --daemon, or nil when it already runs as the daemon. */
NSArray *DBKDaemonRelaunchArguments(NSArray *processArguments);

/* Called first in main: unless this process already is the daemon, it
 * relaunches the tool detached and exits.  `name` names the tool in the
 * message printed when the relaunch fails. */
void DBKBecomeDaemon(const char *name);

#endif
