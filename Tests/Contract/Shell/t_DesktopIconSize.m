/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopIconSize.m - the desktop follows the app's icon size at once
 * (S-DESK-024, S-PREF-104); see DesktopIconSize.h. */

#import "DesktopIconSize.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the desktop: the desktop follows the icon size")
  client = [WTPClient connectWithTimeout: 3.0];
  if (client == nil)
    {
      SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
    }
  [client waitUntilIdle: 20.0];
  DIRun(client, "the desktop");
  END_SET("the desktop: the desktop follows the icon size")

  [pool release];
  return 0;
}
