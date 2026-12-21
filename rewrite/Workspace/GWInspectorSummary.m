/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorSummary.h"
#import "GWInspectorViews.h"
#import "GWOperations.h"
#import "GWOperationsQuestion.h"
#import <GWCore/GWCore.h>

static const CGFloat WindowWidth = 300;
static const CGFloat Margin = 12;

@implementation GWInspectorSummary {
  NSArray *_paths;
  NSArray *_infos; /* nil until the items have been read */
  GWSizeCounter *_counter;
  NSUInteger _generation; /* of the selection shown; a stale reader is ignored */
}

+ (instancetype)sharedSummary
{
  static GWInspectorSummary *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  NSPanel *panel = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, WindowWidth, 200)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  self = [super initWithWindow:panel];
  if (self != nil) {
    [panel setHidesOnDeactivate:NO];
    [panel setFloatingPanel:NO];
    [panel setReleasedWhenClosed:NO];
    [panel setTitle:@"Summary Info"];
    [panel setDelegate:self];
    [panel
        setContentView:[[GWInspectorFlippedView alloc] initWithFrame:[[panel contentView] frame]]];
  }
  return self;
}

- (void)showPaths:(NSArray *)paths
{
  [_counter cancel];
  _paths = [paths copy];
  /* Reading every item (a stat, attributes and ownership each) on the main
   * thread held the panel back for seconds with thousands of items.  The
   * panel comes up at once, the kinds, label and lock rows read
   * "Calculating..." like the totals, and they fill in when the reader
   * thread is done. */
  _infos = nil;
  _generation++;
  [NSThread detachNewThreadSelector:@selector(readInfos:)
                           toTarget:self
                         withObject:@{ @"paths" : _paths, @"generation" : @(_generation) }];
  _counter = [[GWSizeCounter alloc] initWithPaths:paths];
  __weak GWInspectorSummary *weakSelf = self;
  [_counter startWithHandler:^(GWSizeCounter *counter) {
    [weakSelf render];
  }];
  [self render];
  NSWindow *window = [self window];
  [window center];
  /* Nothing focused when it comes up (S-INSP-401). */
  [window setInitialFirstResponder:[window contentView]];
  [window makeKeyAndOrderFront:nil];
  [window makeFirstResponder:[window contentView]];
}

/* On the reader thread: plain reads, no view is touched. */
- (void)readInfos:(NSDictionary *)job
{
  @autoreleasepool {
    NSMutableArray *infos = [NSMutableArray array];
    for (NSString *path in [job objectForKey:@"paths"]) {
      GWItemInfo *info = [GWItemInfo infoForPath:path];
      if (info != nil) {
        [infos addObject:info];
      }
    }
    [self performSelectorOnMainThread:@selector(infosRead:)
                           withObject:@{
                             @"infos" : infos,
                             @"generation" : [job objectForKey:@"generation"]
                           }
                        waitUntilDone:NO];
  }
}

- (void)infosRead:(NSDictionary *)result
{
  /* A newer selection, or a closed panel, has made this one stale. */
  if ([[result objectForKey:@"generation"] unsignedIntegerValue] != _generation) {
    return;
  }
  _infos = [result objectForKey:@"infos"];
  [self render];
}

/* The label all items share, -1 when they differ. */
- (NSInteger)commonLabel
{
  NSInteger label = -2;
  for (GWItemInfo *info in _infos) {
    if (label == -2) {
      label = info.label;
    }
    else if (label != info.label) {
      return -1;
    }
  }
  return label < 0 ? GWLabelNone : label;
}

