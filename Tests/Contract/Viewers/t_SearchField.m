/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SearchField.m - typing in the toolbar's search field starts a search
 * of the folder, as File > Find does (S-SRCH-001): the window becomes
 * 'Searching "<folder>"', shows the results as a list and finds items in
 * subfolders too, so it is no filter of the folder's own items.  Escape in
 * the field, emptying the field and Back each leave the search, back to the
 * folder and the view it showed, with nothing selected (S-SRCH-002). */

#import "ViewersCommon.h"

static NSArray *Names(WTPClient *c, NSNumber *w)
{
  return [[c itemNamesInWindow: w] sortedArrayUsingSelector: @selector(compare:)];
}

/* The folder shows again with none of its items selected; a column view
 * reports the folder of its last column as selected, which is no item. */
static BOOL ShowsFolder(WTPClient *c, NSNumber *w, NSString *root, NSString *view)
{
  NSArray *selected = [VWin(c, w) objectForKey: WTPWindowSelectedPaths];
  NSUInteger i;

  for (i = 0; i < [selected count]; i++)
    {
      if ([[selected objectAtIndex: i] hasPrefix: [root stringByAppendingString: @"/"]])
        {
          return NO;
        }
    }
  return [VProp(c, w, WTPWindowTitle) isEqual: [root lastPathComponent]]
    && [VProp(c, w, WTPWindowViewType) isEqual: view]
    && [Names(c, w) count] == 3;
}

static void Search(WTPClient *c, NSNumber *w, NSString *text)
{
  [c.app typeIntoSearchField: text inWindow: w];
  [c waitUntilIdle: 20.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: toolbar search field")
    NSString *root, *title;
    NSNumber *w;
    NSArray *want = [NSArray arrayWithObjects: @"alpha-inner.txt", @"alpha.txt", nil];
    unichar open = 0x201C, close = 0x201D;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"searchfield");
    VTouch(root, @"alpha.txt");
    VTouch(root, @"beta.txt");
    VTouch(VMkdir(root, @"sub"), @"alpha-inner.txt");
    title = [NSString stringWithFormat: @"Searching %@%@%@",
                      [NSString stringWithCharacters: &open length: 1],
                      [root lastPathComponent],
                      [NSString stringWithCharacters: &close length: 1]];

    w = VOpen(client, root, YES);
    [client.app setViewType: WTPViewTypeIcon ofWindow: w];
    [client waitUntilIdle: 20.0];
    VFocus(client, w);

    /* S-SRCH-001 */
    Search(client, w, @"alpha");
    PASS(VPOLL(10.0, [VProp(client, w, WTPWindowTitle) isEqual: title]),
         "S-SRCH-001 typing in the search field turns the window into %s (%s)",
         [title UTF8String], WTPStr(VProp(client, w, WTPWindowTitle)))
    PASS([VProp(client, w, WTPWindowViewType) isEqual: WTPViewTypeList],
         "S-SRCH-400 the results show as a list (%s)", WTPStr(VProp(client, w, WTPWindowViewType)))
    PASS(VPOLL(10.0, [Names(client, w) isEqual: want]),
         "S-SRCH-001 the search finds matches in subfolders too, not only the folder's own items (%s)",
         WTPStr(Names(client, w)))

    /* S-SRCH-002: Escape in the field */
    [client.app typeKeys: @"{escape}" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(10.0, ShowsFolder(client, w, root, WTPViewTypeIcon)),
         "S-SRCH-002 Escape in the search field leaves the search, back to the folder in icon view (%s, %s, %s)",
         WTPStr(VProp(client, w, WTPWindowTitle)), WTPStr(VProp(client, w, WTPWindowViewType)),
         WTPStr(Names(client, w)))

    /* S-SRCH-002: emptying the field */
    Search(client, w, @"alpha");
    PASS(VPOLL(10.0, [VProp(client, w, WTPWindowTitle) isEqual: title]), "searching again")
    Search(client, w, @"");
    PASS(VPOLL(10.0, ShowsFolder(client, w, root, WTPViewTypeIcon)),
         "S-SRCH-002 emptying the search field leaves the search (%s, %s, %s)",
         WTPStr(VProp(client, w, WTPWindowTitle)), WTPStr(VProp(client, w, WTPWindowViewType)),
         WTPStr(Names(client, w)))

    /* S-SRCH-002, S-SRCH-003: Back */
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    Search(client, w, @"alpha");
    PASS(VPOLL(10.0, [VProp(client, w, WTPWindowTitle) isEqual: title]), "searching from column view")
    PASS(VPOLL(10.0, [Names(client, w) isEqual: want]), "the search from column view finds both (%s)",
         WTPStr(Names(client, w)))
    PASS(VMenuEnabled(client, @"Go > Back"), "S-SRCH-003 Back is offered in a search")
    VMenu(client, @"Go > Back");
    PASS(VPOLL(10.0, ShowsFolder(client, w, root, WTPViewTypeColumn)),
         "S-SRCH-003 Back leaves the search, back to the folder in column view (%s, %s, %s)",
         WTPStr(VProp(client, w, WTPWindowTitle)), WTPStr(VProp(client, w, WTPWindowViewType)),
         WTPStr(Names(client, w)))

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: toolbar search field")

  [pool release];
  return 0;
}
