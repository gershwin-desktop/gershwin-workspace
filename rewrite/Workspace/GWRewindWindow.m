/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRewindWindow.h"
#import "GWAppDelegate.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"
#import "GWRecentFolders.h"
#import "GWRewindRules.h"
#import <GWCore/GWCore.h>

/* S-VIEW-359 */
static const CGFloat SheetWidth = 460;
static const CGFloat LabelWidth = 120;
static const CGFloat PopUpWidth = 180;
static const CGFloat TimeFieldWidth = 60;
static const CGFloat RowHeight = 24;
static const CGFloat RowGap = 8;

static NSString *const FrameName = @"GWRewindWindow";

static NSButton *MakeButton(NSString *title, CGFloat width, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, width, GWPanelButtonHeight)];
  [button setTitle:title];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:target];
  [button setAction:action];
  return button;
}

static NSTextField *MakeLabel(NSRect frame, NSString *text)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  return label;
}

static NSTableView *MakeList(NSRect frame, NSString *heading, id owner, NSScrollView **scrollView)
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  NSTableView *table = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:heading];
  [[column headerCell] setStringValue:GWLocalizedKey(heading)];
  [column setEditable:NO];
  [column setWidth:NSWidth(frame) - 24];
  [table addTableColumn:column];
  [table setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
  [table setDataSource:owner];
  [table setDelegate:owner];
  [scroll setDocumentView:table];
  *scrollView = scroll;
  return table;
}

static void RunRewindAlert(NSString *text)
{
  NSRunAlertPanel(GWLocalized(@"Rewind", @"window and alert title"), @"%@",
                  GWLocalized(@"OK", @"button"), nil, nil, text);
}

/* The Go menu's delegate: Recent Folders first, then the Rewind items. */
@interface GWRewindGoMenu : NSObject
@property (nonatomic, copy) NSString * (^frontFolder)(void);
@property (nonatomic, strong) NSArray *added;
@end

/* Looking for snapshots walks the folder's parents; menus ask on every
 * event, so the answers are kept until the Go menu is opened again. */
static NSString *AskedFolder;
static BOOL FolderAvailable, ScheduleAsked, ScheduleAvailable;

@implementation GWRewindGoMenu

- (void)menuNeedsUpdate:(NSMenu *)goMenu
{
  [[GWRecentFolders sharedRecentFolders] menuNeedsUpdate:goMenu];
  for (NSMenuItem *item in _added) {
    [goMenu removeItem:item];
  }
  /* Neither item is there where there are no snapshots, so the Go menu is
   * unchanged on such systems (S-VIEW-352). */
  AskedFolder = nil;
  ScheduleAsked = NO;
  BOOL rewind = [GWRewindWindow isAvailableForFolder:_frontFolder()];
  BOOL schedule = [GWRewindWindow isScheduleAvailable];
  NSMutableArray *added = [NSMutableArray array];
  if (rewind || schedule) {
    [added addObject:[NSMenuItem separatorItem]];
  }
  if (rewind) {
    [added addObject:[[NSMenuItem alloc] initWithTitle:GWLocalized(@"Rewind...", @"Go menu item")
                                                action:@selector(rewind:)
                                         keyEquivalent:@""]];
  }
  if (schedule) {
    [added addObject:[[NSMenuItem alloc]
                         initWithTitle:GWLocalized(@"Rewind Schedule...", @"Go menu item")
                                action:@selector(showRewindSchedule:)
                         keyEquivalent:@""]];
  }
  for (NSMenuItem *item in added) {
    [goMenu addItem:item];
  }
  _added = added;
}

@end

/* The schedule sheet's controls, by row. */
@interface GWRewindScheduleSheet : NSObject {
@public
  NSPanel *_panel;
  NSButton *_enabled;
  NSPopUpButton *_frequency;
  NSTextField *_time;
  NSPopUpButton *_keep;
  NSButton *_thin;
  NSButton *_before;
  NSButton *_low;
  NSTextField *_status;
  NSButton *_snapshotNow;
  GWRewindSchedule *_schedule;
}
@end

@implementation GWRewindScheduleSheet
@end

