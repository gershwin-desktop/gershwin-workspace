/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The background tools start by relaunching themselves detached with
 * --daemon; these check the arguments that relaunch is given.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DBKit/DBKDaemon.h"
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>

@protocol DBKDaemonTestProtocol
- (NSUInteger)length;
@end

/* Strings travel by copy; a daemon's root is reached through a proxy. */
@interface TestRoot : NSObject <DBKDaemonTestProtocol>
@end

@implementation TestRoot
- (NSUInteger)length
{
  return 4;
}
@end

@interface DeathWatcher : NSObject
{
@public
  int deaths;
  NSNotification *death;
}
- (void)died:(NSNotification *)notif;
@end

@implementation DeathWatcher
- (void)died:(NSNotification *)notif
{
  deaths++;
  ASSIGN(death, notif);
}
@end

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

  START_SET("attaching to a daemon")
    {
      NSString *name = [NSString stringWithFormat: @"dbkdaemon_a_%d", (int)getpid()];
      DeathWatcher *watcher = [DeathWatcher new];
      id proxy = nil;
      int tries;
      /* A daemon in this process would hand out the object itself, not a
         proxy, so it runs in a child. */
      pid_t child = fork();

      if (child == 0)
        {
          NSConnection *service = [NSConnection new];

          [service setRootObject: [TestRoot new]];
          if ([service registerName: name] == NO)
            {
              _exit(1);
            }
          [[NSRunLoop currentRunLoop]
            runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 20]];
          _exit(0);
        }
      for (tries = 0; tries < 50 && proxy == nil; tries++)
        {
          usleep(100000);
          if ([NSConnection rootProxyForConnectionWithRegisteredName: name
                                                                host: @""] != nil)
            {
              proxy = DBKAttachToDaemon(name, nil, @protocol(DBKDaemonTestProtocol),
                                        watcher, @selector(died:));
            }
        }
      PASS(proxy != nil && [proxy length] == 4, "an attached daemon answers");
      [[proxy connectionForProxy] invalidate];
      PASS(watcher->deaths == 1, "the observer hears when its connection dies");
      DBKDetachFromDaemon(&proxy, watcher, watcher->death);
      PASS(proxy == nil, "detaching lets the proxy go");
      [[NSNotificationCenter defaultCenter]
        postNotificationName: NSConnectionDidDieNotification
                      object: [watcher->death object]];
      PASS(watcher->deaths == 1, "and the observer hears no more of its connection");
      kill(child, SIGKILL);
      waitpid(child, NULL, 0);
      PASS(DBKAttachToDaemon(@"dbkdaemon_t_no_such_tool", nil,
                             @protocol(DBKDaemonTestProtocol), watcher,
                             @selector(died:)) == nil,
           "no daemon, nothing attached");
      [watcher release];
    }
  END_SET("attaching to a daemon")

  [arp release];
  return 0;
}
