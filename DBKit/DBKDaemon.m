/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "DBKDaemon.h"

static NSString *const DBKDaemonFlag = @"--daemon";

NSArray *DBKDaemonRelaunchArguments(NSArray *processArguments)
{
  NSMutableArray *args;

  if ([processArguments containsObject: DBKDaemonFlag])
    {
      return nil;
    }
  args = [NSMutableArray arrayWithArray: processArguments];
  [args removeObjectAtIndex: 0];
  [args addObject: DBKDaemonFlag];
  return args;
}

static void becomeDaemon(const char *name)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSProcessInfo *info = [NSProcessInfo processInfo];
  NSArray *args = DBKDaemonRelaunchArguments([info arguments]);
  NSTask *task;

  if (args == nil)
    {
      [pool release];
      return;
    }
  task = [[NSTask new] autorelease];
  NS_DURING
    {
      [task setLaunchPath: [[NSBundle mainBundle] executablePath]];
      [task setArguments: args];
      [task setEnvironment: [info environment]];
      [task launch];
    }
  NS_HANDLER
    {
      fprintf(stderr, "unable to launch the %s task. exiting.\n", name);
    }
  NS_ENDHANDLER
  /* The launching process always ends here; the relaunched one carries on. */
  exit(EXIT_FAILURE);
}

void DBKRunDaemon(const char *name, Class daemonClass)
{
  NSAutoreleasePool *pool;
  id daemon;

  becomeDaemon(name);
  pool = [NSAutoreleasePool new];
  daemon = [daemonClass new];
  [pool release];
  if (daemon != nil)
    {
      pool = [NSAutoreleasePool new];
      [[NSRunLoop currentRunLoop] run];
      [pool release];
    }
  exit(EXIT_SUCCESS);
}

static id rootProxyOfDaemon(NSString *name)
{
  return [NSConnection rootProxyForConnectionWithRegisteredName: name host: @""];
}

id DBKConnectToDaemon(NSString *name, NSArray *arguments)
{
  static const unsigned waits = 40;
  id proxy = rootProxyOfDaemon(name);
  NSString *tool;
  unsigned wait;

  if (proxy != nil)
    {
      return proxy;
    }
  tool = [NSTask launchPathForTool: name];
  if (tool == nil)
    {
      NSLog(@"%@ is not installed", name);
      return nil;
    }
  [NSTask launchedTaskWithLaunchPath: tool arguments: arguments];
  for (wait = 0; wait < waits && proxy == nil; wait++)
    {
      [[NSRunLoop currentRunLoop]
        runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
      proxy = rootProxyOfDaemon(name);
    }
  return proxy;
}

id DBKAttachToDaemon(NSString *name, NSArray *arguments, Protocol *protocol,
                     id observer, SEL diedSelector)
{
  id proxy = DBKConnectToDaemon(name, arguments);

  if (proxy == nil)
    {
      return nil;
    }
  [proxy setProtocolForProxy: protocol];
  [[NSNotificationCenter defaultCenter] addObserver: observer
                                           selector: diedSelector
                                               name: NSConnectionDidDieNotification
                                             object: [proxy connectionForProxy]];
  return [proxy retain];
}

void DBKDetachFromDaemon(id *proxy, id observer, NSNotification *death)
{
  [[NSNotificationCenter defaultCenter] removeObserver: observer
                                                  name: NSConnectionDidDieNotification
                                                object: [death object]];
  [*proxy release];
  *proxy = nil;
}
