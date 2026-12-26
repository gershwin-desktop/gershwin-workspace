/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PreferencesPanes.m - what the panes of the Preferences window show
 * (Search.md section 3), in either application; see PreferencesPanes.h. */

#import "PreferencesPanes.h"

/* S-PREF-101: with no program stored, the field shows the one used. */
static void PPTerminal(WTPClient *client)
{
  NSDictionary *w = PPOpen(client);
  NSArray *fields;

  PASS(w != nil, "S-PREF-101 the Preferences window opens")
  if (w == nil)
    {
      return;
    }
  w = PWChoose(client, w, @"Terminal");
  fields = PPControlsOfKind(client, w, @"textField");
  WTP_PASS_FIXED([fields count] >= 1
                 && [[[fields objectAtIndex: 0] objectForKey: WTPControlTitle]
                      isEqual: @"xterm"], "S-PREF-101",
                 "the Terminal pane's program field reads xterm when none is stored (%s)",
                 WTPStr([fields description]));
  [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
  [client waitUntilIdle: 5.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: the panes of the Preferences window")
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
  PPTerminal(client);
  END_SET("Shell: the panes of the Preferences window")
  [pool release];
  return 0;
}
