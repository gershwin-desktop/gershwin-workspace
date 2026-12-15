/*
 * GWRewindPanel.m - the Rewind window: a folder's snapshots, and getting
 * items back from them.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWRewindPanel.h"
#import "GWRewindActivity.h"
#import "GWRewind.h"
#import "GWRewindScheduleSheet.h"
#import "AppearanceMetrics.h"
#import "GWPushButton.h"
#import "Workspace.h"

static const float PanelWidth = 640.0;
static const float PanelHeight = 420.0;
static const float SnapshotListWidth = 220.0;
static const float TitleHeight = 18.0;

static GWRewindPanel *sharedPanel = nil;

@implementation GWRewindPanel

+ (GWRewindPanel *)sharedPanel
{
  if (sharedPanel == nil)
    {
      sharedPanel = [GWRewindPanel new];
    }
  return sharedPanel;
}

+ (BOOL)isAvailableForFolder:(NSString *)folder
{
  return folder != nil && GWRewindSnapshotRoot(folder) != nil;
}

+ (BOOL)isScheduleAvailable
{
  return [GWRewindSchedule isAvailableForHome: NSHomeDirectory() toolPath: GWRewindToolPath];
}

- (void)dealloc
{
  [_panel release];
  [_scheduleSheet release];
  [_dateFormatter release];
  [_folder release];
  [_snapshots release];
  [_items release];
  [super dealloc];
}

- (NSTableView *)tableInScrollView:(NSRect)frame
                            column:(NSString *)title
                          resizing:(unsigned)mask
                            parent:(NSView *)parent
{
  NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: frame] autorelease];
  NSTableView *table = [[[NSTableView alloc] initWithFrame:
                                                [[scroll contentView] bounds]] autorelease];
  NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: title] autorelease];

  [[column headerCell] setStringValue: title];
  [column setWidth: frame.size.width];
  [column setResizingMask: NSTableColumnAutoresizingMask];
  [table addTableColumn: column];
  [table setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
  [table setDataSource: self];
  [table setDelegate: self];
  [scroll setDocumentView: table];
  [scroll setHasVerticalScroller: YES];
  [scroll setBorderType: NSBezelBorder];
  [scroll setAutoresizingMask: mask];
  [parent addSubview: scroll];
  return table;
}

- (void)buildPanel
{
  float listsBottom = METRICS_CONTENT_BOTTOM_MARGIN + METRICS_BUTTON_HEIGHT
                      + METRICS_BUTTON_VERT_INTERSPACE;
  float titleY = PanelHeight - METRICS_CONTENT_TOP_MARGIN - TitleHeight;
  float listsHeight = titleY - METRICS_SPACE_8 - listsBottom;
  float itemsX = METRICS_CONTENT_SIDE_MARGIN + SnapshotListWidth + METRICS_SPACE_8;
  float x = PanelWidth - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH;
  float buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
  float statusX;
  NSView *content;

  _panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, PanelWidth, PanelHeight)
                                      styleMask: NSTitledWindowMask | NSClosableWindowMask
                                                 | NSResizableWindowMask
                                        backing: NSBackingStoreBuffered
                                          defer: YES];
  [_panel setTitle: NSLocalizedString(@"Rewind", @"")];
  [_panel setReleasedWhenClosed: NO];
  [_panel setMinSize: NSMakeSize(METRICS_WIN_MIN_WIDTH, 300)];
  [_panel setFrameAutosaveName: @"GWRewindPanel"];
  content = [_panel contentView];

  _titleField = [[[NSTextField alloc]
                   initWithFrame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, titleY,
                                             PanelWidth - 2 * METRICS_CONTENT_SIDE_MARGIN,
                                             TitleHeight)] autorelease];
  [_titleField setEditable: NO];
  [_titleField setSelectable: NO];
  [_titleField setBezeled: NO];
  [_titleField setDrawsBackground: NO];
  [_titleField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview: _titleField];

  _snapshotTable = [self tableInScrollView: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, listsBottom,
                                                       SnapshotListWidth, listsHeight)
                                    column: NSLocalizedString(@"Snapshot", @"")
                                  resizing: NSViewHeightSizable
                                    parent: content];
  _itemTable = [self tableInScrollView: NSMakeRect(itemsX, listsBottom,
                                                   PanelWidth - METRICS_CONTENT_SIDE_MARGIN
                                                   - itemsX, listsHeight)
                                column: NSLocalizedString(@"Name", @"")
                              resizing: NSViewWidthSizable | NSViewHeightSizable
                                parent: content];
  [_itemTable setAllowsMultipleSelection: YES];

  _restoreButton = GWPushButton(NSLocalizedString(@"Restore", @""),
                                self, @selector(restore:),
                                NSMakeRect(x, buttonY,
                                           METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT));
  [_restoreButton setKeyEquivalent: @"\r"];
  [_restoreButton setAutoresizingMask: NSViewMinXMargin];
  [content addSubview: _restoreButton];
  x -= METRICS_BUTTON_HORIZ_INTERSPACE + METRICS_BUTTON_MIN_WIDTH + 20;
  _showButton = GWPushButton(NSLocalizedString(@"Show Snapshot", @""),
                             self, @selector(showSnapshot:),
                             NSMakeRect(x, buttonY,
                                        METRICS_BUTTON_MIN_WIDTH + 20, METRICS_BUTTON_HEIGHT));
  [_showButton setAutoresizingMask: NSViewMinXMargin];
  [content addSubview: _showButton];

  _scheduleButton = GWPushButton(NSLocalizedString(@"Schedule...", @""),
                                 self, @selector(schedule:),
                                 NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, buttonY,
                                            METRICS_BUTTON_MIN_WIDTH, METRICS_BUTTON_HEIGHT));
  [content addSubview: _scheduleButton];

  statusX = METRICS_CONTENT_SIDE_MARGIN + METRICS_BUTTON_MIN_WIDTH
            + METRICS_BUTTON_HORIZ_INTERSPACE;
  _spinner = [[[NSProgressIndicator alloc]
                initWithFrame: NSMakeRect(statusX, buttonY + 2, 16, 16)] autorelease];
  [_spinner setStyle: NSProgressIndicatorSpinningStyle];
  [_spinner setDisplayedWhenStopped: NO];
  [content addSubview: _spinner];
  _statusField = [[[NSTextField alloc]
                    initWithFrame: NSMakeRect(statusX + 16 + METRICS_SPACE_8, buttonY,
                                              x - METRICS_BUTTON_HORIZ_INTERSPACE
                                              - (statusX + 16 + METRICS_SPACE_8),
                                              METRICS_BUTTON_HEIGHT)] autorelease];
  [_statusField setEditable: NO];
  [_statusField setSelectable: NO];
  [_statusField setBezeled: NO];
  [_statusField setDrawsBackground: NO];
  [_statusField setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
  [_statusField setAutoresizingMask: NSViewWidthSizable];
  [content addSubview: _statusField];

  _dateFormatter = [[NSDateFormatter alloc] init];
  [_dateFormatter setDateStyle: NSDateFormatterMediumStyle];
  [_dateFormatter setTimeStyle: NSDateFormatterShortStyle];

  [_panel center];
}

/* The spinner turns while anything runs, whichever ends first. */
- (void)takeActivityEvent:(GWRewindActivityEvent)event
{
  _activity = GWRewindActivityAfterEvent(_activity, event);
  if (GWRewindActivityIsBusy(_activity))
    {
      [_spinner startAnimation: self];
    }
  else
    {
      [_spinner stopAnimation: self];
    }
}

