/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorSummary.h"
#import "GWInspectorViews.h"
#import "GWLocalization.h"
#import "GWOperations.h"
#import "GWOperationsQuestion.h"
#import <GWCore/GWCore.h>

static const CGFloat WindowWidth = 360;
static const CGFloat Margin = 12;
static const CGFloat RowGap = 6;

NSImage *GWSummaryPicture(NSArray *paths)
{
  /* Several items wear the theme's stack of documents, as in the old
   * application; the toolkit has no picture of its own for many files. */
  if ([paths count] > 1) {
    return [NSImage imageNamed:NSImageNameMultipleDocuments];
  }
  return [[NSWorkspace sharedWorkspace] iconForFile:[paths firstObject]];
}

@implementation GWInspectorSummary {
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
  NSPanel *panel = [[GWInspectorPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, WindowWidth, 200)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  self = [super initWithWindow:panel];
  if (self != nil) {
    [panel setHidesOnDeactivate:NO];
    [panel setFloatingPanel:NO];
    [panel setReleasedWhenClosed:NO];
    [panel setTitle:GWLocalized(@"Summary Info", @"window title")];
    [panel setDelegate:self];
    [panel
        setContentView:[[GWInspectorFlippedView alloc] initWithFrame:[[panel contentView] frame]]];
  }
  return self;
}

- (void)showPaths:(NSArray *)paths
{
  [self presentPaths:paths];
  NSWindow *window = [self window];
  [window center];
  [window makeKeyAndOrderFront:nil];
}

- (void)presentPaths:(NSArray *)paths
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
  /* Nothing focused when it comes up (S-INSP-401). */
  NSWindow *window = [self window];
  [window setInitialFirstResponder:[window contentView]];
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
    /* A link is counted as what it is, not as what it leads to. */
    [kinds addObject:info.isSymbolicLink ? GWLocalized(@"symbolic link", @"kind in Summary Info")
                                         : (info.kindDescription ?: @"")];
  }
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *kind in [[kinds allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
    [lines addObject:[NSString stringWithFormat:GWLocalized(@"%@: %lu", @"a kind and its count"),
                                                kind, (unsigned long)[kinds countForObject:kind]]];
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
  return locked == 0 ? GWLocalized(@"No", @"locked: none of the items")
                     : (locked == [_infos count]
                            ? GWLocalized(@"Yes", @"locked: all of the items")
                            : GWLocalized(@"Mixed", @"label of several items that differ"));
}

- (void)render
{
  BOOL read = _infos != nil;
  BOOL totals = _counter.finished;
  BOOL counted = totals && read; /* what the label needs */
  NSView *content = [[self window] contentView];
  [content setSubviews:@[]];
  NSImageView *icon = [[NSImageView alloc] initWithFrame:NSMakeRect(24, 14, 48, 48)];
  [icon setImage:GWSummaryPicture(_paths)];
  [content addSubview:icon];
  NSTextField *count = GWInspectorLabel([NSFont boldSystemFontOfSize:13], NSLeftTextAlignment);
  [count setStringValue:[NSString stringWithFormat:GWLocalized(@"%lu items", @"item count"),
                                                   (unsigned long)[_paths count]]];
  [count setFrame:NSMakeRect(84, 28, WindowWidth - 84 - Margin, 17)];
  [content addSubview:count];

  /* One row to a line of the window, a little apart (the items counted are
   * the ones selected, not what a folder holds). */
  NSString *calculating = GWCoreLocalizedString(GWInfoSizePendingText);
  NSString *itemsText = [NSString
      stringWithFormat:GWLocalized(@"%lu items", @"item count"), (unsigned long)[_paths count]];
  CGFloat y = GWInspectorAddRows(
                  content,
                  @[ @[ GWLocalizedNoop(@"Items:", @"caption in Summary Info"), itemsText ] ], 79) +
              RowGap;
  NSString *sizeText =
      totals ? GWSizeOnDiskText(_counter.bytesOnDisk, _counter.bytes) : calculating;
  y = GWInspectorAddRows(
          content, @[ @[ GWLocalizedNoop(@"Size:", @"caption in Summary Info"), sizeText ] ], y) +
      RowGap;
  NSArray *kinds = read ? [self kindLines] : @[ calculating ];
  y = GWInspectorAddRows(content, @[ @[
                           GWLocalizedNoop(@"Kinds:", @"caption in Summary Info"),
                           [kinds componentsJoinedByString:@"\n"]
                         ] ],
                         y) +
      RowGap;
  NSPopUpButton *label;
  if (counted) {
    label = GWInspectorLabelPopUp([self commonLabel]);
  }
  else {
    /* Disabled until the walk is done (S-INSP-401). */
    label = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 22) pullsDown:NO];
    [label addItemWithTitle:calculating];
  }
  [label setEnabled:counted];
  [label setTarget:self];
  [label setAction:@selector(chooseLabel:)];
  y = GWInspectorAddControlRow(content, GWLocalizedNoop(@"Label:", @"caption in Summary Info"),
                               label, y) +
      8;
  NSString *locked = read ? [self lockText] : nil;
  if (locked != nil) {
    y = GWInspectorAddRows(
        content, @[ @[ GWLocalizedNoop(@"Locked:", @"caption in Summary Info"), locked ] ], y);
  }
  y += 19;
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
        tellTitle:GWLocalized(@"Summary Info", @"window title")
             text:[NSString
                      stringWithFormat:GWLocalized(@"The label could not be set on %lu items.",
                                                   @"Summary Info"),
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
