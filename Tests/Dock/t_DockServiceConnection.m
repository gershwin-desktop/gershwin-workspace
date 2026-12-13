/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * Every connection Workspace opens to another process's named service
 * (gmds, ddbd, a search tool) is made a child of the default connection,
 * whose delegate is asked whether it may be made.  The Dock service vets
 * its own clients by session, so on the default connection it refused
 * Workspace's own connections to daemons outside the session.
 */
/* First: DockService.m defines _GNU_SOURCE for struct ucred, which only
 * counts before any system header. */
#include "DockService.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSConnection *def = [NSConnection defaultConnection];
  NSPortNameServer *names = [NSPortNameServer systemDefaultPortNameServer];

  DockServiceStart(nil);
  PASS([def delegate] == nil,
       "the Dock service does not decide on the default connection's new connections");
  PASS([def rootObject] == nil, "the Dock service is not the default connection's root object");
  PASS([names portForName:kDockServiceName] != nil, "the Dock service is reachable by its name");
  PASS([[names portForName:kDockServiceName] isEqual:[def receivePort]] == NO,
       "the Dock service listens on a port of its own");
  DockServiceStop();
  PASS([names portForName:kDockServiceName] == nil, "stopping the Dock service unregisters it");

  [pool release];
  return 0;
}
