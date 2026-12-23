/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * GWDaemonLink - Workspace's connection to one helper daemon (fswatcher,
 * ddbd, mdextractor) reached over distributed objects.  A daemon that does
 * not run yet is started and looked for in the background, so Workspace
 * never waits for it.
 */

#ifndef GW_DAEMON_LINK_H
#define GW_DAEMON_LINK_H

#import <Foundation/Foundation.h>

typedef enum {
  GWDaemonDown,      /* not connected and not being started */
  GWDaemonLaunching, /* started, and looked for until it answers or the wait ends */
  GWDaemonUp         /* connected */
} GWDaemonState;

@interface GWDaemonLink : NSObject {
  NSString *_name;
  NSArray *_arguments;
  Protocol *_protocol;
  NSTimeInterval _wait;
  id _target;
  SEL _upAction;
  SEL _diedAction;
  GWDaemonState _state;
  id _proxy;
  NSTimer *_probe;
  NSDate *_deadline;
}

/* A link to the daemon registered as name, started with arguments when it
 * does not run and waited for up to wait seconds.  The proxy speaks
 * protocol.  target, which the link does not retain, is sent upAction with
 * the link when a connect ends, up or not, and diedAction with the link when
 * the connection of a link that was up dies, on a later turn of the run
 * loop in its default mode; a link disconnected before then does not tell. */
- (id)initWithName:(NSString *)name
         arguments:(NSArray *)arguments
          protocol:(Protocol *)protocol
              wait:(NSTimeInterval)wait
            target:(id)target
          upAction:(SEL)upAction
        diedAction:(SEL)diedAction;

- (GWDaemonState)daemonState;

/* The daemon's proxy while the link is up and its connection valid. */
- (id)proxy;

/* Connects a link that is down: at once when the daemon runs, else after
 * starting it.  A link that is launching or up stays as it is. */
- (void)connect;

/* Drops the connection, or stops looking for the daemon, without telling
 * the target. */
- (void)disconnect;

@end

#endif
