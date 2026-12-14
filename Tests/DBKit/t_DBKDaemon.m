/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The background tools start by relaunching themselves detached with
 * --daemon; these check the arguments that relaunch is given.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DBKit/DBKDaemon.h"

int
main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("daemon relaunch arguments")
    {
      NSArray *plain = [NSArray arrayWithObjects: @"/usr/bin/ddbd", @"--auto", nil];
      NSArray *expected = [NSArray arrayWithObjects: @"--auto", @"--daemon", nil];
      NSArray *bare = [NSArray arrayWithObject: @"/usr/bin/gmds"];
      NSArray *daemon = [NSArray arrayWithObjects: @"/usr/bin/gmds", @"--daemon", nil];

      PASS_EQUAL(DBKDaemonRelaunchArguments(plain), expected,
		 "the relaunch drops the tool path and keeps the options, adding --daemon");
      PASS_EQUAL(DBKDaemonRelaunchArguments(bare), [NSArray arrayWithObject: @"--daemon"],
		 "a tool started without options is relaunched with --daemon alone");
      PASS(DBKDaemonRelaunchArguments(daemon) == nil,
	   "a tool already running as the daemon is not relaunched");
    }
  END_SET("daemon relaunch arguments")

  [arp release];
  return 0;
}