@interface GWRewindWindow () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation GWRewindWindow {
  NSPanel *_panel;
  NSTextField *_title;
  NSTableView *_snapshotList;
  NSTableView *_itemList;
  NSButton *_scheduleButton;
  NSProgressIndicator *_spinner;
  NSTextField *_status;
  NSButton *_showButton;
  NSButton *_restoreButton;
  NSString *_folder;
  NSArray *_snapshots;
  NSArray *_itemNames;
  /* Request numbers: a result for a folder or snapshot the window has
   * left is dropped (S-VIEW-357). */
  GWRewindRequests *_listingRequests;
  GWRewindRequests *_itemsRequests;
  GWRewindActivity *_activity;
  GWRewindScheduleSheet *_sheet;
}

static GWRewindGoMenu *GoMenuDelegate;

+ (void)attachToGoMenu:(NSMenu *)goMenu frontFolder:(NSString * (^)(void))frontFolder
{
  GoMenuDelegate = [[GWRewindGoMenu alloc] init];
  GoMenuDelegate.frontFolder = frontFolder;
  /* GNUstep marks every NSMenuDelegate method required; only
   * menuNeedsUpdate: is asked for. */
  [goMenu setDelegate:(id<NSMenuDelegate>)GoMenuDelegate];
}

+ (BOOL)isAvailableForFolder:(NSString *)folder
{
  if (folder == nil) {
    return NO;
  }
  if (![folder isEqualToString:AskedFolder]) {
    /* Asked off the main thread, for a folder on a volume that does not
     * answer; until it does, the answer is not kept. */
    id answer =
        GWAskWithin([@"rewind:" stringByAppendingString:folder], GWAskLimit, [NSNull null], ^id {
          return @(GWRewindSnapshotRoot(folder) != nil);
        });
    if (answer == [NSNull null]) {
      return NO;
    }
    AskedFolder = [folder copy];
    FolderAvailable = [answer boolValue];
  }
  return FolderAvailable;
}

+ (BOOL)isScheduleAvailable
{
  if (!ScheduleAsked) {
    ScheduleAsked = YES;
    ScheduleAvailable = [GWRewindSchedule isAvailableForHome:NSHomeDirectory()
                                                     jobPath:GWRewindJobPath];
  }
  return ScheduleAvailable;
}