- (void)updateButtons
{
  BOOL hasSnapshot = ([_snapshotTable selectedRow] >= 0);

  [_showButton setEnabled: hasSnapshot];
  [_restoreButton setEnabled: hasSnapshot && (_activity & GWRewindRestoring) == 0
                              && [_itemTable numberOfSelectedRows] > 0];
}

- (GWRewindSnapshot *)selectedSnapshot
{
  NSInteger row = [_snapshotTable selectedRow];

  return (row >= 0 && row < (NSInteger)[_snapshots count]) ? [_snapshots objectAtIndex: row]
                                                            : nil;
}

- (void)loadItems
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  NSMutableArray *items = [NSMutableArray array];
  NSEnumerator *e;
  NSString *name;

  e = [[[NSFileManager defaultManager] directoryContentsAtPath: [snapshot folderPath]]
        objectEnumerator];
  while ((name = [e nextObject]) != nil)
    {
      /* As the folder window shows it by default. */
      if ([name hasPrefix: @"."] == NO)
        {
          [items addObject: name];
        }
    }
  [items sortUsingSelector: @selector(localizedCaseInsensitiveCompare:)];
  ASSIGN(_items, items);
  [_itemTable deselectAll: self];
  [_itemTable reloadData];
  [self updateButtons];
}

/* Runs on its own thread: looking into each snapshot mounts it, which can
 * take a while with hundreds of them. */
- (void)listSnapshotsInBackground:(NSDictionary *)request
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *snapshots = GWRewindSnapshotsOfFolder([request objectForKey: @"folder"]);

  [self performSelectorOnMainThread: @selector(snapshotsListed:)
                         withObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                                     [request objectForKey: @"generation"],
                                                     @"generation", snapshots, @"snapshots",
                                                     nil]
                      waitUntilDone: NO];
  [arp release];
}

- (void)snapshotsListed:(NSDictionary *)result
{
  if ([[result objectForKey: @"generation"] unsignedIntValue] != _generation)
    {
      return;
    }
  [self takeActivityEvent: GWRewindListEnded];
  ASSIGN(_snapshots, [result objectForKey: @"snapshots"]);
  [_snapshotTable reloadData];
  if ([_snapshots count] > 0)
    {
      [_snapshotTable selectRow: 0 byExtendingSelection: NO];
    }
  /* While a restore runs, "Restoring..." stays until it ends. */
  if (GWRewindActivityShownInStatus(_activity) != GWRewindRestoring)
    {
      [_statusField setStringValue:
                      ([_snapshots count] > 0)
                        ? @""
                        : NSLocalizedString(@"No snapshot has this folder in it yet.", @"")];
    }
  [self loadItems];
}