- (NSArray *)kindLines
{
  NSCountedSet *kinds = [[NSCountedSet alloc] init];
  for (GWItemInfo *info in _infos) {
    [kinds addObject:info.kindDescription ?: @""];
  }
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *kind in [[kinds allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
    [lines addObject:[NSString stringWithFormat:@"%@ (%lu)", kind,
                                                (unsigned long)[kinds countForObject:kind]]];
  }
  return lines;
}

- (NSString *)lockText
{
  NSUInteger supported = 0;
  NSUInteger locked = 0;
  for (GWItemInfo *info in _infos) {
    supported += info.lockingSupported ? 1 : 0;
    locked += info.locked ? 1 : 0;
  }
  if (supported == 0) {
    return nil;
  }
  return locked == 0 ? @"No" : (locked == [_infos count] ? @"Yes" : @"Mixed");
}

- (void)render
{
  BOOL read = _infos != nil;
  BOOL totals = _counter.finished;
  BOOL counted = totals && read; /* what the label needs */
  NSView *content = [[self window] contentView];
  [content setSubviews:@[]];
  NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(Margin, 12, 32, 32)];
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  /* Where the system has no picture for many items, the first one's. */
  [icon setImage:[workspace iconForFiles:_paths] ?: [workspace iconForFile:[_paths firstObject]]];
  [content addSubview:icon];
  NSTextField *count = GWInspectorLabel([NSFont boldSystemFontOfSize:12], NSLeftTextAlignment);
  [count setStringValue:[NSString stringWithFormat:@"%lu items", (unsigned long)[_paths count]]];
  [count setFrame:NSMakeRect(Margin + 40, 20, WindowWidth - 2 * Margin - 40, 17)];
  [content addSubview:count];

  NSMutableArray *rows = [NSMutableArray array];
  [rows addObject:@[
    @"Items:", totals ? GWGroupedNumber([_paths count] + _counter.items) : @"Calculating..."
  ]];
  [rows addObject:@[
    @"Size:", totals ? GWSizeOnDiskText(_counter.bytesOnDisk, _counter.bytes) : @"Calculating..."
  ]];
  NSArray *kinds = read ? [self kindLines] : @[ @"Calculating..." ];
  for (NSUInteger i = 0; i < [kinds count]; i++) {
    [rows addObject:@[ i == 0 ? @"Kinds:" : @"", [kinds objectAtIndex:i] ]];
  }
  CGFloat y = GWInspectorAddRows(content, rows, 56) + 4;
  NSPopUpButton *label;
  if (counted) {
    label = GWInspectorLabelPopUp([self commonLabel]);
  }
  else {
    /* Disabled until the walk is done (S-INSP-401). */
    label = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 22) pullsDown:NO];
    [label addItemWithTitle:@"Calculating..."];
  }
  [label setEnabled:counted];
  [label setTarget:self];
  [label setAction:@selector(chooseLabel:)];
  y = GWInspectorAddControlRow(content, @"Label:", label, y);
  NSString *locked = read ? [self lockText] : nil;
  if (locked != nil) {
    y = GWInspectorAddRows(content, @[ @[ @"Locked:", locked ] ], y);
  }
  y += 10;
  NSWindow *window = [self window];
  NSRect frame = [window frame];
  NSRect next = [window frameRectForContentRect:NSMakeRect(0, 0, WindowWidth, y)];
  next.origin = NSMakePoint(NSMinX(frame), NSMaxY(frame) - NSHeight(next));
  [window setFrame:next display:[window isVisible]];
}

/* The labels are written, then the items read again. */
- (void)chooseLabel:(NSPopUpButton *)sender
{
  NSInteger tag = [[sender selectedItem] tag];
  if (tag < 0) {
    return;
  }
  [self labelItems:(GWLabel)tag];
  NSMutableArray *infos = [NSMutableArray array];
  for (NSString *path in _paths) {
    GWItemInfo *info = [GWItemInfo infoForPath:path];
    if (info != nil) {
      [infos addObject:info];
    }
  }
  _infos = infos;
  [self render];
}

/* One writer for every item; failures are counted into one alert
 * (S-INSP-402). */
- (void)labelItems:(GWLabel)label
{
  NSUInteger failed = 0;
  for (NSString *path in _paths) {
    BOOL done = [GWItemInfo performUnlocked:path
                                      block:^BOOL {
                                        return [GWOperations setLabel:label ofPath:path];
                                      }];
    failed += done ? 0 : 1;
  }
  if (failed > 0) {
    [GWOperationsQuestion
        tellTitle:@"Summary Info"
             text:[NSString stringWithFormat:@"The label could not be set on %lu items.",
                                             (unsigned long)failed]];
  }
}

- (void)windowWillClose:(NSNotification *)note
{
  _generation++;
  [_counter cancel];
}

- (void)closeViewerWindow:(id)sender
{
  [[self window] performClose:sender];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  return [self respondsToSelector:[item action]];
}

@end
