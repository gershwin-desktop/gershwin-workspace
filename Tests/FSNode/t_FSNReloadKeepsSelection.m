/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* t_FSNReloadKeepsSelection.m - a folder read anew (file system watcher,
 * refresh, an editor saving by replacing the file) keeps what was selected
 * in the list, icon and column views, and where they were scrolled.  An item
 * renamed in place is selected under its new name; one replaced by a new
 * file keeps its path. */

#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNIconsView.h"
#import "FSNListView.h"
#import "FSNFunctions.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSString *renamedFrom, *renamedTo, *replaced, *keptOut;
  NSWindow *win;
  id views[2];
  int v, i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNReloadSel_%d",
                                                                (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  for (i = 0; i < 80; i++) {
    [@"x" writeToFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"f%02d.txt", i]]
           atomically:NO];
  }
  renamedFrom = [dir stringByAppendingPathComponent:@"f02.txt"];
  renamedTo = [dir stringByAppendingPathComponent:@"g02.txt"];
  replaced = [dir stringByAppendingPathComponent:@"f03.txt"];
  keptOut = [dir stringByAppendingPathComponent:@"f04.txt"];

  views[0] = [[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)
                                dataSourceClass:[FSNListViewDataSource class]];
  views[1] = [[FSNIconsView alloc] init];
  [views[1] setFrame:NSMakeRect(0, 0, 400, 200)];

  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 200)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];

  for (v = 0; v < 2; v++) {
    id view = views[v];
    const char *kind = (v == 0) ? "list" : "icons";
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
    NSArray *selection = [NSArray arrayWithObjects:renamedFrom, replaced, nil];
    NSArray *expected = [NSArray arrayWithObjects:renamedTo, replaced, nil];
    NSPoint before;

    [scroll setHasVerticalScroller:YES];
    [scroll setDocumentView:view];
    [[win contentView] addSubview:scroll];
    [view showContentsOfNode:[FSNode nodeWithPath:dir]];
    [view selectRepsOfPaths:selection];
    [view selectionDidChange];
    PASS_EQUAL([NSSet setWithArray:[view selectedPaths]], [NSSet setWithArray:selection],
               "%s view: two items selected", kind);

    /* Scrolled as the user does, not as an owner restoring a saved position.
     * A bare icons view in a scroll view does not size itself to its icons
     * (the folder window's subclass does), so only the list can scroll. */
    if (v == 0) {
      FSNScrollViewToPosition(view, NSMakePoint(0, 120));
    }
    before = FSNScrollPositionOfView(view);
    PASS(v == 1 || before.y > 50, "%s view: scrolled down before the reload", kind);

    /* in place rename; an editor's save: new file moved over the old */
    rename([renamedFrom fileSystemRepresentation], [renamedTo fileSystemRepresentation]);
    [@"new" writeToFile:[dir stringByAppendingPathComponent:@"tmp"] atomically:NO];
    rename([[dir stringByAppendingPathComponent:@"tmp"] fileSystemRepresentation],
           [replaced fileSystemRepresentation]);

    [view reloadContents];
    PASS_EQUAL([NSSet setWithArray:[view selectedPaths]], [NSSet setWithArray:expected],
               "%s view: selection survives a reload, rename followed", kind);
    PASS(fabs(FSNScrollPositionOfView(view).y - before.y) < 1.0, "%s view: scroll position kept", kind);
    PASS(([[view selectedPaths] containsObject:keptOut] == NO), "%s view: nothing else selected",
         kind);

    /* back to the start state for the next view */
    rename([renamedTo fileSystemRepresentation], [renamedFrom fileSystemRepresentation]);
    [scroll removeFromSuperview];
    [scroll release];
    [view release];
  }

  /* columns */
  {
    FSNBrowser *browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:dir]
                                                visibleColumns:3
                                                      scroller:nil
                                                    cellsIcons:YES
                                                    acceptsDnd:NO
                                                 editableCells:YES
                                               selectionColumn:NO];
    NSArray *selection = [NSArray arrayWithObjects:renamedFrom, replaced, nil];
    NSArray *expected = [NSArray arrayWithObjects:renamedTo, replaced, nil];

    [browser setFrame:NSMakeRect(0, 0, 600, 300)];
    [[win contentView] addSubview:browser];
    [browser loadColumnZero];
    [[browser columnWithPath:dir] selectCellsWithPaths:selection sendAction:YES];
    PASS_EQUAL([NSSet setWithArray:[browser selectedPaths]], [NSSet setWithArray:selection],
               "column view: two items selected");

    rename([renamedFrom fileSystemRepresentation], [renamedTo fileSystemRepresentation]);
    [@"new" writeToFile:[dir stringByAppendingPathComponent:@"tmp"] atomically:NO];
    rename([[dir stringByAppendingPathComponent:@"tmp"] fileSystemRepresentation],
           [replaced fileSystemRepresentation]);

    [browser reloadContents];
    PASS_EQUAL([NSSet setWithArray:[browser selectedPaths]], [NSSet setWithArray:expected],
               "column view: selection survives a reload, rename followed");
    [browser release];
  }

  [fm removeItemAtPath:dir error:NULL];
  [win release];
  [arp release];
  return 0;
}