+ (GWRewindWindow *)sharedWindow
{
  static GWRewindWindow *shared;
  if (shared == nil) {
    shared = [[GWRewindWindow alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _activity = [[GWRewindActivity alloc] init];
    _listingRequests = [[GWRewindRequests alloc] init];
    _itemsRequests = [[GWRewindRequests alloc] init];
    _snapshots = @[];
    _itemNames = @[];
    [self buildPanel];
  }
  return self;
}

#pragma mark - The window

- (void)buildPanel
{
  NSSize size = GWRewindContentSize();
  GWRewindFrames frames = GWRewindLayoutFrames(size);
  _panel = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  [_panel setTitle:GWLocalized(@"Rewind", @"window and alert title")];
  [_panel setReleasedWhenClosed:NO];
  [_panel setHidesOnDeactivate:NO];
  [_panel setFloatingPanel:NO];
  [_panel setContentMinSize:GWRewindMinimumContentSize()];
  NSView *content = [_panel contentView];

  _title = MakeLabel(frames.title, @"");
  [_title setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
  [content addSubview:_title];

  NSScrollView *scroll = nil;
  _snapshotList = MakeList(frames.snapshots, GWLocalizedNoop(@"Snapshot", @"Rewind column title"),
                           self, &scroll);
  [scroll setAutoresizingMask:NSViewHeightSizable];
  [content addSubview:scroll];
  _itemList =
      MakeList(frames.items, GWLocalizedNoop(@"Name", @"Rewind column title"), self, &scroll);
  [_itemList setAllowsMultipleSelection:YES];
  [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [content addSubview:scroll];

  _scheduleButton = MakeButton(GWLocalized(@"Schedule...", @"button"), NSWidth(frames.schedule),
                               self, @selector(showScheduleSheet:));
  [_scheduleButton setFrameOrigin:frames.schedule.origin];
  [content addSubview:_scheduleButton];
  _restoreButton = MakeButton(GWLocalized(@"Restore", @"button"), NSWidth(frames.restore), self,
                              @selector(restore:));
  [_restoreButton setKeyEquivalent:@"\r"];
  [_restoreButton setFrameOrigin:frames.restore.origin];
  [_restoreButton setAutoresizingMask:NSViewMinXMargin];
  [content addSubview:_restoreButton];
  _showButton = MakeButton(GWLocalized(@"Show Snapshot", @"button"), NSWidth(frames.show), self,
                           @selector(showSnapshot:));
  [_showButton setFrameOrigin:frames.show.origin];
  [_showButton setAutoresizingMask:NSViewMinXMargin];
  [content addSubview:_showButton];

  _spinner = [[NSProgressIndicator alloc] initWithFrame:frames.spinner];
  [_spinner setStyle:NSProgressIndicatorSpinningStyle];
  [_spinner setDisplayedWhenStopped:NO];
  [content addSubview:_spinner];
  _status = MakeLabel(frames.status, @"");
  [_status setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
  [_status setAutoresizingMask:NSViewWidthSizable];
  [content addSubview:_status];

  if (![_panel setFrameUsingName:FrameName]) {
    [_panel center];
  }
  [_panel setFrameAutosaveName:FrameName];
}

- (void)showFolder:(NSString *)folder
{
  _folder = [folder copy];
  _snapshots = @[];
  _itemNames = @[];
  [_itemsRequests begin];
  [_title setStringValue:[NSString stringWithFormat:GWLocalized(@"Past versions of %@",
                                                                @"Rewind: folder"),
                                                    [[NSFileManager defaultManager]
                                                        displayNameAtPath:folder]]];
  [_scheduleButton setHidden:![GWRewindWindow isScheduleAvailable]];
  [_snapshotList reloadData];
  [_itemList reloadData];
  [_activity listingStarted];
  NSUInteger request = [_listingRequests begin];
  [NSThread detachNewThreadSelector:@selector(listSnapshots:)
                           toTarget:self
                         withObject:@[ @(request), folder ]];
  [self updateControls];
  [_panel makeKeyAndOrderFront:nil];
}

- (void)showSchedule
{
  if (![_panel isVisible]) {
    [self showFolder:NSHomeDirectory()];
  }
  [self showScheduleSheet:nil];
}

- (void)updateControls
{
  BOOL snapshot = [_snapshotList selectedRow] >= 0;
  [_showButton setEnabled:snapshot];
  [_restoreButton
      setEnabled:snapshot && [_itemList numberOfSelectedRows] > 0 && !_activity.restoring];
  [_status setStringValue:_activity.status];
  if (_activity.busy) {
    [_spinner setHidden:NO];
    [_spinner startAnimation:nil];
  }
  else {
    [_spinner stopAnimation:nil];
    [_spinner setHidden:YES];
  }
}

- (GWRewindSnapshot *)selectedSnapshot
{
  NSInteger row = [_snapshotList selectedRow];
  return row >= 0 && row < (NSInteger)[_snapshots count] ? [_snapshots objectAtIndex:row] : nil;
}

#pragma mark - Background work (S-VIEW-357)

/* Looking into a snapshot can make the system mount it, which takes a
 * while with hundreds of them, so it never happens on the main thread. */
- (void)listSnapshots:(NSArray *)job
{
  @autoreleasepool {
    NSArray *found = GWRewindSnapshotsOfFolder([job objectAtIndex:1]);
    [self performSelectorOnMainThread:@selector(snapshotsListed:)
                           withObject:@[ [job objectAtIndex:0], found ]
                        waitUntilDone:NO];
  }
}

- (void)snapshotsListed:(NSArray *)result
{
  if (![_listingRequests isCurrent:[[result objectAtIndex:0] unsignedIntegerValue]]) {
    return;
  }
  _snapshots = [result objectAtIndex:1];
  [_activity listingEndedWithCount:[_snapshots count]];
  [_snapshotList reloadData];
  if ([_snapshots count] > 0) {
    [_snapshotList selectRow:0 byExtendingSelection:NO];
    [self snapshotSelectionChanged];
  }
  [self updateControls];
}

- (void)snapshotSelectionChanged
{
  _itemNames = @[];
  [_itemList deselectAll:nil];
  [_itemList reloadData];
  NSUInteger request = [_itemsRequests begin];
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  if (snapshot != nil) {
    [NSThread detachNewThreadSelector:@selector(listItems:)
                             toTarget:self
                           withObject:@[ @(request), snapshot.folderPath ]];
  }
  [self updateControls];
}

- (void)listItems:(NSArray *)job
{
  @autoreleasepool {
    NSArray *names = GWRewindItemNames([job objectAtIndex:1]);
    [self performSelectorOnMainThread:@selector(itemsListed:)
                           withObject:@[ [job objectAtIndex:0], names ]
                        waitUntilDone:NO];
  }
}

- (void)itemsListed:(NSArray *)result
{
  if (![_itemsRequests isCurrent:[[result objectAtIndex:0] unsignedIntegerValue]]) {
    return;
  }
  _itemNames = [result objectAtIndex:1];
  [_itemList reloadData];
  [self updateControls];
}

- (void)restoreItems:(NSArray *)job
{
  @autoreleasepool {
    NSString *snapshotFolder = [job objectAtIndex:0];
    NSString *folder = [job objectAtIndex:1];
    NSUInteger restored = 0;
    NSString *error = nil;
    for (NSString *name in [job objectAtIndex:2]) {
      if (GWRewindRestoreItem(name, snapshotFolder, folder, &error) == nil) {
        break;
      }
      restored++;
    }
    [self performSelectorOnMainThread:@selector(restoreEnded:)
                           withObject:@[ @(restored), error ?: [NSNull null] ]
                        waitUntilDone:NO];
  }
}

- (void)restoreEnded:(NSArray *)result
{
  [_activity restoreEndedWithCount:[[result objectAtIndex:0] unsignedIntegerValue]];
  [self updateControls];
  id error = [result objectAtIndex:1];
  if (error != [NSNull null]) {
    RunRewindAlert(error);
  }
}

#pragma mark - Actions

- (void)showSnapshot:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  if (snapshot != nil) {
    [(GWAppDelegate *)[NSApp delegate] openFolderAtPath:snapshot.folderPath newBrowser:NO];
  }
}

- (void)restore:(id)sender
{
  GWRewindSnapshot *snapshot = [self selectedSnapshot];
  NSIndexSet *rows = [_itemList selectedRowIndexes];
  if (snapshot == nil || [rows count] == 0 || _activity.restoring) {
    return;
  }
  NSMutableArray *names = [NSMutableArray array];
  for (NSUInteger row = [rows firstIndex]; row != NSNotFound;
       row = [rows indexGreaterThanIndex:row]) {
    if (row < [_itemNames count]) {
      [names addObject:[_itemNames objectAtIndex:row]];
    }
  }
  [_activity restoreStarted];
  [self updateControls];
  [NSThread detachNewThreadSelector:@selector(restoreItems:)
                           toTarget:self
                         withObject:@[ snapshot.folderPath, _folder, names ]];
}

#pragma mark - Lists

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[table == _snapshotList ? _snapshots : _itemNames count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  if (table == _snapshotList) {
    return [[_snapshots objectAtIndex:row] title];
  }
  return [_itemNames objectAtIndex:row];
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
  if ([note object] == _snapshotList) {
    [self snapshotSelectionChanged];
  }
  else {
    [self updateControls];
  }
}

#pragma mark - Schedule sheet (S-VIEW-359 to S-VIEW-362)

- (NSButton *)addCheckBox:(NSString *)title to:(NSView *)view y:(CGFloat)y
{
  NSButton *box = [[NSButton alloc]
      initWithFrame:NSMakeRect(GWPanelMargin, y, SheetWidth - 2 * GWPanelMargin, RowHeight)];
  [box setButtonType:NSSwitchButton];
  [box setTitle:title];
  [view addSubview:box];
  return box;
}

- (void)addLabel:(NSString *)title to:(NSView *)view y:(CGFloat)y
{
  NSTextField *label =
      MakeLabel(NSMakeRect(GWPanelMargin, y + 3, LabelWidth, RowHeight - 6), title);
  [label setAlignment:NSRightTextAlignment];
  [view addSubview:label];
}

- (NSPopUpButton *)addPopUp:(NSArray *)titles to:(NSView *)view y:(CGFloat)y
{
  NSPopUpButton *popUp = [[NSPopUpButton alloc]
      initWithFrame:NSMakeRect(GWPanelMargin + LabelWidth + 8, y, PopUpWidth, RowHeight)
          pullsDown:NO];
  [popUp addItemsWithTitles:titles];
  [popUp setTarget:self];
  [popUp setAction:@selector(scheduleControlChanged:)];
  [view addSubview:popUp];
  return popUp;
}

- (GWRewindScheduleSheet *)makeSheet
{
  GWRewindScheduleSheet *sheet = [[GWRewindScheduleSheet alloc] init];
  CGFloat statusHeight = 2 * ceil([NSFont smallSystemFontSize] * 1.3);
  CGFloat height = GWPanelMargin + 7 * (RowHeight + RowGap) + statusHeight + GWPanelGap +
                   GWPanelButtonHeight + GWPanelMargin;
  sheet->_panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, SheetWidth, height)
                                             styleMask:NSTitledWindowMask
                                               backing:NSBackingStoreBuffered
                                                 defer:YES];
  [sheet->_panel setTitle:GWLocalized(@"Rewind Schedule", @"window title")];
  [sheet->_panel setReleasedWhenClosed:NO];
  NSView *view = [sheet->_panel contentView];
  CGFloat y = height - GWPanelMargin - RowHeight;
  sheet->_enabled = [self addCheckBox:GWLocalized(@"Take snapshots of my home folder", @"checkbox")
                                   to:view
                                    y:y];
  [sheet->_enabled setTarget:self];
  [sheet->_enabled setAction:@selector(scheduleControlChanged:)];
  y -= RowHeight + RowGap;
  [self addLabel:GWLocalized(@"Take one:", @"label") to:view y:y];
  sheet->_frequency = [self addPopUp:@[
    GWLocalized(@"Every 15 Minutes", @"Rewind schedule"),
    GWLocalized(@"Every Hour", @"Rewind schedule"), GWLocalized(@"Every Day", @"Rewind schedule"),
    GWLocalized(@"Every Week", @"Rewind schedule")
  ]
                                  to:view
                                   y:y];
  y -= RowHeight + RowGap;
  [self addLabel:GWLocalized(@"At:", @"label") to:view y:y];
  sheet->_time =
      [[NSTextField alloc] initWithFrame:NSMakeRect(GWPanelMargin + LabelWidth + 8, y + 1,
                                                    TimeFieldWidth, RowHeight - 2)];
  [sheet->_time setToolTip:GWLocalized(@"The time of day, as HH:MM", @"tooltip")];
  [view addSubview:sheet->_time];
  y -= RowHeight + RowGap;
  [self addLabel:GWLocalized(@"Keep them for:", @"label") to:view y:y];
  sheet->_keep = [self addPopUp:@[
    GWLocalized(@"1 Week", @"Rewind: keep snapshots for"),
    GWLocalized(@"2 Weeks", @"Rewind: keep snapshots for"),
    GWLocalized(@"30 Days", @"Rewind: keep snapshots for"),
    GWLocalized(@"90 Days", @"Rewind: keep snapshots for")
  ]
                             to:view
                              y:y];
  y -= RowHeight + RowGap;
  sheet->_thin =
      [self addCheckBox:GWLocalized(@"After two days, keep one snapshot a day", @"checkbox")
                     to:view
                      y:y];
  y -= RowHeight + RowGap;
  sheet->_before =
      [self addCheckBox:GWLocalized(@"Take a snapshot before each system update", @"checkbox")
                     to:view
                      y:y];
  y -= RowHeight + RowGap;
  sheet->_low =
      [self addCheckBox:GWLocalized(@"Remove the oldest when the disk is almost full", @"checkbox")
                     to:view
                      y:y];
  y -= statusHeight + RowGap;
  sheet->_status =
      MakeLabel(NSMakeRect(GWPanelMargin, y, SheetWidth - 2 * GWPanelMargin, statusHeight), @"");
  [sheet->_status setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
  [view addSubview:sheet->_status];

  sheet->_snapshotNow = MakeButton(GWLocalized(@"Snapshot Now", @"button"),
                                   GWPanelMinimumButtonWidth + 20, self, @selector(snapshotNow:));
  [sheet->_snapshotNow setFrameOrigin:NSMakePoint(GWPanelMargin, GWPanelMargin)];
  [view addSubview:sheet->_snapshotNow];
  NSButton *save = MakeButton(GWLocalized(@"Save", @"button"), GWPanelMinimumButtonWidth, self,
                              @selector(saveSchedule:));
  [save setKeyEquivalent:@"\r"];
  [save setFrameOrigin:NSMakePoint(SheetWidth - GWPanelMargin - GWPanelMinimumButtonWidth,
                                   GWPanelMargin)];
  [view addSubview:save];
  NSButton *cancel = MakeButton(GWLocalized(@"Cancel", @"button"), GWPanelMinimumButtonWidth, self,
                                @selector(cancelSchedule:));
  [cancel setKeyEquivalent:@"\e"];
  [cancel setFrameOrigin:NSMakePoint(NSMinX([save frame]) - GWPanelGap - GWPanelMinimumButtonWidth,
                                     GWPanelMargin)];
  [view addSubview:cancel];
  return sheet;
}

- (void)showScheduleSheet:(id)sender
{
  if ([_panel attachedSheet] != nil) {
    return;
  }
  if (_sheet == nil) {
    _sheet = [self makeSheet];
  }
  GWRewindSchedule *schedule = [[GWRewindSchedule alloc] initWithHome:NSHomeDirectory()];
  _sheet->_schedule = schedule;
  [_sheet->_enabled setState:schedule.enabled];
  [_sheet->_frequency
      selectItemAtIndex:(NSInteger)
                            [[GWRewindSchedule frequencies] indexOfObject:schedule.frequency]];
  [_sheet->_time setStringValue:schedule.time];
  [_sheet->_keep
      selectItemAtIndex:(NSInteger)
                            [[GWRewindSchedule keepChoices] indexOfObject:@(schedule.keepDays)]];
  [_sheet->_thin setState:schedule.thin];
  [_sheet->_before setState:schedule.beforeUpdate];
  [_sheet->_low setState:schedule.removeWhenLow];
  [_sheet->_status setStringValue:[GWRewindSchedule textForStatus:[schedule status]]];
  [self scheduleControlChanged:nil];
  [NSApp beginSheet:_sheet->_panel
      modalForWindow:_panel
       modalDelegate:nil
      didEndSelector:NULL
         contextInfo:NULL];
}

/* Nothing but Save and Cancel means anything while snapshots are off;
 * the time only matters for daily and weekly ones. */
- (void)scheduleControlChanged:(id)sender
{
  BOOL on = [_sheet->_enabled state] == NSOnState;
  for (NSControl *control in @[
         _sheet->_frequency, _sheet->_keep, _sheet->_thin, _sheet->_before, _sheet->_low,
         _sheet->_snapshotNow
       ]) {
    [control setEnabled:on];
  }
  [_sheet->_time setEnabled:on && [_sheet->_frequency indexOfSelectedItem] >= 2];
}

- (void)endScheduleSheet
{
  [NSApp endSheet:_sheet->_panel];
  [_sheet->_panel orderOut:nil];
}

- (void)saveSchedule:(id)sender
{
  GWRewindSchedule *schedule = _sheet->_schedule;
  schedule.enabled = [_sheet->_enabled state] == NSOnState;
  schedule.frequency = [[GWRewindSchedule frequencies]
      objectAtIndex:(NSUInteger)[_sheet->_frequency indexOfSelectedItem]];
  schedule.time = [[_sheet->_time stringValue]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  schedule.keepDays = [[[GWRewindSchedule keepChoices]
      objectAtIndex:(NSUInteger)[_sheet->_keep indexOfSelectedItem]] integerValue];
  schedule.thin = [_sheet->_thin state] == NSOnState;
  schedule.beforeUpdate = [_sheet->_before state] == NSOnState;
  schedule.removeWhenLow = [_sheet->_low state] == NSOnState;
  NSString *error = nil;
  /* A refused value keeps the sheet up so it can be corrected. */
  if (![schedule writeWithError:&error]) {
    RunRewindAlert(error);
    return;
  }
  [self endScheduleSheet];
}

- (void)cancelSchedule:(id)sender
{
  [self endScheduleSheet];
}

- (void)snapshotNow:(id)sender
{
  NSString *error = nil;
  if (![_sheet->_schedule requestSnapshotNowWithError:&error]) {
    RunRewindAlert(error);
    return;
  }
  [_sheet->_status
      setStringValue:GWLocalized(@"A snapshot will be taken within a minute.", @"status")];
}

@end
