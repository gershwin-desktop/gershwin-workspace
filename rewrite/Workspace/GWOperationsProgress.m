/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperationsProgress.h"
#import "GWLocalization.h"
#import "GWWindowPlace.h"

static NSString *const TopLeftKey = @"GWProgressPanelTopLeft";

static const CGFloat PanelWidth = 460;
static const CGFloat RowHeight = 64;
static const NSUInteger VisibleRows = 4;

#pragma mark - Titles and time

static NSString *Quoted(NSString *name)
{
  return [NSString stringWithFormat:@"“%@”", name ?: @""];
}

static NSString *PreparingTitle(GWOperationKind kind)
{
  switch (kind) {
    case GWOperationKindCopy:
      return GWLocalized(@"Preparing to copy...", @"progress");
    case GWOperationKindMove:
    case GWOperationKindPutBack:
      return GWLocalized(@"Preparing to move...", @"progress");
    case GWOperationKindDuplicate:
      return GWLocalized(@"Preparing to duplicate...", @"progress");
    case GWOperationKindLink:
      return GWLocalized(@"Preparing to link...", @"progress");
    case GWOperationKindAlias:
      return GWLocalized(@"Preparing to make aliases...", @"progress");
    case GWOperationKindDelete:
      return GWLocalized(@"Preparing to delete...", @"progress");
    case GWOperationKindTrash:
      return GWLocalized(@"Preparing to move to the Trash...", @"progress");
    case GWOperationKindEmptyTrash:
      return GWLocalized(@"Preparing to empty the Trash...", @"progress");
    case GWOperationKindCompress:
      return GWLocalized(@"Preparing to compress...", @"progress");
    case GWOperationKindExtract:
      return GWLocalized(@"Preparing to extract...", @"progress");
    default:
      return GWLocalized(@"Preparing...", @"progress");
  }
}

NSString *GWProgressTitle(GWOperationKind kind, NSArray *names, NSString *destination,
                          GWOperationStage stage, NSDictionary *status)
{
  if (stage == GWOperationStageUndefined || stage == GWOperationStagePreflighting) {
    return PreparingTitle(kind);
  }
  NSUInteger total = [[status objectForKey:GWOperationTotalObjectsKey] unsignedIntegerValue];
  NSUInteger done = [[status objectForKey:GWOperationObjectsCompleteKey] unsignedIntegerValue];
  NSString *item = Quoted([[names firstObject] lastPathComponent]);
  NSString *to = Quoted([destination lastPathComponent]);
  /* A one-item request that is a folder of many items uses the counted
   * form; the count names the item being worked on, so it starts at 1 and
   * never passes the total (S-OPS-205). */
  if ([names count] == 1 && total <= 1) {
    switch (kind) {
      case GWOperationKindCopy:
        return [NSString stringWithFormat:GWLocalized(@"Copying %@ to %@", @"progress"), item, to];
      case GWOperationKindMove:
      case GWOperationKindPutBack:
        return [NSString stringWithFormat:GWLocalized(@"Moving %@ to %@", @"progress"), item, to];
      case GWOperationKindTrash:
        return
            [NSString stringWithFormat:GWLocalized(@"Moving %@ to the Trash", @"progress"), item];
      case GWOperationKindDuplicate:
        return [NSString stringWithFormat:GWLocalized(@"Duplicating %@", @"progress"), item];
      case GWOperationKindLink:
        return
            [NSString stringWithFormat:GWLocalized(@"Linking %@ into %@", @"progress"), item, to];
      case GWOperationKindAlias:
        return [NSString stringWithFormat:GWLocalized(@"Making an alias of %@", @"progress"), item];
      case GWOperationKindDelete:
        return [NSString stringWithFormat:GWLocalized(@"Deleting %@", @"progress"), item];
      case GWOperationKindEmptyTrash:
        return GWLocalized(@"Emptying the Trash", @"progress");
      case GWOperationKindCompress:
        return [NSString stringWithFormat:GWLocalized(@"Compressing %@", @"progress"), item];
      case GWOperationKindExtract:
        return [NSString stringWithFormat:GWLocalized(@"Extracting %@", @"progress"), item];
      default:
        break;
    }
  }
  /* One folder counts the items inside it, not itself, as the old
   * application does: a folder of 20000 files is "of 20000 items".  An
   * archive's count is of its members already. */
  if ([names count] == 1 && total > 1 && kind != GWOperationKindExtract) {
    total -= 1;
  }
  NSUInteger current = MAX((NSUInteger)1, MIN(done + 1, MAX(total, (NSUInteger)1)));
  NSUInteger all = MAX(total, current);
  switch (kind) {
    case GWOperationKindCopy:
      return [NSString stringWithFormat:GWLocalized(@"Copying %lu of %lu items to %@", @"progress"),
                                        (unsigned long)current, (unsigned long)all, to];
    case GWOperationKindMove:
    case GWOperationKindPutBack:
      return [NSString stringWithFormat:GWLocalized(@"Moving %lu of %lu items to %@", @"progress"),
                                        (unsigned long)current, (unsigned long)all, to];
    case GWOperationKindTrash:
      return [NSString
          stringWithFormat:GWLocalized(@"Moving %lu of %lu items to the Trash", @"progress"),
                           (unsigned long)current, (unsigned long)all];
    case GWOperationKindDuplicate:
      return [NSString stringWithFormat:GWLocalized(@"Duplicating %lu of %lu items", @"progress"),
                                        (unsigned long)current, (unsigned long)all];
    case GWOperationKindLink:
      return
          [NSString stringWithFormat:GWLocalized(@"Linking %lu of %lu items into %@", @"progress"),
                                     (unsigned long)current, (unsigned long)all, to];
    case GWOperationKindAlias:
      return [NSString
          stringWithFormat:GWLocalized(@"Making aliases of %lu of %lu items", @"progress"),
                           (unsigned long)current, (unsigned long)all];
    case GWOperationKindDelete:
      return [NSString stringWithFormat:GWLocalized(@"Deleting %lu of %lu items", @"progress"),
                                        (unsigned long)current, (unsigned long)all];
    case GWOperationKindEmptyTrash:
      return [NSString
          stringWithFormat:GWLocalized(@"Emptying the Trash: %lu of %lu items", @"progress"),
                           (unsigned long)current, (unsigned long)all];
    case GWOperationKindCompress:
      return [NSString stringWithFormat:GWLocalized(@"Compressing %lu of %lu items", @"progress"),
                                        (unsigned long)current, (unsigned long)all];
    case GWOperationKindExtract:
      return [NSString
          stringWithFormat:GWLocalized(@"Extracting %lu of %lu items from %@", @"progress"),
                           (unsigned long)current, (unsigned long)all, item];
    default:
      return @"";
  }
}

