/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The History window (Go > Recents): the active window's Back and Forward
 * list, each folder as "name - enclosing folder" with the one shown
 * selected, as the old application lists it; a double click takes the
 * window there.  Its one column is as wide as its longest entry or the
 * window, so no entry is cut to the width of a default column. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWHistoryWindow.h"
#import "Testing.h"
#import <GWPlatform/GWNetwork.h>

/* The root's title comes from the sidebar, which is not built in here. */
NSString *GWSystemDiskTitle(void)
{
  return @"System Disk";
}

/* A window's history as the test sets it. */
@interface FakeSource : NSObject <GWHistorySource> {
@public
  NSArray *_paths;
  NSInteger _position;
  NSInteger _wentTo;
}
@end

@implementation FakeSource
- (NSArray *)historyPaths
{
  return _paths;
}
- (NSInteger)historyPosition
{
  return _position;
}
- (void)goToHistoryPosition:(NSInteger)position
{
  _wentTo = position;
  _position = position;
  [[NSNotificationCenter defaultCenter] postNotificationName:GWHistoryDidChangeNotification
                                                      object:self];
}
@end

static NSTableView *TableOf(NSWindow *window)
{
  for (NSView *view in [[window contentView] subviews]) {
    if ([view isKindOfClass:[NSScrollView class]]) {
      return (NSTableView *)[(NSScrollView *)view documentView];
    }
  }
  return nil;
}

static NSString *RowTitle(NSTableView *table, NSInteger row)
{
  return [[table dataSource] tableView:table
             objectValueForTableColumn:[[table tableColumns] firstObject]
                                   row:row];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("History window entries")
  PASS_EQUAL(GWHistoryEntryTitle(@"/"), @"System Disk - /", "the root is the system disk in /");
  PASS_EQUAL(GWHistoryEntryTitle(@"/tmp/home/fx"), @"fx - /tmp/home",
             "a folder is its name, then the folder it is in");
  PASS_EQUAL(GWHistoryEntryTitle([GWNetworkFolder defaultPath]), @"Network - /",
             "the Network window's folder reads as the Network place");
  END_SET("History window entries")

  START_SET("History window list")
  if (!StartApplicationServer()) {
    SKIP("no X server to draw on")
  }
  NSString *base = [NSTemporaryDirectory() stringByResolvingSymlinksInPath];
  NSString *deep = [base
      stringByAppendingPathComponent:@"a-folder-with-a-name-that-is-longer-than-a-default-column-"
                                     @"and-than-the-window-it-is-listed-in-so-it-would-be-cut"];
  NSString *fx = [base stringByAppendingPathComponent:@"fx"];
  FakeSource *source = [[[FakeSource alloc] init] autorelease];
  source->_paths = [@[ deep, @"/", fx ] retain];
  source->_position = 1;
  source->_wentTo = -1;
  GWHistoryWindow *history = [GWHistoryWindow sharedHistory];
  [history showHistoryOf:source];
  NSWindow *window = [history window];
  NSTableView *table = TableOf(window);
  PASS([table numberOfRows] == 3, "it lists the window's folders, not the recent folders");
  PASS_EQUAL(RowTitle(table, 1), @"System Disk - /", "in their Back and Forward order");
  PASS_EQUAL(RowTitle(table, 2), ([NSString stringWithFormat:@"fx - %@", base]),
             "each as its name, then the folder it is in");
  PASS([table selectedRow] == 1, "the folder the window shows is selected");

  NSTableColumn *column = [[table tableColumns] firstObject];
  PASS(column != nil && [column width] >= 480,
       "the column is as wide as the longest entry, not a default 100 (%g)",
       column ? [column width] : 0);
  NSRect frame = [window frame];
  frame.size.width += 600;
  [window setFrame:frame display:YES];
  CGFloat available = [[table enclosingScrollView] contentSize].width;
  PASS([column width] >= available - 2, "and a wide window is filled (%g of %g)", [column width],
       available);

  [table selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
  [history performSelector:@selector(openChosen:) withObject:table];
  PASS(source->_wentTo == 2, "a double click takes the window to that folder");
  PASS([table selectedRow] == 2, "and the list follows it");

  source->_position = 0;
  [[NSNotificationCenter defaultCenter] postNotificationName:GWHistoryDidChangeNotification
                                                      object:source];
  PASS([table selectedRow] == 0, "a step the window takes itself shows in the list");
  [window close];
  END_SET("History window list")

  [pool release];
  return 0;
}
