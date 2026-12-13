/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserEditorClearsIcon.m - the name editor of a column cell starts
 * past the cell's icon, also for a cell never drawn: a new folder is
 * renamed at once, before its cell was ever drawn, and the editor used to
 * cover its icon. */

#import "FSNBrowser.h"
#import "FSNBrowserCell.h"
#import "FSNBrowserColumn.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNBrowserEditor_%d", (int)getpid()]];
  NSString *made = [dir stringByAppendingPathComponent:@"New Folder"];
  FSNBrowser *browser;
  FSNBrowserColumn *col;
  FSNBrowserCell *cell;
  NSMatrix *matrix;
  NSTextField *editor;
  NSInteger row, column;
  NSRect frame;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:made withIntermediateDirectories:YES attributes:nil error:NULL];

  browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:dir]
                                  visibleColumns:3
                                        scroller:nil
                                      cellsIcons:YES
                                      acceptsDnd:NO
                                   editableCells:YES
                                 selectionColumn:NO];
  [browser setFrame:NSMakeRect(0, 0, 600, 300)];
  [browser loadColumnZero];
  [browser selectCellsWithNames:[NSArray arrayWithObject:@"New Folder"]
               inColumnWithPath:dir
                     sendAction:NO];
  col = [browser columnWithPath:dir];
  cell = [col cellWithPath:made];
  matrix = [col cmatrix];
  [matrix getRow:&row column:&column ofCell:cell];
  frame = [matrix convertRect:[matrix cellFrameAtRow:row column:column] toView:browser];

  START_SET("the name editor of a cell not drawn yet")

  editor = [browser nameEditorForRenamingRep:cell];
  PASS(editor != nil && NSMinX([editor frame]) >= NSMinX(frame) + [cell iconSize],
       "the editor starts past the place of the icon");

  END_SET("the name editor of a cell not drawn yet")

  [browser release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
