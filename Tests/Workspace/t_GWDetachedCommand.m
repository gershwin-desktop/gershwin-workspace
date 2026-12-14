/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWDetachedCommand.m - a global-shortcut command must not inherit
 * Workspace's descriptors.  A long-lived command holding Workspace's
 * NSMessagePort socket to gdnc kept that connection open after Workspace
 * died; gdnc queued notifications into it until it crashed.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Workspace/GWDetachedCommand.m"
#include "../../Workspace/GWScaleFactor.m"
#include "../../Workspace/GWLaunchEnvironment.m"
#include "../../Workspace/GWOOMProtection.m"

#include <signal.h>
#include <stdio.h>
#include <string.h>

/* Stands in for any descriptor Workspace holds (X connection, DO socket);
 * the highest one plain sh redirections can name. */
#define MARKER_FD 9

static void hung(int sig)
{
  (void)sig;
  fprintf(stderr, "Failed test: t_GWDetachedCommand timed out\n");
  _exit(1);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *ranFile = [NSString stringWithFormat: @"/tmp/t_GWDetachedCommand.%d",
    (int)getpid()];
  NSFileManager *fm = [NSFileManager defaultManager];
  int fds[2];
  char buf[16];
  ssize_t n;
  int i;

  signal(SIGALRM, hung);
  alarm(20);
  /* The command below uses sh syntax; the user's login shell may not. */
  setenv("SHELL", "/bin/sh", 1);
  [fm removeFileAtPath: ranFile handler: nil];

  START_SET("launched command inherits no descriptor above stderr")
    NEED(PASS(pipe(fds) == 0 && fds[0] != MARKER_FD && dup2(fds[1], MARKER_FD) == MARKER_FD,
      "marker descriptor set up"));
    close(fds[1]);

    /* The command writes into the marker descriptor if it has one, then
     * reports that it ran at all, so a command that never started cannot
     * pass for one that inherited nothing. */
    NSString *cmd = [NSString stringWithFormat:
      @"echo leaked >&%d; : > %@", MARKER_FD, ranFile];
    PASS([GWDetachedCommand launchShellCommand: cmd],
      "launchShellCommand: starts the command");

    /* Once our copy is closed only the command can keep the pipe open. */
    close(MARKER_FD);
    n = read(fds[0], buf, sizeof(buf) - 1);
    buf[n > 0 ? n : 0] = '\0';
    close(fds[0]);

    for (i = 0; i < 100 && ![fm fileExistsAtPath: ranFile]; i++)
      {
        usleep(50000);
      }
    PASS([fm fileExistsAtPath: ranFile], "the command ran");
    PASS(n == 0, "the command could not write to an inherited descriptor"
      " (read %d bytes: '%s')", (int)n, buf);
  END_SET("launched command inherits no descriptor above stderr")

  START_SET("launchArguments: passes every argument through untouched")
    /* What a URL handler receives: no shell may split or expand it. */
    NSString *url = @"test://cb?code=a1&state=b=c $HOME;x";
    NSArray *argv = [NSArray arrayWithObjects: @"/bin/sh", @"-c",
      @"printf %s \"$1\" > \"$2\"", @"sh", url, ranFile, nil];
    NSString *got;

    [fm removeFileAtPath: ranFile handler: nil];
    PASS([GWDetachedCommand launchArguments: argv],
      "launchArguments: starts the program");
    for (i = 0; i < 100 && [[NSString stringWithContentsOfFile: ranFile]
      length] < [url length]; i++)
      {
        usleep(50000);
      }
    got = [NSString stringWithContentsOfFile: ranFile];
    PASS_EQUAL(got, url, "the program got the exact argument");
    PASS([GWDetachedCommand launchArguments:
      [NSArray arrayWithObject: @"sh"]] == NO,
      "a relative program path is refused");
  END_SET("launchArguments: passes every argument through untouched")

  START_SET("launchArguments: hands the program the desktop's scale")
    /* A Qt application scales itself from QT_SCALE_FACTOR alone, so a
     * command started by a global shortcut or a URL handler must get it
     * like one launched from the Dock.  The scale is set for the test only,
     * so the result does not depend on the user's own GSScaleFactor. */
    NSArray *argv = [NSArray arrayWithObjects: @"/bin/sh", @"-c",
      @"printf %s \"$QT_SCALE_FACTOR\" > \"$1\"", @"sh", ranFile, nil];

    [[NSUserDefaults standardUserDefaults]
      removeVolatileDomainForName: NSArgumentDomain];
    [[NSUserDefaults standardUserDefaults]
      setVolatileDomain: [NSDictionary dictionaryWithObject:
                                    [NSNumber numberWithFloat: 1.25]
                                                    forKey: @"GSScaleFactor"]
               forName: NSArgumentDomain];
    [fm removeFileAtPath: ranFile handler: nil];
    PASS([GWDetachedCommand launchArguments: argv],
      "launchArguments: starts the program");
    for (i = 0; i < 100 && ![fm fileExistsAtPath: ranFile]; i++)
      {
        usleep(50000);
      }
    usleep(100000);
    PASS_EQUAL([NSString stringWithContentsOfFile: ranFile], @"1.25",
      "the program is given the scale factor to start at");
  END_SET("launchArguments: hands the program the desktop's scale")

  START_SET("launchArguments:inDirectory: starts the program there")
    /* A terminal opened on a folder must start its shell in that folder. */
    NSString *dir = [NSString stringWithFormat: @"/tmp/t_GWDetachedCommand.dir.%d",
      (int)getpid()];
    NSArray *argv = [NSArray arrayWithObjects: @"/bin/sh", @"-c",
      @"pwd > \"$1\"", @"sh", ranFile, nil];
    NSString *got;

    [fm createDirectoryAtPath: dir attributes: nil];
    [fm removeFileAtPath: ranFile handler: nil];
    PASS([GWDetachedCommand launchArguments: argv inDirectory: dir],
      "launchArguments:inDirectory: starts the program");
    for (i = 0; i < 100 && [[NSString stringWithContentsOfFile: ranFile]
      length] <= [dir length]; i++)
      {
        usleep(50000);
      }
    got = [[NSString stringWithContentsOfFile: ranFile]
      stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
    PASS_EQUAL(got, dir, "the program runs in the given directory");
    PASS([GWDetachedCommand launchArguments: argv
      inDirectory: @"/nonexistent/t_GWDetachedCommand"] == NO,
      "a directory that does not exist fails the launch");
    [fm removeFileAtPath: dir handler: nil];
  END_SET("launchArguments:inDirectory: starts the program there")

  [fm removeFileAtPath: ranFile handler: nil];
  [arp release];
  return 0;
}
