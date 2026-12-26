/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GlobalShortcutLine.m - S-SHELL-224: a global shortcut the user
 * recorded in the GlobalShortcuts defaults domain runs its command when
 * its keys are pressed on the real keyboard, like the shortcuts the system
 * ships.  The line is written by another process (the defaults tool, as
 * the preferences pane writes it) while the application runs. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static NSString *marker;

@interface Probe : NSObject
@end
@implementation Probe
- (BOOL) made
{
  return [[NSFileManager defaultManager] fileExistsAtPath: marker];
}
@end

static void Line(NSString *combo, NSString *command)
{
  ShRun([NSArray arrayWithObjects: @"defaults", @"write", @"GlobalShortcuts",
                 combo, command, nil], NULL);
}

static BOOL PressAndSee(NSString *chord)
{
  Probe *probe = [[Probe new] autorelease];

  [[NSFileManager defaultManager] removeItemAtPath: marker error: NULL];
  ShX([@"key " stringByAppendingString: chord]);
  return ShPoll(probe, @selector(made), 8.0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSString *root;

  START_SET("S-SHELL-224 a recorded global shortcut runs its command")
  client = [WTPClient connectWithTimeout: 30.0];
  if (client == nil)
    {
      SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
    }
  if ([ShX(@"getdisplaygeometry") length] == 0)
    {
      SKIP("xdotool cannot reach the display of the application")
    }
  [client waitUntilIdle: 20.0];
  root = ShFixture(@"gshortcut");
  marker = [[root stringByAppendingPathComponent: @"ran"] retain];

  /* The pane saves the line and then sends its change notice. */
  Line(@"ctrl+shift+y", [@"touch " stringByAppendingString: marker]);
  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName: @"GSGlobalShortcutsConfigurationChanged"
                  object: @"GlobalShortcuts"
                userInfo: nil
      deliverImmediately: YES];
  [NSThread sleepForTimeInterval: 2.0];
  PASS(PressAndSee(@"ctrl+shift+y"),
       "a line of the user's domain runs after the change notice");

  ShRun([NSArray arrayWithObjects: @"defaults", @"delete", @"GlobalShortcuts", nil], NULL);
  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName: @"GSGlobalShortcutsConfigurationChanged"
                  object: @"GlobalShortcuts"
                userInfo: nil
      deliverImmediately: YES];
  [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-SHELL-224 a recorded global shortcut runs its command")

  [pool release];
  return 0;
}
