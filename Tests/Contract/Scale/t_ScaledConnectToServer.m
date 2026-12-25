/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledConnectToServer.m - Go > Connect to Server... is laid out by the
 * metrics of the classic dialogs at the suite's scale factor (S-NET-207);
 * see ConnectToServerLayout.h. */

#import "ConnectToServerLayout.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Scale: the Connect to Server window")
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
  CSRun(client, "scaled");
  END_SET("Scale: the Connect to Server window")
  [pool release];
  return 0;
}
