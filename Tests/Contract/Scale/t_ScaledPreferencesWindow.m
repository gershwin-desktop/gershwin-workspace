/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledPreferencesWindow.m - the Preferences window's toolbar of panes and Command-W at the suite's scale factor
 * (S-PREF-001, S-PREF-002); see PreferencesWindow.h. */

#import "PreferencesWindow.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Scale: the Preferences window")
  client = [WTPClient connectWithTimeout: 3.0];
  if (client == nil)
    {
      SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
    }
  if ([[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
          [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
    {
      SKIP("xdotool cannot reach the display of the application")
    }
  [client waitUntilIdle: 20.0];
  PWRun(client, "scaled");
  END_SET("Scale: the Preferences window")
  [pool release];
  return 0;
}
