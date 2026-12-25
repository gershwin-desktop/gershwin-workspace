/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderViewStyle.m - a folder's own view style (S-VIEW-373, S-PREF-304).
 * "Always open in" stores the style in the parent's store (vstl), and the
 * folder is then shown in it wherever it is shown: in a new window, when a
 * browsing window moves into it and after Back (after a restart:
 * t_WorkspaceRestartViewStyle.m).  A browsing window that moves into a
 * folder without a style of its own keeps the view it shows.  A style
 * another system wrote into the store, byte for byte as it writes it,
 * counts the same. */

#import "FolderViewStyle.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: a folder's own view style")
    NSString *root, *parent, *listed, *iconic, *plain, *other, *foreign;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"viewstyle");
    parent = VMkdir(root, @"parent");
    listed = VMkdir(parent, @"listed");
    iconic = VMkdir(listed, @"iconic");
    plain = VMkdir(parent, @"plain");
    VTouch(parent, @"p.txt");
    VTouch(listed, @"a.txt");
    VTouch(iconic, @"b.txt");
    VTouch(plain, @"c.txt");

    /* S-PREF-304: the box stores the style in the parent's store. */
    PASS(AlwaysOpenIn(client, listed, WTPViewTypeList, @"Always open in list view", @"Nlsv"),
         "S-PREF-304 Always open in list view is offered")
    /* The old application stores a style on every change of view, so its
     * box is ticked already and the press takes the style away. */
    WTP_PASS_FIXED([Style(parent, @"listed") isEqual: @"Nlsv"], "S-PREF-304",
                   "the list style is stored under the folder's name in its parent (%s; %s)",
                   WTPStr(Style(parent, @"listed")), WTPStr(Records(parent)));
    PASS(AlwaysOpenIn(client, iconic, WTPViewTypeIcon, @"Always open in icon view", @"icnv"),
         "S-PREF-304 Always open in icon view is offered")
    WTP_PASS_FIXED([Style(listed, @"iconic") isEqual: @"icnv"], "S-PREF-304",
                   "the icon style is stored as well (%s)", WTPStr(Style(listed, @"iconic")));

    /* A new window of the folder opens in its style. */
    w = VOpen(client, listed, YES);
    PASS(Shows(client, w, listed, WTPViewTypeList),
         "S-VIEW-373 a new window of a folder set to list view shows a list (%s)",
         WTPStr(VProp(client, w, WTPWindowViewType)))
    VClose(client, w);

    /* A new window elsewhere, moving into the folder. */
    w = VOpen(client, parent, YES);
    PASS(Shows(client, w, parent, WTPViewTypeIcon),
         "a new window of a folder without a style shows icons (%s)",
         WTPStr(VProp(client, w, WTPWindowViewType)))
    Enter(client, w, @"listed");
    /* The old application keeps the window's view whatever the folder
     * stores. */
    WTP_PASS_FIXED(VPOLL(10.0, Shows(client, w, listed, WTPViewTypeList)), "S-VIEW-373",
                   "moving into a folder set to list view shows it as a list (%s %s)",
                   WTPStr(VProp(client, w, WTPWindowPath)),
                   WTPStr(VProp(client, w, WTPWindowViewType)));
    Enter(client, w, @"iconic");
    PASS(VPOLL(10.0, Shows(client, w, iconic, WTPViewTypeIcon)),
         "S-VIEW-373 from the list into a folder set to icon view shows icons (%s %s)",
         WTPStr(VProp(client, w, WTPWindowPath)), WTPStr(VProp(client, w, WTPWindowViewType)))
    VMenu(client, @"Go > Back");
    WTP_PASS_FIXED(VPOLL(10.0, Shows(client, w, listed, WTPViewTypeList)), "S-VIEW-373",
                   "Back to the folder set to list view shows the list again (%s %s)",
                   WTPStr(VProp(client, w, WTPWindowPath)),
                   WTPStr(VProp(client, w, WTPWindowViewType)));
    /* The window shows a list from here on, whatever happened above. */
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    VMenu(client, @"Go > Enclosing Folder");
    PASS(VPOLL(10.0, Shows(client, w, parent, WTPViewTypeList)),
         "S-VIEW-373 a folder without a style keeps the window's view (%s %s)",
         WTPStr(VProp(client, w, WTPWindowPath)), WTPStr(VProp(client, w, WTPWindowViewType)))
    Enter(client, w, @"plain");
    PASS(VPOLL(10.0, Shows(client, w, plain, WTPViewTypeList)),
         "S-VIEW-373 and so does entering one (%s %s)",
         WTPStr(VProp(client, w, WTPWindowPath)), WTPStr(VProp(client, w, WTPWindowViewType)))
    /* The old application stores a style for every folder it shows in a
     * chosen view. */
    WTP_PASS_FIXED(Style(parent, @"plain") == nil && Style(root, @"parent") == nil, "S-VIEW-328",
                   "showing a folder in another view stores no style for it (%s; %s)",
                   WTPStr(Records(root)), WTPStr(Records(parent)));
    VClose(client, w);

    /* A store another system wrote: the record as it writes it. */
    other = VMkdir(root, @"other");
    foreign = VMkdir(other, @"foreign");
    VTouch(foreign, @"d.txt");
    [[DSFile storeWithRawRecords: [NSArray arrayWithObject:
               [DSFile rawRecordNamed: @"foreign" code: @"vstl" type: @"type"
                                value: [@"Nlsv" dataUsingEncoding: NSASCIIStringEncoding]]]]
      writeToFile: [other stringByAppendingPathComponent: @".DS_Store"] atomically: NO];
    w = VOpen(client, other, YES);
    Enter(client, w, @"foreign");
    WTP_PASS_FIXED(VPOLL(10.0, Shows(client, w, foreign, WTPViewTypeList)), "S-VIEW-373",
                   "a list style written by another system is followed when moving in (%s %s)",
                   WTPStr(VProp(client, w, WTPWindowPath)),
                   WTPStr(VProp(client, w, WTPWindowViewType)));
    VClose(client, w);
    w = VOpen(client, foreign, YES);
    PASS(Shows(client, w, foreign, WTPViewTypeList),
         "S-VIEW-325 and by a new window of the folder (%s)",
         WTPStr(VProp(client, w, WTPWindowViewType)))
    VClose(client, w);

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: a folder's own view style")
  [pool release];
  return 0;
}
