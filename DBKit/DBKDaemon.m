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

void DBKBecomeDaemon(const char *name)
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