NSString *GWRemainingTimeText(NSTimeInterval seconds)
{
  /* Coarse steps: a count that changes every second would promise a
   * precision the estimate lacks (S-OPS-207). */
  if (seconds <= 55) {
    long rounded = (long)(ceil(MAX(seconds, 1) / 5.0) * 5);
    return [NSString stringWithFormat:GWLocalized(@"About %ld seconds", @"time left"), rounded];
  }
  if (seconds <= 90) {
    return GWLocalized(@"About a minute", @"time left");
  }
  if (seconds < 59.5 * 60) {
    return [NSString stringWithFormat:GWLocalized(@"About %ld minutes", @"time left"),
                                      (long)MAX(2, lround(seconds / 60))];
  }
  if (seconds <= 90 * 60) {
    return GWLocalized(@"About an hour", @"time left");
  }
  return [NSString stringWithFormat:GWLocalized(@"About %ld hours", @"time left"),
                                    (long)MAX(2, lround(seconds / 3600))];
}

@implementation GWProgressEstimate {
  NSTimeInterval _start;
  NSTimeInterval _sampleTime;
  double _sampleDone;
  double _rate;
  double _done;
  double _total;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _start = -1;
  }
  return self;
}

- (void)noteDone:(double)done ofTotal:(double)total atTime:(NSTimeInterval)now
{
  _done = done;
  _total = total;
  if (_start < 0) {
    _start = now;
    _sampleTime = now;
    _sampleDone = done;
    return;
  }
  /* A burst into the page cache must not count as speed: a sample spans
   * at least half a second. */
  NSTimeInterval span = now - _sampleTime;
  if (span < 0.5) {
    return;
  }
  double rate = (done - _sampleDone) / span;
  _rate = _rate > 0 ? 0.7 * _rate + 0.3 * rate : rate;
  _sampleTime = now;
  _sampleDone = done;
}

