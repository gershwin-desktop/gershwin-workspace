/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder whose name is shown translated, as "Documents" is shown as
 * "Dokumente" in German, is still found by the name it has on disk: file
 * operations and the watcher report on-disk names. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNBrowserCell.h"
#import "FSNode.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"fsnondisk-%d", getpid()]];
  NSString *docs = [root stringByAppendingPathComponent: @"Documents"];
  FSNBrowser *browser;
  FSNBrowserColumn *col;
  FSNode *docsNode;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSUserDefaults setUserLanguages: [NSArray arrayWithObject: @"German"]];
  [NSApplication sharedApplication];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: docs withIntermediateDirectories: YES attributes: nil error: NULL];
  [[NSData data] writeToFile: [root stringByAppendingPathComponent: @"note"] atomically: NO];

  docsNode = [FSNode nodeWithPath: docs];
  PASS_EQUAL([docsNode name], @"Dokumente", "the folder's name is shown translated");
  PASS([FSNode subnodeWithName: @"Documents"
                    inSubnodes: [[FSNode nodeWithPath: root] subNodes]] != nil,
       "a subnode is found by its name on disk");

  browser = [[FSNBrowser alloc] initWithBaseNode: [FSNode nodeWithPath: root]
                                  visibleColumns: 3
                                        scroller: nil
                                      cellsIcons: NO
                                      acceptsDnd: NO
                                   editableCells: NO
                                 selectionColumn: NO];
  [browser setFrame: NSMakeRect(0, 0, 602, 300)];
  [browser loadColumnZero];
  col = [browser columnWithPath: root];

  PASS([col cellWithName: @"Documents"] != nil, "its row is found by its name on disk");

  [col selectCellsWithNames: [NSArray arrayWithObject: @"Documents"] sendAction: NO];
  PASS([[[col cmatrix] selectedCells] count] == 1, "its row is selected by its name on disk");

  [col addCellsWithNames: [NSArray arrayWithObject: @"Documents"]];
  PASS([[[col cmatrix] cells] count] == 2, "reported again as created, it keeps one row");

  [fm removeFileAtPath: docs handler: nil];
  [col removeCellsWithNames: [NSArray arrayWithObject: @"Documents"]];
  PASS([[[col cmatrix] cells] count] == 1, "reported as deleted, its row goes");

  [browser release];
  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
