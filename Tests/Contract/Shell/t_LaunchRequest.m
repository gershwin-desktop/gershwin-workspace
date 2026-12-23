/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LaunchRequest.m - S-SHELL-156: an application another process asks
 * NSWorkspace to launch is started by the workspace application, with the
 * environment the user's own launches get, and not by the asking process. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* The application is a script: it writes down its environment. */
static NSDictionary *WaitEnvironment(NSString *path, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSMutableDictionary *env = [NSMutableDictionary dictionary];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *lines;
  NSUInteger i;

  while (![fm fileExistsAtPath: path] && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  lines = [[NSString stringWithContentsOfFile: path] componentsSeparatedByString: @"\n"];
  for (i = 0; i < [lines count]; i++)
    {
      NSString *line = [lines objectAtIndex: i];
      NSRange equals = [line rangeOfString: @"="];

      if (equals.location != NSNotFound)
        {
          [env setObject: [line substringFromIndex: NSMaxRange(equals)]
                  forKey: [line substringToIndex: equals.location]];
        }
    }
  return env;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("an application another program launches")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *app = [ShHome() stringByAppendingPathComponent: @"WtpLaunchProbe.app"];
    NSString *program = [app stringByAppendingPathComponent: @"WtpLaunchProbe"];
    NSString *out = [ShHome() stringByAppendingPathComponent: @"wtp-launch.env"];
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    NSDictionary *env;

    if (client == nil)
      {
        SKIP("no application under test")
      }
    [fm removeItemAtPath: out error: NULL];
    ShSh([NSString stringWithFormat: @"mkdir -p '%@/Resources'", app], NULL);
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{ NSExecutable = WtpLaunchProbe; ApplicationName = WtpLaunchProbe; }\n");
    /* Moved into place, so it is never read half written. */
    ShWrite(program, [NSString stringWithFormat:
      @"#!/bin/sh\n{ echo WTP_PARENT=$PPID; env; } > '%@.new' && mv '%@.new' '%@'\n", out, out, out]);
    ShSh([NSString stringWithFormat: @"chmod 755 '%@'", program], NULL);

    PASS([[NSWorkspace sharedWorkspace] launchApplication: app],
         "S-SHELL-156 a launch request of another process is accepted")
    env = WaitEnvironment(out, 15.0);
    PASS([[env objectForKey: @"WTP_PARENT"] isEqual: ShAppPid()],
         "S-SHELL-156 the workspace application starts it (parent %s, workspace %s)",
         [[env objectForKey: @"WTP_PARENT"] UTF8String], [ShAppPid() UTF8String])
    PASS([[env objectForKey: @"MOZ_DEFAULT_PREFS"] length] > 0,
         "S-SHELL-103 with the variables of the toolkit table")
    PASS(![[NSWorkspace sharedWorkspace] launchApplication: @"/nonexistent/WtpQuokka.app"],
         "S-SHELL-156 an application that does not exist is refused")

    [fm removeItemAtPath: app error: NULL];
    [fm removeItemAtPath: out error: NULL];
  END_SET("an application another program launches")

  [pool release];
  return 0;
}