- (NSTimeInterval)remainingAtTime:(NSTimeInterval)now
{
  if (_start < 0 || now - _start < 2.0 || _rate <= 0 || _total <= 0) {
    return -1;
  }
  return MAX(0, (_total - _done) / _rate);
}

@end

#pragma mark - Row

@interface GWProgressRow : NSView
@property (nonatomic, strong) GWOperation *operation;
@property (nonatomic, copy) NSString *destination;
@property (nonatomic) BOOL stopping;
@end

@implementation GWProgressRow {
  NSImageView *_icon;
  NSTextField *_title;
  NSProgressIndicator *_bar;
  NSTextField *_status;
  NSButton *_stop;
  GWProgressEstimate *_estimate;
  double _shown;
}

static NSTextField *RowLabel(NSRect frame, CGFloat size)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
  [field setFont:[NSFont systemFontOfSize:size]];
  [field setEditable:NO];
  [field setSelectable:NO];
  [field setBezeled:NO];
  [field setBordered:NO];
  [field setDrawsBackground:NO];
  [field setAutoresizingMask:NSViewWidthSizable];
  return field;
}

static NSImage *IconFor(GWOperation *operation)
{
  GWOperationRequest *request = operation.request;
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  if (request.kind == GWOperationKindEmptyTrash) {
    NSImage *trash = [NSImage imageNamed:@"Trash"];
    return trash ?: [workspace iconForFile:[[GWOperationQueue sharedQueue] trash].path];
  }
  NSMutableArray *paths = [NSMutableArray array];
  for (NSString *name in request.names) {
    [paths addObject:[request.source stringByAppendingPathComponent:name]];
  }
  if ([paths count] == 1) {
    return [workspace iconForFile:[paths firstObject]];
  }
  return [workspace iconForFiles:paths];
}

- (instancetype)initWithOperation:(GWOperation *)operation destination:(NSString *)destination
{
  self = [super initWithFrame:NSMakeRect(0, 0, PanelWidth, RowHeight)];
  if (self != nil) {
    _operation = operation;
    _destination = [destination copy];
    _estimate = [[GWProgressEstimate alloc] init];
    [self setAutoresizingMask:NSViewWidthSizable];
    CGFloat left = 52;
    CGFloat right = 30;
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(10, (RowHeight - 32) / 2, 32, 32)];
    [_icon setImage:IconFor(operation)];
    [_icon setEditable:NO];
    [self addSubview:_icon];
    _title = RowLabel(NSMakeRect(left, RowHeight - 24, PanelWidth - left - right, 16), 12);
    [self addSubview:_title];
    _bar = [[NSProgressIndicator alloc]
        initWithFrame:NSMakeRect(left, 25, PanelWidth - left - right, 12)];
    [_bar setIndeterminate:YES];
    [_bar setMinValue:0];
    [_bar setMaxValue:1];
    [_bar setAutoresizingMask:NSViewWidthSizable];
    [self addSubview:_bar];
    _status = RowLabel(NSMakeRect(left, 6, PanelWidth - left - right, 15), 10);
    [self addSubview:_status];
    _stop = [[NSButton alloc] initWithFrame:NSMakeRect(PanelWidth - 22, 24, 14, 14)];
    [_stop setTitle:@"x"];
    [_stop setFont:[NSFont systemFontOfSize:9]];
    [_stop setToolTip:GWLocalized(@"Stop", @"button")];
    [_stop setTarget:self];
    [_stop setAction:@selector(stopOperation:)];
    [_stop setAutoresizingMask:NSViewMinXMargin];
    [_stop setHidden:[operation conformsToProtocol:@protocol(GWProgressRowSource)] &&
                     ![(id<GWProgressRowSource>)operation canStop]];
    [self addSubview:_stop];
    [self refresh];
  }
  return self;
}

- (void)stopOperation:(id)sender
{
  /* A second press would only queue a second stop (S-OPS-209). */
  self.stopping = YES;
  [_stop setEnabled:NO];
  [_operation stop];
  [self refresh];
}

