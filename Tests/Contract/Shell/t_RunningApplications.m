/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_RunningApplications.m - S-PLAT-704: another application's NSWorkspace
 * asks Workspace over Distributed Objects for the running and the active
 * application (launchedApplications, activeApplication).  Each answer is
 * the toolkit's description of an application: its name, path and process
 * identifier; Workspace is among the running ones. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static BOOL Described(id entry)
{
  return [entry isKindOfClass: [NSDictionary class]]
    && [[entry objectForKey: @"NSApplicationName"] isKindOfClass: [NSString class]]
    && [[entry objectForKey: @"NSApplicationPath"] isKindOfClass: [NSString class]]
    && [[entry objectForKey: @"NSApplicationProcessIdentifier"] intValue] > 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSConnection *connection;
  id workspace;
  id launched = nil, active = nil;
  NSString *launchedFailure = nil, *activeFailure = nil;
  int pid;
  BOOL listed = NO, allDescribed = YES;
  NSUInteger i;

  START_SET("S-PLAT-704 the running and the active application")
  client = [WTPClient connectWithTimeout: 30.0];
  if (client == nil)
    {
      SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
    }
  [client waitUntilIdle: 20.0];
  pid = [ShAppPid() intValue];
  connection = [NSConnection connectionWithRegisteredName: @"Workspace" host: @""];
  [connection setRequestTimeout: 10.0];
  [connection setReplyTimeout: 10.0];
  workspace = [connection rootProxy];
  PASS(workspace != nil, "Workspace serves its name");
  NS_DURING
    launched = [workspace launchedApplications];
  NS_HANDLER
    launchedFailure = [localException reason];
  NS_ENDHANDLER
  NS_DURING
    active = [workspace activeApplication];
  NS_HANDLER
    activeFailure = [localException reason];
  NS_ENDHANDLER
  PASS(launchedFailure == nil && [launched count] > 0,
       "launchedApplications answers with a list (%s)", [launchedFailure UTF8String]);
  for (i = 0; i < [launched count]; i++)
    {
      id entry = [launched objectAtIndex: i];

      allDescribed = allDescribed && Described(entry);
      if ([[entry objectForKey: @"NSApplicationProcessIdentifier"] intValue] == pid)
        {
          listed = YES;
        }
    }
  PASS(allDescribed, "each running application has its name, path and process");
  PASS(listed, "Workspace is among them");
  PASS(activeFailure == nil && (active == nil || Described(active)),
       "activeApplication answers with a description or none (%s)",
       [activeFailure UTF8String]);
  END_SET("S-PLAT-704 the running and the active application")

  [pool release];
  return 0;
}
