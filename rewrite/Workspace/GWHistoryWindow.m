/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWHistoryWindow.h"
#import "GWLocalization.h"
#import "GWRecentFolders.h"
#import "GWVolumePictures.h"

NSString *const GWHistoryDidChangeNotification = @"GWHistoryDidChangeNotification";

NSString *GWHistoryEntryTitle(NSString *path)
{
  /* The Network window shows one place, not the folder that keeps it
   * (S-NET-110), so it reads as the old /Network did. */
  if (GWPathIsNetworkPlace(path)) {
    return GWLocalized(@"Network - /", @"History entry of the Network window");
  }
  /* The root is its own enclosing folder, so it reads "System Disk - /". */
  return [NSString stringWithFormat:@"%@ - %@", GWRecentFolderTitle(path),
                                    [path stringByDeletingLastPathComponent]];
}

@implementation GWHistoryWindow {
  NSTableView *_table;
  __weak id<GWHistorySource> _source;
  /* The entries as last read from the source, so a row and its title stay
   * together while the table draws. */
  NSArray *_paths;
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
  [window setTitle:GWLocalized(@"History", @"window title")];
  [window setReleasedWhenClosed:NO];
  self = [super initWithWindow:window];
  if (self != nil) {
    _paths = @[];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:[[window contentView] bounds]];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _table = [[NSTableView alloc] initWithFrame:[scroll bounds]];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"path"];
    [column setEditable:NO];
    [column setResizingMask:NSTableColumnAutoresizingMask];
    [_table addTableColumn:column];
    [_table setHeaderView:nil];
    /* The column is as wide as the longest entry or the window, whichever is more: an entry is
     * never cut, a narrow window scrolls (see -fitColumn). */
    [_table setColumnAutoresizingStyle:NSTableViewNoColumnAutoresizing];
    [_table setDataSource:self];
    [_table setDelegate:self];
    [_table setTarget:self];
    [_table setDoubleAction:@selector(openChosen:)];
    [scroll setDocumentView:_table];
    [[window contentView] addSubview:scroll];
    [window setDelegate:self];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self
               selector:@selector(historyChanged:)
                   name:GWHistoryDidChangeNotification
                 object:nil];
    [center addObserver:self
               selector:@selector(windowBecameKey:)
                   name:NSWindowDidBecomeKeyNotification
                 object:nil];
    [self fitColumn];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)fitColumn
{
  NSTableColumn *column = [[_table tableColumns] firstObject];
  NSFont *font = [NSFont systemFontOfSize:[NSFont systemFontSize]];
  CGFloat longest = 0;
  for (NSString *path in _paths) {
    longest =
        MAX(longest,
            [GWHistoryEntryTitle(path) sizeWithAttributes:@{ NSFontAttributeName : font }].width);
  }
  /* The cell's own margin on both sides. */
  [column setWidth:MAX([[_table enclosingScrollView] contentSize].width, ceil(longest) + 10)];
}

- (void)windowDidResize:(NSNotification *)notification
{
  [self fitColumn];
}

/* Reads the source's list again and selects the folder it shows. */
- (void)reload
{
  id<GWHistorySource> source = _source;
  _paths = [[source historyPaths] copy] ?: @[];
  [_table reloadData];
  [self fitColumn];
  NSInteger position = [source historyPosition];
  if (position >= 0 && position < (NSInteger)[_paths count]) {
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)position]
        byExtendingSelection:NO];
    [_table scrollRowToVisible:position];
  }
  else {
    [_table deselectAll:nil];
  }
}

- (void)showHistoryOf:(id<GWHistorySource>)source
{
  _source = source;
  [self reload];
  [self showWindow:nil];
  [[self window] makeKeyAndOrderFront:nil];
}

- (void)historyChanged:(NSNotification *)note
{
  if ([note object] == _source) {
    [self reload];
  }
}

/* The list follows the window the user turns to, as the old one does. */
- (void)windowBecameKey:(NSNotification *)note
{
  id delegate = [[note object] delegate];
  if (delegate != _source && [delegate conformsToProtocol:@protocol(GWHistorySource)]) {
    _source = delegate;
    [self reload];
  }
}

- (void)openChosen:(id)sender
{
  /* A double click has selected the row it hit. */
  NSInteger row = [_table selectedRow];
  if (row >= 0 && row < (NSInteger)[_paths count]) {
    [_source goToHistoryPosition:row];
  }
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[_paths count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  return GWHistoryEntryTitle([_paths objectAtIndex:(NSUInteger)row]);
}

@end