- (void)refresh
{
  GWOperation *operation = _operation;
  NSDictionary *status = [operation status];
  GWOperationStage stage = operation.stage;
  NSString *title = [operation conformsToProtocol:@protocol(GWProgressRowSource)]
                        ? [(id<GWProgressRowSource>)operation progressTitle]
                        : nil;
  [_title setStringValue:title
                             ?: GWProgressTitle(operation.kind, operation.request.names,
                                                _destination, stage, status)];
  BOOL counting = stage == GWOperationStageUndefined || stage == GWOperationStagePreflighting ||
                  (operation.request.options & GWOperationOptionSkipPreflight);
  if (counting) {
    [_bar setIndeterminate:YES];
  }
  else {
    /* The bar never moves backwards nor past its end (S-OPS-208). */
    double progress = [[status objectForKey:GWOperationProgressKey] doubleValue];
    _shown = MIN(1.0, MAX(_shown, progress));
    [_bar setIndeterminate:NO];
    [_bar setDoubleValue:_shown];
  }

  if (_stopping) {
    [_status setStringValue:GWLocalized(@"Stopping...", @"progress")];
    return;
  }
  unsigned long long totalBytes =
      [[status objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue];
  unsigned long long doneBytes =
      [[status objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue];
  double total = totalBytes > 0 ? (double)totalBytes
                                : [[status objectForKey:GWOperationTotalObjectsKey] doubleValue];
  double done = totalBytes > 0 ? (double)doneBytes
                               : [[status objectForKey:GWOperationObjectsCompleteKey] doubleValue];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSString *time = nil;
  if (!counting) {
    [_estimate noteDone:done ofTotal:total atTime:now];
    NSTimeInterval left = [_estimate remainingAtTime:now];
    time = left >= 0 ? GWRemainingTimeText(left) : nil;
  }
  NSString *text = @"";
  if (operation.statusNote != nil) {
    text = operation.statusNote;
  }
  else if (totalBytes > 0 && !counting) {
    text =
        [NSString stringWithFormat:GWLocalized(@"%@ of %@", @"progress: size done of total"),
                                   GWSizeText(MIN(doneBytes, totalBytes)), GWSizeText(totalBytes)];
    if (time != nil) {
      text = [text stringByAppendingFormat:@" - %@", time];
    }
  }
  else if (time != nil) {
    text = time;
  }
  [_status setStringValue:text];
}

@end

#pragma mark - Window

/* Rows from the top, separated by one-point lines (S-OPS-203). */
@interface GWProgressStack : NSView
@end

@implementation GWProgressStack

- (BOOL)isFlipped
{
  return YES;
}

/* So a line that changes is drawn on a cleared background: the labels draw
 * none of their own, and would pile up text on text. */
- (BOOL)isOpaque
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(rect);
  [[NSColor gridColor] set];
  NSUInteger count = [[self subviews] count];
  for (NSUInteger i = 1; i < count; i++) {
    NSRectFill(GWProgressSeparatorRect(i, NSWidth([self bounds]), RowHeight));
  }
}

@end

@implementation GWOperationsProgress {
  NSMutableArray *_rows;
  NSScrollView *_scroll;
  GWProgressStack *_stack;
  /* Set while the window is laid out by us, so that is not stored as the
   * user's move (S-OPS-202). */
  BOOL _arranging;
}

+ (instancetype)sharedProgress
{
  static GWOperationsProgress *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _rows = [NSMutableArray array];
  }
  return self;
}

