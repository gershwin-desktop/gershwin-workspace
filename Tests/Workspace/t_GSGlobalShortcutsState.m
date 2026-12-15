/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GSGlobalShortcutsState - the global shortcuts are stopped, running or
 * suspended, and stopping gives back the X connection however the start
 * went. */

#include "../../Workspace/GSGlobalShortcutsManager.m"
#include "../../Workspace/GWDetachedCommand.m"
#include "../../Workspace/GWLaunchEnvironment.m"
#include "../../Workspace/GWOOMProtection.m"
#include "../../Workspace/GWScaleFactor.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

#include <dirent.h>

/* A user who has configured no shortcut. */
@interface NoShortcutsManager : GSGlobalShortcutsManager
@end

@implementation NoShortcutsManager
- (BOOL)loadShortcuts
{
  ASSIGN(shortcuts, [NSMutableDictionary dictionary]);
  return YES;
}
@end

static int openDescriptors(void)
{
  DIR *dir = opendir("/proc/self/fd");
  int n = 0;

  if (dir == NULL) {
    return -1;
  }
  while (readdir(dir) != NULL) {
    n++;
  }
  closedir(dir);
  return n;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GSGlobalShortcutsManager *m;
  int before, running;

  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsStopped, GSGlobalShortcutsEventStarted) ==
           GSGlobalShortcutsRunning,
       "a start puts the shortcuts in force");
  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsRunning, GSGlobalShortcutsEventDisable) ==
           GSGlobalShortcutsSuspended,
       "a temporary disable suspends them");
  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsSuspended, GSGlobalShortcutsEventEnable) ==
           GSGlobalShortcutsRunning,
       "re-enabling puts them back");
  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsStopped, GSGlobalShortcutsEventEnable) ==
           GSGlobalShortcutsStopped,
       "re-enabling does not start them");
  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsSuspended,
                                        GSGlobalShortcutsEventReconfigured) ==
           GSGlobalShortcutsRunning,
       "new shortcuts are grabbed after a temporary disable");
  PASS(GSGlobalShortcutsStateAfterEvent(GSGlobalShortcutsSuspended, GSGlobalShortcutsEventStop) ==
           GSGlobalShortcutsStopped,
       "a stop stops them from any state");

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  m = [NoShortcutsManager new];
  before = openDescriptors();
  PASS([m startWithVerbose:NO], "the shortcuts start with none configured");
  PASS([m state] == GSGlobalShortcutsRunning, "and are in force, for those added later");
  running = openDescriptors();
  PASS([m startWithVerbose:NO] && openDescriptors() == running,
       "starting again opens no second connection");

  [m temporarilyDisableAllShortcuts:nil];
  PASS([m state] == GSGlobalShortcutsSuspended, "a temporary disable suspends them");
  [m reEnableAllShortcuts:nil];
  PASS([m state] == GSGlobalShortcutsRunning, "re-enabling puts them back");

  [m stop];
  PASS([m state] == GSGlobalShortcutsStopped, "stopping stops them");
  PASS(openDescriptors() == before, "and gives back the X connection");
  [m reEnableAllShortcuts:nil];
  PASS([m state] == GSGlobalShortcutsStopped, "re-enabling after a stop starts nothing");

  [m release];
  [arp release];
  return 0;
}
