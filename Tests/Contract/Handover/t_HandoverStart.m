/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_HandoverStart.m - the application starts completely in the session the
 * earlier Workspace leaves behind (BeforeApp) and its Dock is built from
 * the configuration stored there (S-DOCK-017, S-PLAT-704).  Another process
 * holding the name Workspace answered the Dock's question for the running
 * applications with no list of descriptions, and the start-up ended there:
 * no Dock, and the test protocol, served last, never came. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("the application starts after the earlier Workspace")
    client = [WTPClient connectWithTimeout: 10.0];
    PASS(client != nil, "the application finished starting: it answers the test protocol")
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol")
      }
    [client waitUntilIdle: 10.0];
    PASS([ShWindowsOfKind(client, WTPKindDock) count] > 0, "S-DOCK-017 the Dock is shown")
    PASS(ShTileNamed(client, @"TextEdit") != nil && ShTileNamed(client, @"Terminal") != nil
           && ShTileNamed(client, @"SystemPreferences") != nil,
         "S-DOCK-017 the Dock keeps the applications the stored configuration names (%s)",
         [[ShTiles(client) description] UTF8String]);
  END_SET("the application starts after the earlier Workspace")

  [pool release];
  return 0;
}