- (void)makeWindow
{
  /* Made with the first row, not when first shown: a window not yet on
   * screen would be placed by the window manager on its own terms
   * (S-OPS-201). */
  _window = [[NSPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, PanelWidth, RowHeight)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [_window setTitle:GWLocalized(@"Progress", @"window title")];
  [_window setReleasedWhenClosed:NO];
  [_window setFloatingPanel:NO];
  [_window setHidesOnDeactivate:NO];
  [_window setBecomesKeyOnlyIfNeeded:YES];
  _scroll = [[NSScrollView alloc] initWithFrame:[[_window contentView] bounds]];
  [_scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [_scroll setHasVerticalScroller:NO];
  [_scroll setBorderType:NSNoBorder];
  _stack = [[GWProgressStack alloc] initWithFrame:NSMakeRect(0, 0, PanelWidth, RowHeight)];
  [_scroll setDocumentView:_stack];
  [[_window contentView] addSubview:_scroll];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(windowDidMove:)
                                               name:NSWindowDidMoveNotification
                                             object:_window];
}

- (GWProgressRow *)rowFor:(GWOperation *)operation
{
  for (GWProgressRow *row in _rows) {
    if (row.operation == operation) {
      return row;
    }
  }
  return nil;
}

static NSString *DestinationOf(GWOperation *operation)
{
  GWOperationRequest *request = operation.request;
  if (request.kind == GWOperationKindPutBack) {
    NSString *origin =
        [[[GWOperationQueue sharedQueue] trash] originalPathForName:[request.names firstObject]];
    return [origin stringByDeletingLastPathComponent];
  }
  return request.destination;
}

- (void)addOperation:(GWOperation *)operation
{
  if ([self rowFor:operation] != nil) {
    return;
  }
  if (_window == nil) {
    [self makeWindow];
  }
  GWProgressRow *row = [[GWProgressRow alloc] initWithOperation:operation
                                                    destination:DestinationOf(operation)];
  [_rows addObject:row];
  [_stack addSubview:row];
  [self layoutRows];
  [self performSelector:@selector(showIfStillRunning:)
             withObject:operation
             afterDelay:GWOperationNoticeDelay
                inModes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
}

- (void)showIfStillRunning:(GWOperation *)operation
{
  if ([self rowFor:operation] == nil || [_window isVisible]) {
    return;
  }
  if (operation.state == GWOperationStateWaiting) {
    /* An operation with a question up is not running: the window would show up behind the
     * question, and shows only after the answer if the work then takes long. */
    [self performSelector:@selector(showIfStillRunning:)
               withObject:operation
               afterDelay:GWOperationNoticeDelay
                  inModes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
    return;
  }
  [self placeWindow];
  _arranging = YES;
  [_window orderFront:nil];
  _arranging = NO;
  /* Rows changed while off screen are redrawn now (S-OPS-204). */
  for (GWProgressRow *row in _rows) {
    [row refresh];
    [row setNeedsDisplay:YES];
  }
}

- (void)updateOperation:(GWOperation *)operation
{
  [[self rowFor:operation] refresh];
}

- (void)removeOperation:(GWOperation *)operation
{
  GWProgressRow *row = [self rowFor:operation];
  if (row == nil) {
    return;
  }
  [row removeFromSuperview];
  [_rows removeObject:row];
  if ([_rows count] == 0) {
    [_window orderOut:nil];
    return;
  }
  [self layoutRows];
}

- (void)layoutRows
{
  NSUInteger count = [_rows count];
  [_rows enumerateObjectsUsingBlock:^(GWProgressRow *row, NSUInteger i, BOOL *stop) {
    [row setFrame:GWProgressRowFrame(i, PanelWidth, RowHeight)];
  }];
  NSSize all = GWProgressPanelContentSize(count, PanelWidth, RowHeight, count, 0);
  [_stack setFrame:NSMakeRect(0, 0, PanelWidth, all.height)];
  [_stack setNeedsDisplay:YES];

  /* At most four rows; a fifth brings the scroller, and the top edge stays
   * where it is (S-OPS-203). */
  NSSize size = GWProgressPanelContentSize(count, PanelWidth, RowHeight, VisibleRows,
                                           [NSScroller scrollerWidth]);
  [_scroll setHasVerticalScroller:count > VisibleRows];
  NSRect content = NSMakeRect(0, 0, size.width, size.height);
  NSRect frame = GWFrameKeepingTop([_window frame], [_window frameRectForContentRect:content].size);
  _arranging = YES;
  [_window setFrame:frame display:[_window isVisible]];
  _arranging = NO;
}

- (void)placeWindow
{
  NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:TopLeftKey];
  NSMutableArray *screens = [NSMutableArray array];
  for (NSScreen *screen in [NSScreen screens]) {
    [screens addObject:[NSValue valueWithRect:[screen frame]]];
  }
  NSRect frame = GWProgressPanelFrame([_window frame], stored != nil,
                                      stored ? NSPointFromString(stored) : NSZeroPoint, screens,
                                      [[NSScreen mainScreen] visibleFrame]);
  _arranging = YES;
  [_window setFrame:frame display:NO];
  _arranging = NO;
}

- (void)windowDidMove:(NSNotification *)note
{
  if (!GWProgressPanelStoresMove(_arranging, [_window isVisible])) {
    return;
  }
  NSRect frame = [_window frame];
  [[NSUserDefaults standardUserDefaults]
      setObject:NSStringFromPoint(NSMakePoint(NSMinX(frame), NSMaxY(frame)))
         forKey:TopLeftKey];
}

@end
