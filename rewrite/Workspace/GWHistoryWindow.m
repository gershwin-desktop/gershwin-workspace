/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWHistoryWindow.h"
#import "GWRecentFolders.h"

@implementation GWHistoryWindow {
  NSTableView *_table;
  __weak GWAppDelegate *_owner;
}

+ (instancetype)sharedHistory
{
  static GWHistoryWindow *shared;
  if (shared == nil) {
    shared = [[GWHistoryWindow alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  NSWindow *window =
      [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 250, 380)
                                  styleMask:NSTitledWindowMask | NSClosableWindowMask |
                                            NSMiniaturizableWindowMask | NSResizableWindowMask
                                    backing:NSBackingStoreBuffered
                                      defer:YES];
  [window setTitle:@"History"];
  [window setReleasedWhenClosed:NO];
  self = [super initWithWindow:window];
  if (self != nil) {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[window contentView] bounds]];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _table = [[NSTableView alloc] initWithFrame:[scroll bounds]];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"path"];
    [column setEditable:NO];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    [_table addTableColumn:column];
    [_table setHeaderView:nil];
    [_table setDataSource:self];
    [_table setDelegate:self];
    [_table setTarget:self];
    [_table setDoubleAction:@selector(openChosen:)];
    [scroll setDocumentView:_table];
    [[window contentView] addSubview:scroll];
  }
  return self;
}

- (void)showForOwner:(GWAppDelegate *)owner
{
  _owner = owner;
  [_table reloadData];
  [self showWindow:nil];
  [[self window] makeKeyAndOrderFront:nil];
}

- (void)openChosen:(id)sender
{
  NSInteger row = [_table clickedRow];
  NSArray *paths = [[GWRecentFolders sharedRecentFolders] paths];
  if (row >= 0 && row < (NSInteger)[paths count]) {
    [_owner openFolderAtPath:[paths objectAtIndex:row] newBrowser:NO];
  }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return [[[GWRecentFolders sharedRecentFolders] paths] count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  return [[[GWRecentFolders sharedRecentFolders] paths] objectAtIndex:row];
}

@end
