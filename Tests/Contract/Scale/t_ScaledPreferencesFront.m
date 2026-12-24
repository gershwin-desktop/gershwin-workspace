/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledPreferencesFront.m - Workspace > Preferences... brings the open
 * Preferences window in front of a folder window that covers it at the
 * suite's scale factor (S-PREF-001); see PreferencesFront.h. */

#import "PreferencesFront.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Scale: Preferences comes to the front")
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
  PFRun(client, "scaled");
  END_SET("Scale: Preferences comes to the front")
  [pool release];
  return 0;
}
