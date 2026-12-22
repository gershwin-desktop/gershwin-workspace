/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The History window (Go > Recents): its one column is as wide as its longest path or the window,
 * so the paths it lists are not cut to the width of a default column. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWHistoryWindow.h"
#import "GWRecentFolders.h"
#import "Testing.h"

/* The root's title comes from the sidebar, which is not built in here. */
NSString *GWSystemDiskTitle(void)
{
  return @"System Disk";
}

static NSTableView *TableOf(NSWindow *window)
{
  for (NSView *view in [[window contentView] subviews]) {
    if ([view isKindOfClass:[NSScrollView class]]) {
      return (NSTableView *)[(NSScrollView *)view documentView];
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("History window column")
  if (!StartApplicationServer()) {
    SKIP("no X server to draw on")
  }
  NSString *deep = [NSTemporaryDirectory()
      stringByAppendingPathComponent:@"a-folder-with-a-name-that-is-longer-than-a-default-column-"
                                     @"and-than-the-window-it-is-listed-in-so-it-would-be-cut"];
  [[GWRecentFolders sharedRecentFolders] noteFolder:deep];
  GWHistoryWindow *history = [GWHistoryWindow sharedHistory];
  [history showForOwner:nil];
  NSWindow *window = [history window];
  NSTableView *table = TableOf(window);
  NSTableColumn *column = [[table tableColumns] firstObject];
  CGFloat available = [[table enclosingScrollView] contentSize].width;
  PASS(column != nil && [column width] >= 480,
       "the column is as wide as the longest path, not a default 100 (%g)",
       column ? [column width] : 0);

  NSRect frame = [window frame];
  frame.size.width += 600;
  [window setFrame:frame display:YES];
  available = [[table enclosingScrollView] contentSize].width;
  PASS([column width] >= available - 2, "and a wide window is filled (%g of %g)", [column width],
       available);
  END_SET("History window column")

  [pool release];
  return 0;
}
