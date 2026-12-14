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

  START_SET("connecting to a daemon")
    {
      NSString *name = [NSString stringWithFormat: @"dbkdaemon_t_%d", (int)getpid()];
      NSConnection *service = [NSConnection new];
      NSDate *start;

      [service setRootObject: @"root"];
      PASS([service registerName: name], "a test service is registered");
      PASS(DBKConnectToDaemon(name, nil) != nil,
	   "a running daemon is reached without launching its tool");
      [service registerName: nil];
      [service invalidate];
      [service release];

      start = [NSDate date];
      PASS(DBKConnectToDaemon(@"dbkdaemon_t_no_such_tool", nil) == nil,
	   "a daemon whose tool is not installed is not reached");
      PASS([[NSDate date] timeIntervalSinceDate: start] < 1.0,
	   "and it is not waited for");
    }
  END_SET("connecting to a daemon")

  [arp release];
  return 0;
}
