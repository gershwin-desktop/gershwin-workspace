/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* WTPRestart.h - ending the application under test and starting it again
 * the way run-contract.sh started it, for a test that must see what a new
 * application finds or must not leave a broken one to the files after it. */

#import <Foundation/Foundation.h>
#import <signal.h>
#import <unistd.h>
#import "WTPClient.h"

/* The live process of the application under test: the one run-contract.sh
 * recorded after a restart, else the one of its name running for this user
 * on the test display (a killed copy stays a zombie child of the script, and
 * another session of the same user may run one elsewhere).  0 when none. */
static inline int WTPAppPid(void)
{
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  NSString *name = [[env objectForKey: @"WTP_APP_PATH"] lastPathComponent];
  NSString *display = [NSString stringWithFormat: @"DISPLAY=%@", [env objectForKey: @"WTP_DISPLAY"]];
  NSString *listed = [NSString stringWithContentsOfFile: [env objectForKey: @"WTP_APP_PIDFILE"]
                                               encoding: NSUTF8StringEncoding
                                                  error: NULL];
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSArray *lines;
  NSUInteger i;

  if ([name length] == 0)
    {
      return 0;
    }
  [task setLaunchPath: @"/bin/sh"];
  [task setArguments: [NSArray arrayWithObjects: @"-c",
                         [NSString stringWithFormat: @"ps -u $(id -u) -o pid= -o stat= -o comm= "
                                                     @"| awk '$2 !~ /^Z/ && $3 == \"%@\" "
                                                     @"{ print $1 }'", name], nil]];
  [task setStandardOutput: pipe];
  [task launch];
  lines = [[[[NSString alloc] initWithData: [[pipe fileHandleForReading] readDataToEndOfFile]
                                  encoding: NSUTF8StringEncoding] autorelease]
      componentsSeparatedByString: @"\n"];
  [task waitUntilExit];
  if ([listed intValue] > 0 && [lines containsObject: [NSString stringWithFormat: @"%d", [listed intValue]]])
    {
      return [listed intValue];
    }
  for (i = 0; i < [lines count]; i++)
    {
      int pid = [[lines objectAtIndex: i] intValue];
      NSData *environ = [NSData dataWithContentsOfFile:
                                  [NSString stringWithFormat: @"/proc/%d/environ", pid]];
      NSString *vars = [[[NSString alloc] initWithData: environ encoding: NSUTF8StringEncoding]
          autorelease];

      if (pid > 0
          && [[vars componentsSeparatedByString: [NSString stringWithFormat: @"%C", (unichar)0]]
               containsObject: display])
        {
          return pid;
        }
    }
  return 0;
}

/* The environment run-contract.sh started the application in: the test's
 * own, without the debugging settings gnustep-tests gives every test.
 * Under NSZombieEnabled an object of an ARC program is never disposed of,
 * and the runtime frees the objects it holds only when it disposes of it,
 * so a restarted application would keep every closed window with all its
 * pictures, each in an X window of its own, until the suite ends. */
static inline NSDictionary *WTPAppEnvironment(void)
{
  NSMutableDictionary *env
    = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];

  [env removeObjectsForKeys: [NSArray arrayWithObjects: @"NSZombieEnabled",
                                      @"CRASH_ON_ZOMBIE", @"MALLOC_CHECK_", nil]];
  return env;
}

/* Ends the application under test and starts it again as run-contract.sh
 * started it, handing the new process to the script through
 * WTP_APP_PIDFILE and its output to the suite's log.  The new client, nil
 * when not run by the script or the application did not come back. */
static inline WTPClient *WTPRestartApp(void)
{
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  NSString *path = [env objectForKey: @"WTP_APP_PATH"];
  NSString *pidfile = [env objectForKey: @"WTP_APP_PIDFILE"];
  NSArray *args = [[env objectForKey: @"WTP_APP_ARGS"] componentsSeparatedByString: @" "];
  NSFileHandle *log = [NSFileHandle fileHandleForWritingAtPath: [env objectForKey: @"WTP_APP_LOG"]];
  NSMutableArray *words = [NSMutableArray array];
  NSTask *task;
  WTPClient *client;
  int pid = WTPAppPid(), i;

  if ([path length] == 0 || [pidfile length] == 0)
    {
      return nil;
    }
  /* An application that already ended is only started again. */
  if (pid > 0)
    {
      kill(pid, SIGTERM);
      for (i = 0; i < 50 && WTPAppPid() == pid; i++)
        {
          usleep(200000);
        }
      if (WTPAppPid() == pid)
        {
          kill(pid, SIGKILL);
          sleep(1);
        }
    }
  for (i = 0; i < (int)[args count]; i++)
    {
      if ([[args objectAtIndex: i] length] > 0)
        {
          [words addObject: [args objectAtIndex: i]];
        }
    }
  if (log == nil)
    {
      log = [NSFileHandle fileHandleWithNullDevice];
    }
  [log seekToEndOfFile];
  task = [[[NSTask alloc] init] autorelease];
  /* Under gdb, as the script started the first copy, so a crash of this
   * one leaves its stacks in the log as well. */
  if ([[env objectForKey: @"WTP_APP_LAUNCHER"] length] > 0)
    {
      [words insertObject: path atIndex: 0];
      [words insertObject: [env objectForKey: @"WTP_APP_LAUNCHER"] atIndex: 0];
      path = @"/bin/sh";
    }
  [task setLaunchPath: path];
  [task setArguments: words];
  [task setEnvironment: WTPAppEnvironment()];
  [task setStandardOutput: log];
  [task setStandardError: log];
  [task launch];
  [[NSString stringWithFormat: @"%d\n", [task processIdentifier]] writeToFile: pidfile
                                                                    atomically: YES
                                                                      encoding: NSUTF8StringEncoding
                                                                         error: NULL];
  sleep(2);
  client = [WTPClient connectWithTimeout: 30.0];
  if (client == nil || ![client waitUntilIdle: 30.0])
    {
      return nil;
    }
  return client;
}