- (void)showForFolder:(NSString *)folder
{
  if (_panel == nil)
    {
      [self buildPanel];
    }
  ASSIGN(_folder, folder);
  DESTROY(_snapshots);
  DESTROY(_items);
  _generation++;
  [_snapshotTable reloadData];
  [_itemTable reloadData];
  [_titleField setStringValue: [NSString stringWithFormat:
                                           NSLocalizedString(@"Past versions of %@", @""),
                                         [[NSFileManager defaultManager]
                                           displayNameAtPath: folder]]];
  [_scheduleButton setHidden: [GWRewindPanel isScheduleAvailable] == NO];
  [self takeActivityEvent: GWRewindListStarted];
  if (GWRewindActivityShownInStatus(_activity) == GWRewindListing)
    {
      [_statusField setStringValue: NSLocalizedString(@"Looking for snapshots...", @"")];
    }
  [self updateButtons];
  [_panel makeKeyAndOrderFront: self];

  [NSThread detachNewThreadSelector: @selector(listSnapshotsInBackground:)
                           toTarget: self
                         withObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                                     folder, @"folder",
                                                     [NSNumber numberWithUnsignedInt:
                                                                 _generation],
                                                     @"generation", nil]];
}

- (void)showSchedule
{
  if (_panel == nil || [_panel isVisible] == NO)
    {
      [self showForFolder: NSHomeDirectory()];
    }
  [self schedule: nil];
}

- (void)schedule:(id)sender
{
  if ([_panel attachedSheet] != nil)
    {
      return;
    }
  if (_scheduleSheet == nil)
    {
      _scheduleSheet = [GWRewindScheduleSheet new];
    }
  [_scheduleSheet beginForHome: NSHomeDirectory() onWindow: _panel];
}

- (void)showSnapshot:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];

  if (snapshot != nil)
    {
      [[Workspace gworkspace] newViewerAtPath: [snapshot folderPath]];
    }
}

/* Runs on its own thread: a folder can take long to copy. */
- (void)restoreInBackground:(NSDictionary *)request
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *folder = [request objectForKey: @"folder"];
  NSEnumerator *e = [[request objectForKey: @"items"] objectEnumerator];
  NSMutableArray *restored = [NSMutableArray array];
  NSString *message = nil;
  NSString *item;

  while ((item = [e nextObject]) != nil)
    {
      NSError *error = nil;
      NSString *path = GWRewindRestoreItem(item, folder, &error);

      if (path == nil)
        {
          message = [error localizedDescription];
          break;
        }
      [restored addObject: path];
    }
  [self performSelectorOnMainThread: @selector(restoreEnded:)
                         withObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                                     restored, @"restored",
                                                     message, @"error", nil]
                      waitUntilDone: NO];
  [arp release];
}

- (void)restoreEnded:(NSDictionary *)result
{
  NSArray *restored = [result objectForKey: @"restored"];
  NSString *message = [result objectForKey: @"error"];

  [self takeActivityEvent: GWRewindRestoreEnded];
  [self updateButtons];
  if (GWRewindActivityShownInStatus(_activity) == GWRewindListing)
    {
      [_statusField setStringValue: NSLocalizedString(@"Looking for snapshots...", @"")];
    }
  else
    {
      [_statusField setStringValue: [NSString stringWithFormat:
                                                NSLocalizedString(@"%lu items restored.", @""),
                                              (unsigned long)[restored count]]];
    }
  if (message != nil)
    {
      NSRunAlertPanel(NSLocalizedString(@"Rewind", @""), @"%@", NSLocalizedString(@"OK", @""),
                      nil, nil, message);
    }
}

- (void)restore:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  NSIndexSet *rows = [_itemTable selectedRowIndexes];
  NSMutableArray *items = [NSMutableArray array];
  NSUInteger row;

  if (snapshot == nil || (_activity & GWRewindRestoring) != 0)
    {
      return;
    }
  for (row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex: row])
    {
      [items addObject: [[snapshot folderPath]
                          stringByAppendingPathComponent: [_items objectAtIndex: row]]];
    }
  if ([items count] == 0)
    {
      return;
    }
  [self takeActivityEvent: GWRewindRestoreStarted];
  [_statusField setStringValue: NSLocalizedString(@"Restoring...", @"")];
  [self updateButtons];
  [NSThread detachNewThreadSelector: @selector(restoreInBackground:)
                           toTarget: self
                         withObject: [NSDictionary dictionaryWithObjectsAndKeys:
                                                     items, @"items", _folder, @"folder", nil]];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (table == _snapshotTable) ? [_snapshots count] : [_items count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  GWRewindSnapshot *snapshot;

  if (table == _itemTable)
    {
      return [_items objectAtIndex: row];
    }
  snapshot = [_snapshots objectAtIndex: row];
  /* Rewind's own snapshots by when they were taken; any other by its name,
   * which is all that says what it is. */
  return [snapshot isRewindSnapshot] ? [_dateFormatter stringFromDate: [snapshot date]]
                                     : [snapshot name];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  if ([notification object] == _snapshotTable)
    {
      [self loadItems];
    }
  else
    {
      [self updateButtons];
    }
}

@end
