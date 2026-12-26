/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ListParity.m - what the list shows as the old application does: the Size
 * column is the space an item takes (S-VIEW-121), dates read "Today" and
 * "Yesterday" by default (S-VIEW-118), the Kind column names the kind
 * (S-VIEW-101), and View > Sort By marks the key the list and the column view
 * are sorted by (S-VIEW-109).  The old application does not report the cells
 * of its list rows over WTP, so the cell checks only hold for the new one. */

#import "ViewersCommon.h"

static void PWrite(NSString *dir, NSString *name, NSUInteger bytes)
{
  [[NSMutableData dataWithLength: bytes] writeToFile: [dir stringByAppendingPathComponent: name]
                                          atomically: NO];
}

static NSString *PCell(WTPClient *c, NSNumber *w, NSString *name, NSString *column)
{
  return WTPPlain([[[c itemNamed: name inWindow: w] objectForKey: WTPItemCells] objectForKey: column]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: list parity")
    NSString *root, *size, *date, *kind, *space, *today;
    NSArray *keys;
    NSUInteger i, marked;
    NSNumber *w;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"listparity");
    PWrite(root, @"a.txt", 8);
    VMkdir(root, @"Dir");
    PWrite(root, @"p.html", 13);
    PWrite(root, @"pic.tiff", 13);
    PWrite(root, @"sound.wav", 13);
    VMkdir(root, @"Doc.rtfd");

    w = VOpen(client, root, YES);
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client.app setViewOption: @"listColumns"
                      toValue: [NSArray arrayWithObjects: @"dateModified", @"size", @"kind", nil]
                     ofWindow: w];
    [client waitUntilIdle: 20.0];

    size = PCell(client, w, @"a.txt", @"size");
    space = VSpaceText([NSArray arrayWithObject: [root stringByAppendingPathComponent: @"a.txt"]]);
    WTP_PASS_FIXED([size isEqual: space], "S-VIEW-121",
                   "S-VIEW-121 the Size column shows the space an 8 byte file takes (%s, want %s)",
                   WTPStr(size), WTPStr(space));
    date = PCell(client, w, @"a.txt", @"dateModified");
    today = @"^Today [0-9]{1,2}:[0-9]{2}( [AP]M)?$";
    WTP_PASS_FIXED([date rangeOfString: today options: NSRegularExpressionSearch].location == 0,
                   "S-VIEW-118",
                   "S-VIEW-118 a fresh list shows relative dates (%s)", WTPStr(date));
    kind = PCell(client, w, @"a.txt", @"kind");
    WTP_PASS_FIXED([kind isEqual: @"Plain Text Document"], "S-VIEW-101",
                   "S-VIEW-101 the Kind of a text file (%s)", WTPStr(kind));
    kind = PCell(client, w, @"p.html", @"kind");
    WTP_PASS_FIXED([kind isEqual: @"HTML Document"], "S-VIEW-101",
                   "S-VIEW-101 the Kind of an HTML file (%s)", WTPStr(kind));
    kind = PCell(client, w, @"pic.tiff", @"kind");
    WTP_PASS_FIXED([kind isEqual: @"TIFF Image"], "S-VIEW-101",
                   "S-VIEW-101 the Kind of a TIFF file (%s)", WTPStr(kind));
    kind = PCell(client, w, @"sound.wav", @"kind");
    WTP_PASS_FIXED([kind isEqual: @"WAV Audio"], "S-VIEW-101",
                   "S-VIEW-101 the Kind of a WAV file (%s)", WTPStr(kind));
    kind = PCell(client, w, @"Doc.rtfd", @"kind");
    WTP_PASS_FIXED([kind isEqual: @"Rich Text Document"], "S-VIEW-101",
                   "S-VIEW-101 a document package is the document it holds (%s)", WTPStr(kind));

    /* S-VIEW-109: the check mark follows the sort. */
    VFocus(client, w);
    PASS(VMenuState(client, @"View > Sort By > Name") == VStateOn,
         "S-VIEW-109 a list sorted by Name marks Sort By > Name")
    VMenu(client, @"View > Sort By > Kind");
    keys = [NSArray arrayWithObjects: @"Name", @"Kind", @"Date Modified", @"Size", nil];
    for (i = 0, marked = 0; i < [keys count]; i++)
      {
        marked += VMenuState(client, [@"View > Sort By > " stringByAppendingString:
                                         [keys objectAtIndex: i]]) == VStateOn ? 1 : 0;
      }
    PASS(VMenuState(client, @"View > Sort By > Kind") == VStateOn && marked == 1,
         "S-VIEW-109 choosing Kind moves the one mark to Kind")
    VClose(client, w);

    w = VOpen(client, VMkdir(root, @"Dir"), YES);
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    VFocus(client, w);
    PASS(VMenuState(client, @"View > Sort By > Name") == VStateOn,
         "S-VIEW-109 a column view sorted by Name marks Sort By > Name")

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: list parity")

  [pool release];
  return 0;
}
