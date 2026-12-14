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

/* The whole of a background tool's main: unless this process already is
 * the daemon, it relaunches the tool detached and exits.  The daemon makes
 * its one instance of daemonClass and serves it from the run loop; it exits
 * when the instance cannot be made.  `name` names the tool in the message
 * printed when the relaunch fails. */
void DBKRunDaemon(const char *name, Class daemonClass) __attribute__((noreturn));

/* The root proxy of the daemon registered as `name`.  When none runs, the
 * tool of that name is launched with `arguments` and waited for up to four
 * seconds.  Returns nil when the tool is not installed or does not come up. */
id DBKConnectToDaemon(NSString *name, NSArray *arguments);

/* DBKConnectToDaemon, then the proxy speaks `protocol` and `observer` gets
 * `diedSelector` with the NSConnectionDidDieNotification of its
 * connection.  The proxy comes back retained, for the caller to keep. */
id DBKAttachToDaemon(NSString *name, NSArray *arguments, Protocol *protocol,
                     id observer, SEL diedSelector);

/* The other end of DBKAttachToDaemon, for the observer's diedSelector:
 * the observer stops hearing of the dead connection, and the proxy it kept
 * in *proxy is released and cleared.  The proxy is not asked anything, its
 * connection being gone. */
void DBKDetachFromDaemon(id *proxy, id observer, NSNotification *death);

#endif
