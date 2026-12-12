/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListEditorClearsIcon.m - the name editor of a list row starts past
 * the row's icon, also for an item whose icon is not loaded yet: a new
 * folder is renamed at once, before its row was ever drawn, and the
 * editor used to cover its icon. */

#import "FSNListRowModel.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNListEditor_%d", (int)getpid()]];
  FSNListView *view;
  FSNListViewDataSource *ds;
  NSTextField *editor;
  NSInteger col;
  NSRect cell;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"New Folder"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];

  view = [[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)
                            dataSourceClass:[FSNListViewDataSource class]];
  ds = (FSNListViewDataSource *)[view dataSource];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  [view selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];

  START_SET("the name editor of a row not drawn yet")

  PASS([[[ds reps] objectAtIndex:0] icon] == nil, "the row's icon is not loaded yet");
  editor = [ds nameEditorForRenamingRep:[[ds reps] objectAtIndex:0]];
  col = [view columnWithIdentifier:[NSNumber numberWithInt:FSNInfoNameType]];
  cell = [view frameOfCellAtColumn:col row:0];
  PASS(editor != nil &&
           NSMinX([editor frame]) - NSMinX(cell) >= FSNListIconXForDepth(0) + [ds listIconSize],
       "the editor starts past the place of the icon");

  END_SET("the name editor of a row not drawn yet")

  [view release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
