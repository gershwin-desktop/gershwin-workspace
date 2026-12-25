/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WorkspaceRestartViewStyle.m - a folder's own view style survives the
 * application (S-VIEW-373, S-PREF-304): set by "Always open in" before a
 * restart, it is followed when a browsing window of the new application
 * moves into the folder.  The file is named to run last in the suite: the
 * old application, once started again by the test, handles clicks on
 * windows that are not key otherwise (t_SelectionPointer failed after it),
 * so no other file of the suite runs against a restarted one. */

#import "FolderViewStyle.h"
#import "WTPRestart.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: a folder's own view style after a restart")
    NSString *root, *parent, *listed;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([[[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PIDFILE"] length] == 0)
      {
        SKIP("not run by run-contract.sh, which alone can take a restarted application")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"viewstylerestart");
    parent = VMkdir(root, @"parent");
    listed = VMkdir(parent, @"listed");
    VTouch(parent, @"p.txt");
    VTouch(listed, @"a.txt");

    PASS(AlwaysOpenIn(client, listed, WTPViewTypeList, @"Always open in list view", @"Nlsv"),
         "S-PREF-304 Always open in list view is offered")
    /* The old application stores a style on every change of view, so its
     * box is ticked already and the press takes the style away. */
    WTP_PASS_FIXED([Style(parent, @"listed") isEqual: @"Nlsv"], "S-PREF-304",
                   "the list style is stored under the folder's name in its parent (%s; %s)",
                   WTPStr(Style(parent, @"listed")), WTPStr(Records(parent)));

    client = WTPRestartApp();
    PASS(client != nil, "the application starts again")
    if (client == nil)
      {
        SKIP("the restarted application does not answer")
      }
    w = VOpen(client, parent, YES);
    PASS(Shows(client, w, parent, WTPViewTypeIcon),
         "after a restart a new window of a folder without a style shows icons (%s)",
         WTPStr(VProp(client, w, WTPWindowViewType)))
    Enter(client, w, @"listed");
    /* The old application keeps the window's view whatever the folder
     * stores. */
    WTP_PASS_FIXED(VPOLL(10.0, Shows(client, w, listed, WTPViewTypeList)), "S-VIEW-373",
                   "after a restart moving into the folder set to list view shows a list (%s %s)",
                   WTPStr(VProp(client, w, WTPWindowPath)),
                   WTPStr(VProp(client, w, WTPWindowViewType)));
    VClose(client, w);
    w = VOpen(client, listed, YES);
    PASS(Shows(client, w, listed, WTPViewTypeList),
         "S-VIEW-373 and so does a new window of the folder (%s)",
         WTPStr(VProp(client, w, WTPWindowViewType)))
    VClose(client, w);

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: a folder's own view style after a restart")
  [pool release];
  return 0;
}
