/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNSelectAfterCopy.m - items pasted, dropped, duplicated or moved into
 * a folder come up selected in the list and icon views showing it, so the
 * user sees at once what arrived. */

#import "FSNBrowser.h"
#import "FSNIconsView.h"
#import "FSNListView.h"
#import "FSNRenameController.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSDictionary *operation(NSString *type, NSString *destination, NSArray *files)
{
  return
      [NSDictionary dictionaryWithObjectsAndKeys:type, @"operation", @"/nonexistent", @"source",
                                                 destination, @"destination", files, @"files", nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSArray *arrived;
  NSArray *paths;
  id views[2];
  NSWindow *win;
  NSScrollView *scroll;
  int v;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNSelectAfterCopy_%d",
                                                                (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"old.txt"] atomically:NO];

  views[0] = [[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)
                                dataSourceClass:[FSNListViewDataSource class]];
  views[1] = [[FSNIconsView alloc] init];
  [views[1] setFrame:NSMakeRect(0, 0, 600, 300)];

  /* Names are edited in a window, as in a folder window. */
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];

  for (v = 0; v < 2; v++) {
    id view = views[v];
    NSString *kind = (v == 0) ? @"list" : @"icons";

    /* A list sits in a scroll view, which carries its column titles. */
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
    [scroll setDocumentView:view];
    [[win contentView] addSubview:scroll];

    [view showContentsOfNode:[FSNode nodeWithPath:dir]];
    [view selectRepsOfPaths:[NSArray
                                arrayWithObject:[dir stringByAppendingPathComponent:@"old.txt"]]];

    arrived = [NSArray arrayWithObjects:[NSString stringWithFormat:@"%@-a.txt", kind],
                                        [NSString stringWithFormat:@"%@-b.txt", kind], nil];
    paths = [NSArray
        arrayWithObjects:[dir stringByAppendingPathComponent:[arrived objectAtIndex:0]],
                         [dir stringByAppendingPathComponent:[arrived objectAtIndex:1]], nil];
    [@"x" writeToFile:[paths objectAtIndex:0] atomically:NO];
    [@"x" writeToFile:[paths objectAtIndex:1] atomically:NO];
    [view nodeContentsDidChange:operation(NSWorkspaceCopyOperation, dir, arrived)];
    PASS_EQUAL([NSSet setWithArray:[view selectedPaths]], [NSSet setWithArray:paths],
               "%s view: copied items come up selected", [kind UTF8String]);

    [@"x" writeToFile:[dir stringByAppendingPathComponent:@"moved.txt"] atomically:NO];
    [view nodeContentsDidChange:operation(NSWorkspaceMoveOperation, dir,
                                          [NSArray arrayWithObject:@"moved.txt"])];
    PASS_EQUAL([view selectedPaths],
               [NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"moved.txt"]],
               "%s view: a moved item comes up selected alone", [kind UTF8String]);
    [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"moved.txt"] error:NULL];
    [view nodeContentsDidChange:operation(NSWorkspaceMoveOperation, @"/elsewhere",
                                          [NSArray arrayWithObject:@"moved.txt"])];

    /* A folder the user just made comes up selected with its name open for
     * typing, so it can be named at once. */
    [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"New Folder"]
        withIntermediateDirectories:NO
                         attributes:nil
                              error:NULL];
    [view nodeContentsDidChange:operation(@"WorkspaceCreateDirOperation", dir,
                                          [NSArray arrayWithObject:@"New Folder"])];
    PASS_EQUAL([view selectedPaths],
               [NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"New Folder"]],
               "%s view: a new folder comes up selected", [kind UTF8String]);
    PASS([[FSNRenameController sharedController] isEditing],
         "%s view: with its name open for typing", [kind UTF8String]);
    [[FSNRenameController sharedController] commitActiveEditing];
    [fm removeItemAtPath:[dir stringByAppendingPathComponent:@"New Folder"] error:NULL];
    [scroll removeFromSuperview];
    [scroll release];
    [view release];
  }

  /* In columns too: the new folder is selected in the column of the
   * folder it was made in, with its name open for typing. */
  {
    FSNBrowser *browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:dir]
                                                visibleColumns:3
                                                      scroller:nil
                                                    cellsIcons:YES
                                                    acceptsDnd:NO
                                                 editableCells:YES
                                               selectionColumn:NO];
    NSString *made = [dir stringByAppendingPathComponent:@"New Folder"];

    [browser setFrame:NSMakeRect(0, 0, 600, 300)];
    [[win contentView] addSubview:browser];
    [browser loadColumnZero];
    /* Arrivals are selected only in the window the user works in. */
    [win becomeKeyWindow];
    [fm createDirectoryAtPath:made withIntermediateDirectories:NO attributes:nil error:NULL];
    [browser nodeContentsDidChange:operation(@"WorkspaceCreateDirOperation", dir,
                                             [NSArray arrayWithObject:@"New Folder"])];
    PASS_EQUAL([browser selectedPaths], [NSArray arrayWithObject:made],
               "column view: a new folder comes up selected");
    PASS([[FSNRenameController sharedController] isEditing],
         "column view: with its name open for typing");
    [[FSNRenameController sharedController] commitActiveEditing];

    /* A duplicate comes up selected in columns as in the other views. */
    [@"x" writeToFile:[dir stringByAppendingPathComponent:@"old copy.txt"] atomically:NO];
    [browser nodeContentsDidChange:operation(NSWorkspaceDuplicateOperation, dir,
                                             [NSArray arrayWithObject:@"old copy.txt"])];
    PASS_EQUAL([browser selectedPaths],
               [NSArray arrayWithObject:[dir stringByAppendingPathComponent:@"old copy.txt"]],
               "column view: a duplicate comes up selected");
    [browser removeFromSuperview];
    [browser release];
  }
  [win release];

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
