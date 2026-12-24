/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_CloudSharing.m - Cloud Storage follows the system's Sharing
 * preferences while Workspace runs (Extensions.md S-EXT-209).  The test
 * does what the Sharing preferences do when Cloud Storage is turned on: it
 * starts rclone's remote control daemon on a port of this computer with a
 * user and password of its own, then writes the settings file.  Workspace
 * asks that daemon for the storages at once, before any menu is opened,
 * which the daemon's log shows.  No storage and no network is used. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* Asks the daemon; YES when it answered. */
static BOOL Ask(int port, NSString *password, NSString *call)
{
  int status = -1;
  ShSh([NSString stringWithFormat:@"rclone rc --url http://127.0.0.1:%d/ --user gershwin "
                                  @"--pass '%@' %@ >/dev/null 2>&1",
                                  port, password, call],
       &status);
  return status == 0;
}

/* The daemon's log since offset. */
static NSString *LogSince(NSString *log, NSUInteger offset)
{
  NSString *all = [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:NULL];
  if ([all length] <= offset) {
    return @"";
  }
  return [all substringFromIndex:offset];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout:10.0];

  START_SET("S-EXT-209 Cloud Storage turned on in the Sharing preferences")
  if (client == nil) {
    SKIP("no application answers the test protocol")
  }
  if ([ShSh(@"command -v rclone", NULL) length] == 0) {
    SKIP("rclone is not installed")
  }
  [client waitUntilIdle:20.0];
  NSString *settings =
      [ShHome() stringByAppendingPathComponent:@".config/rclone/gershwin-rc.plist"];
  NSString *log = [ShHome() stringByAppendingPathComponent:@"t_CloudSharing-rcd.log"];
  NSString *password = [[[NSProcessInfo processInfo] globallyUniqueString]
      stringByReplacingOccurrencesOfString:@"-"
                                withString:@""];
  int port = 20000 + getpid() % 20000;
  [fm removeItemAtPath:settings error:NULL];
  [fm removeItemAtPath:log error:NULL];

  /* The daemon first, as the Sharing preferences start it. */
  ShSh([NSString stringWithFormat:@"RCLONE_RC_USER=gershwin RCLONE_RC_PASS='%@' rclone rcd "
                                  @"--rc-addr 127.0.0.1:%d -vv --log-file '%@' "
                                  @"</dev/null >/dev/null 2>&1 &",
                                  password, port, log],
       NULL);
  BOOL running = NO;
  for (int i = 0; i < 100 && !running; i++) {
    running = Ask(port, password, @"rc/noop");
    if (!running) {
      [NSThread sleepForTimeInterval:0.1];
    }
  }
  if (!running) {
    SKIP("the rclone daemon did not start")
  }
  NSUInteger offset = [LogSince(log, 0) length];

  /* Then the settings, readable by the user only. */
  [fm createDirectoryAtPath:[settings stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [[NSDictionary
      dictionaryWithObjectsAndKeys:[NSString stringWithFormat:@"http://127.0.0.1:%d/", port],
                                   @"URL", @"gershwin", @"User", password, @"Password", nil]
      writeToFile:settings
       atomically:YES];
  chmod([settings fileSystemRepresentation], 0600);

  BOOL asked = NO;
  for (int i = 0; i < 50 && !asked; i++) {
    asked = [LogSince(log, offset) rangeOfString:@"\"config/listremotes\""].location != NSNotFound;
    if (!asked) {
      [NSThread sleepForTimeInterval:0.1];
    }
  }
  /* The old application asks only when a menu is built. */
  WTP_PASS_FIXED(asked, "S-EXT-209",
                 "turned on, Workspace asks the daemon for the storages at once, before any menu");

  /* Turned off: the Sharing preferences stop the daemon and remove the
   * settings.  Workspace then starts no daemon of its own. */
  Ask(port, password, @"core/quit");
  [fm removeItemAtPath:settings error:NULL];
  [NSThread sleepForTimeInterval:3.0];
  running = Ask(port, password, @"rc/noop");
  PASS(!running, "S-EXT-209 turned off, no daemon answers any more")
  if (running) {
    Ask(port, password, @"core/quit");
  }
  [fm removeItemAtPath:log error:NULL];
  END_SET("S-EXT-209 Cloud Storage turned on in the Sharing preferences")

  [pool release];
  return 0;
}
