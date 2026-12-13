/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserFocusAfterRename.m - a column that is shown again keeps the
 * focus where the user has it: in the column with the selection, so a
 * renamed folder stays lit as active, and in a field outside the columns
 * when an item goes away meanwhile.  The last column shown used to take
 * it either way: a renamed folder's empty column, or the columns from a
 * search field being typed in. */

#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSDictionary *renamed(NSString *dir, NSString *from, NSString *to)
{
  return [NSDictionary
      dictionaryWithObjectsAndKeys:@"WorkspaceRenameOperation", @"operation",
                                   [dir stringByAppendingPathComponent:from], @"source",
                                   [dir stringByAppendingPathComponent:to], @"destination",
                                   [NSArray arrayWithObject:from], @"files", nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNBrowserFocus_%d", (int)getpid()]];
  NSString *gone = [dir stringByAppendingPathComponent:@"gone.txt"];
  NSWindow *win;
  NSTextField *field;
  FSNBrowser *browser;
  NSMatrix *matrix;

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
  [@"x" writeToFile:gone atomically:NO];

  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 340)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 310, 200, 24)];
  [[win contentView] addSubview:field];
  browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:dir]
                                  visibleColumns:3
                                        scroller:nil
                                      cellsIcons:YES
                                      acceptsDnd:NO
                                   editableCells:YES
                                 selectionColumn:NO];
  [browser setFrame:NSMakeRect(0, 0, 600, 300)];
  [[win contentView] addSubview:browser];
  [browser loadColumnZero];
  [win becomeKeyWindow];
  matrix = [[browser columnWithPath:dir] cmatrix];

  START_SET("the focus when columns are shown again")

  /* A new folder, selected with its empty column beside it, is renamed. */
  [browser selectCellsWithNames:[NSArray arrayWithObject:@"New Folder"]
               inColumnWithPath:dir
                     sendAction:YES];
  [win makeFirstResponder:matrix];
  [fm moveItemAtPath:[dir stringByAppendingPathComponent:@"New Folder"]
              toPath:[dir stringByAppendingPathComponent:@"Named"]
               error:NULL];
  [browser nodeContentsDidChange:renamed(dir, @"New Folder", @"Named")];
  PASS([win firstResponder] == [[browser columnWithPath:dir] cmatrix],
       "a renamed folder's column keeps the focus");

  /* The renamed item is selected again once every view has it. */
  [win makeFirstResponder:matrix];
  [browser
      selectRepsOfPaths:[NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"Named"]]];
  PASS([win firstResponder] == [[browser columnWithPath:dir] cmatrix],
       "and keeps it when the folder is selected again");

  /* Typing in a field while an item in the columns goes away. */
  [win makeFirstResponder:field];
  [fm removeItemAtPath:gone error:NULL];
  [browser
      watchedPathChanged:[NSDictionary
                             dictionaryWithObjectsAndKeys:dir, @"path",
                                                          @"GWFileDeletedInWatchedDirectory",
                                                          @"event",
                                                          [NSArray arrayWithObject:@"gone.txt"],
                                                          @"files", nil]];
  PASS([win firstResponder] == field || [[win firstResponder] isKindOfClass:[NSText class]],
       "a field being typed in keeps it when an item goes away");

  END_SET("the focus when columns are shown again")

  [browser release];
  [field release];
  [win release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
