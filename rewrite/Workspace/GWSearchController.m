/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSearchController.h"
#import "GWLocalization.h"
#import "GWSavedSearchCommands.h"
#import "GWSearchBarLayout.h"

/* Typing waits for this pause before a search starts (S-SRCH-201). */
static const NSTimeInterval TypingPause = 0.4;
/* The widths of a criteria row's pop-ups and value controls. */
static const CGFloat CriterionWidth = 130;
static const CGFloat SpanWidth = 140;
static const CGFloat ValueWidth = 160;
static const CGFloat MinimumRemoveWidth = 24;
static const CGFloat SpinnerSide = 16;

static NSFont *BarFont(void)
{
  return [NSFont systemFontOfSize:11];
}

/* A text field draws its text at the top of its frame; a button centres
 * its title.  The labels of the bar centre theirs the way a button does,
 * so a label as tall as the controls has its text on their centre line at
 * any scale (S-SRCH-017). */
@interface GWSearchBarLabelCell : NSTextFieldCell
@end

@implementation GWSearchBarLabelCell

- (NSRect)titleRectForBounds:(NSRect)bounds
{
  NSRect title = [super titleRectForBounds:bounds];
  CGFloat height = [[self attributedStringValue] size].height;
  if (height > 0 && height < NSHeight(title)) {
    title.origin.y = NSMidY(title) - height / 2;
    title.size.height = height;
  }
  return title;
}

@end

static NSTextField *BarLabel(NSString *text, NSFont *font)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
  [label setCell:[[GWSearchBarLabelCell alloc] initTextCell:text]];
  [label setStringValue:text];
  [label setFont:font];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBordered:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  return label;
}

/* What a widget needs on a line.  Labels are measured from their text,
 * controls keep the width they were built with. */
static GWSearchBarItem LineItem(NSView *view, BOOL right, int givesWay)
{
  GWSearchBarItem item = { NSWidth([view frame]), GWSearchBarControlHeight, right, givesWay };
  if ([view isKindOfClass:[NSTextField class]]) {
    NSTextField *field = (NSTextField *)view;
    if ([field isEditable]) {
      item.height = GWMetricsTextFieldHeight;
    }
    else {
      item.width = ceil([[field cell] cellSize].width);
    }
  }
  else if ([view isKindOfClass:[NSProgressIndicator class]]) {
    item.width = SpinnerSide;
    item.height = SpinnerSide;
  }
  return item;
}

/* Puts a widget where the layout says, hiding it for an empty frame.
 * Nothing is touched that is already right, so resizing redraws only what
 * moved and nothing flickers. */
static void Place(NSView *view, NSRect frame, CGFloat y)
{
  BOOL hidden = NSIsEmptyRect(frame);
  if (!hidden) {
    frame.origin.y += y;
    if (!NSEqualRects([view frame], frame)) {
      [view setFrame:frame];
    }
  }
  if ([view isHidden] != hidden) {
    [view setHidden:hidden];
  }
}

/* The scale of the device pixels the bar is drawn on. */
static CGFloat ScaleOf(NSView *view)
{
  NSWindow *window = [view window];
  return window != nil ? [window userSpaceScaleFactor] : 1;
}

/* Titles GWCore names, in the user's language. */
static NSArray *CoreTitles(NSArray *titles)
{
  NSMutableArray *shown = [NSMutableArray array];
  for (NSString *title in titles) {
    [shown addObject:GWCoreLocalizedString(title)];
  }
  return shown;
}

static NSString *Quoted(NSString *text)
{
  return [NSString stringWithFormat:@"%C%@%C", (unichar)0x201C, text, (unichar)0x201D];
}

@interface GWSearchController ()
- (void)layOutBarInWidth:(CGFloat)width;
@end

/* Lays its controls out again whenever the window gives it a new size. */
@interface GWSearchBarView : NSView
@property (nonatomic, weak) GWSearchController *controller;
@end

@implementation GWSearchBarView

/* Both -setFrame:, which the window uses, and -setFrameSize: end here;
 * the toolkit's -setFrame: does not go through -setFrameSize:. */
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [_controller layOutBarInWidth:NSWidth([self frame])];
}

- (BOOL)isFlipped
{
  return YES;
}

/* Pixel rounding follows the scale of the window the bar is put in. */
- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [_controller layOutBarInWidth:NSWidth([self frame])];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedWhite:0.9 alpha:1] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
}

@end

@interface GWSearchController () <NSTextFieldDelegate>
@end

@implementation GWSearchController {
  __weak id<GWSearchHost> _host;
  GWSearchSpec *_spec;
  NSString *_folder;
  NSTimer *_pause;
  NSMutableArray *_items;
  /* Controls of the top line. */
  NSTextField *_label;
  NSSegmentedControl *_scope;
  NSSegmentedControl *_match;
  NSProgressIndicator *_spinner;
  NSTextField *_count;
  NSButton *_stop;
  NSButton *_save;
  NSButton *_add;
  /* Whether the scope line was last laid out with the spinner spinning. */
  BOOL _laidOutRunning;
  NSMutableArray *_rowViews;
  /* The name of the saved search shown, nil for a search typed here. */
  NSString *_savedTitle;
}

- (instancetype)initWithHost:(id<GWSearchHost>)host
{
  self = [super init];
  if (self != nil) {
    _host = host;
    _items = [NSMutableArray array];
    _rowViews = [NSMutableArray array];
  }
  return self;
}

+ (void)initialize
{
  if (self == [GWSearchController class]) {
    /* The helper ships inside the application bundle. */
    NSString *helper = [[NSBundle mainBundle] pathForResource:@"searchtool" ofType:nil];
    if (helper != nil) {
      [GWMetadataQuery setHelperPath:helper];
    }
  }
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_query stopQuery];
  [_pause invalidate];
}

#pragma mark - Begin and end

- (void)beginInFolder:(NSString *)folder
{
  [self end];
  _folder = [folder copy];
  _spec = [[GWSearchSpec alloc] init];
  _spec.scope = folder;
  _spec.match = GWSearchMatchName;
  _query = [[GWMetadataQuery alloc] init];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  for (NSString *name in @[
         NSMetadataQueryDidStartGatheringNotification, NSMetadataQueryGatheringProgressNotification,
         NSMetadataQueryDidFinishGatheringNotification
       ]) {
    [center addObserver:self selector:@selector(queryChanged:) name:name object:_query];
  }
  [center addObserver:self
             selector:@selector(fileSystemChanged:)
                 name:GWFileSystemDidChangeNotification
               object:nil];
  _active = YES;
  [self buildBar];
  [self updateTitle];
  [_host searchDidChange];
}

- (void)showSavedSpec:(GWSearchSpec *)spec title:(NSString *)title
{
  if (!_active || spec == nil) {
    return;
  }
  _spec = [spec copy];
  _savedTitle = [title copy];
  [_scope setSelectedSegment:[_spec.scope isEqualToString:GWSearchScopeComputer] ? 0 : 1];
  [_match setSelectedSegment:GWSearchSegmentForMatch(_spec.match)];
  [self rebuildRows];
  [self updateTitle];
  [self restartNow];
}

- (NSString *)specText
{
  return _spec.text;
}

- (void)end
{
  if (!_active) {
    return;
  }
  _savedTitle = nil;
  [_pause invalidate];
  _pause = nil;
  [[NSNotificationCenter defaultCenter] removeObserver:self name:nil object:_query];
  [_query stopQuery];
  _query = nil;
  [_bar removeFromSuperview];
  _bar = nil;
  _barField = nil;
  [_rowViews removeAllObjects];
  [_items removeAllObjects];
  _resultItems = @[];
  _active = NO;
}

- (CGFloat)barHeight
{
  return _active ? GWSearchBarLineHeight * (1 + [_spec.rows count] + (_barField != nil ? 1 : 0))
                 : 0;
}

- (void)updateTitle
{
  if (_savedTitle != nil) {
    _windowTitle = _savedTitle;
    return;
  }
  if ([_spec.scope isEqualToString:GWSearchScopeComputer]) {
    _windowTitle = GWLocalized(@"Searching This Computer", @"window title");
  }
  else {
    NSString *name = [[NSFileManager defaultManager] displayNameAtPath:_folder];
    _windowTitle =
        [NSString stringWithFormat:GWLocalized(@"Searching %@", @"window title"), Quoted(name)];
  }
}

#pragma mark - Bar

- (NSButton *)button:(NSString *)title action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
  [button setTitle:title];
  [button setFont:BarFont()];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:self];
  [button setAction:action];
  [button sizeToFit];
  [button setFrameSize:NSMakeSize(NSWidth([button frame]), GWSearchBarControlHeight)];
  return button;
}

- (NSSegmentedControl *)segments:(NSArray *)labels action:(SEL)action
{
  NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
  [control setSegmentCount:[labels count]];
  CGFloat total = 0;
  for (NSUInteger i = 0; i < [labels count]; i++) {
    NSString *label = [labels objectAtIndex:i];
    CGFloat width =
        ceil([label sizeWithAttributes:@{ NSFontAttributeName : BarFont() }].width) + 16;
    [control setLabel:label forSegment:i];
    [control setWidth:width forSegment:i];
    total += width;
  }
  [control setFont:BarFont()];
  [control setTarget:self];
  [control setAction:action];
  [control setFrame:NSMakeRect(0, 0, total + 8, GWSearchBarControlHeight)];
  return control;
}

- (void)buildBar
{
  GWSearchBarView *bar = [[GWSearchBarView alloc] initWithFrame:NSMakeRect(0, 0, 600, 40)];
  bar.controller = self;
  _bar = bar;
  _label = BarLabel(GWLocalized(@"Search:", @"search bar"),
                    [NSFont boldSystemFontOfSize:[BarFont() pointSize]]);
  [_bar addSubview:_label];
  _scope = [self segments:@[
    GWLocalized(@"This Computer", @"search scope"),
    Quoted([[NSFileManager defaultManager] displayNameAtPath:_folder])
  ]
                   action:@selector(scopeChanged:)];
  [_scope setSelectedSegment:1];
  [_bar addSubview:_scope];
  _match = [self segments:CoreTitles(GWSearchMatchSegmentTitles()) action:@selector(matchChanged:)];
  [_match setSelectedSegment:GWSearchSegmentForMatch(_spec.match)];
  [_bar addSubview:_match];
  _spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(0, 0, SpinnerSide, SpinnerSide)];
  [_spinner setStyle:NSProgressIndicatorSpinningStyle];
  [_spinner setDisplayedWhenStopped:NO];
  [_spinner setIndeterminate:YES];
  [_bar addSubview:_spinner];
  _count = BarLabel(@"", BarFont());
  [_count setAlignment:NSRightTextAlignment];
  [_bar addSubview:_count];
  _stop = [self button:GWLocalized(@"Stop", @"search bar button") action:@selector(stop:)];
  [_bar addSubview:_stop];
  _save = [self button:GWLocalized(@"Save", @"search bar button") action:@selector(save:)];
  [_bar addSubview:_save];
  _add = [self button:@"+" action:@selector(addRow:)];
  [_bar addSubview:_add];
  [self rebuildRows];
  [self updateState];
}

/* The one place the bar is laid out (S-SRCH-017), once per size and in
 * one pass: the scope line left to right as the classic scope bar has it,
 * then the field and the criteria rows, each a line of the same height. */
- (void)layOutBarInWidth:(CGFloat)width
{
  CGFloat scale = ScaleOf(_bar);
  NSArray *line = @[ _label, _scope, _match, _spinner, _count, _stop, _save, _add ];
  /* The count gives way first, then the spinner. */
  GWSearchBarItem items[] = {
    LineItem(_label, NO, 0),    LineItem(_scope, NO, 0),  LineItem(_match, NO, 0),
    LineItem(_spinner, YES, 2), LineItem(_count, YES, 1), LineItem(_stop, YES, 0),
    LineItem(_save, YES, 0),    LineItem(_add, YES, 0),
  };
  /* The spinner takes room only while it spins (S-SRCH-015). */
  _laidOutRunning = [_query isGathering];
  if (!_laidOutRunning) {
    items[3].width = 0;
  }
  NSRect frames[8];
  GWSearchBarLayOutLine(width, scale, items, [line count], frames);
  for (NSUInteger i = 0; i < [line count]; i++) {
    Place([line objectAtIndex:i], frames[i], 0);
  }
  CGFloat y = GWSearchBarLineHeight;
  if (_barField != nil) {
    GWSearchBarItem field = { MAX(0, width - 2 * GWSearchBarMargin), GWMetricsTextFieldHeight, NO,
                              0 };
    NSRect frame;
    GWSearchBarLayOutLine(width, scale, &field, 1, &frame);
    Place(_barField, frame, y);
    y += GWSearchBarLineHeight;
  }
  for (NSView *row in _rowViews) {
    Place(row, NSMakeRect(0, 0, width, GWSearchBarLineHeight), y);
    [self layOutRow:row width:width];
    y += GWSearchBarLineHeight;
  }
}

- (void)addBarField
{
  if (_barField != nil) {
    return;
  }
  _barField = [[NSTextField alloc] initWithFrame:NSZeroRect];
  [_barField setFont:BarFont()];
  [_barField setDelegate:self];
  [_bar addSubview:_barField];
  [_bar setFrameSize:NSMakeSize(NSWidth([_bar frame]), [self barHeight])];
  [self layOutBarInWidth:NSWidth([_bar frame])];
}

#pragma mark - Rows

- (NSView *)rowViewFor:(GWSearchRow *)row index:(NSUInteger)index
{
  GWSearchCriterion *criterion = [GWSearchCriterion criterionWithIdentifier:row.criterion];
  NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, GWSearchBarLineHeight)];
  NSPopUpButton *which = [[NSPopUpButton alloc]
      initWithFrame:NSMakeRect(0, 0, CriterionWidth, GWSearchBarControlHeight)];
  [which setFont:BarFont()];
  NSSet *used = [NSSet setWithArray:[_spec.rows valueForKey:@"criterion"]];
  for (GWSearchCriterion *c in [GWSearchCriterion allCriteria]) {
    [which addItemWithTitle:GWCoreLocalizedString(c.title)];
    [[which lastItem] setRepresentedObject:c.identifier];
    /* Each criterion can be used by one row only (S-SRCH-013). */
    [[which lastItem]
        setEnabled:[c.identifier isEqual:row.criterion] || ![used containsObject:c.identifier]];
  }
  [which setAutoenablesItems:NO];
  [which selectItemAtIndex:[[GWSearchCriterion allCriteria] indexOfObject:criterion]];
  [which setTag:(NSInteger)index];
  [which setTarget:self];
  [which setAction:@selector(criterionChanged:)];
  [view addSubview:which];
  NSPopUpButton *op = [[NSPopUpButton alloc]
      initWithFrame:NSMakeRect(0, 0, CriterionWidth, GWSearchBarControlHeight)];
  [op setFont:BarFont()];
  [op addItemsWithTitles:CoreTitles(criterion.operatorTitles)];
  NSUInteger opIndex = [criterion.operators indexOfObject:row.op];
  [op selectItemAtIndex:opIndex == NSNotFound ? 0 : (NSInteger)opIndex];
  [op setTag:(NSInteger)index];
  [op setTarget:self];
  [op setAction:@selector(operatorChanged:)];
  [view addSubview:op];
  GWSearchValueType type = [criterion valueTypeForOperator:row.op];
  if ([row.op isEqualToString:GWSearchWithin]) {
    NSPopUpButton *span =
        [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, SpanWidth, GWSearchBarControlHeight)];
    [span setFont:BarFont()];
    [span addItemsWithTitles:CoreTitles(GWSearchSpanTitles())];
    NSUInteger at = [GWSearchSpanCodes() indexOfObject:row.value ?: @""];
    [span selectItemAtIndex:at == NSNotFound ? 0 : (NSInteger)at];
    [span setTag:(NSInteger)index];
    [span setTarget:self];
    [span setAction:@selector(valueChanged:)];
    [view addSubview:span];
  }
  else if (type == GWSearchValueChoice) {
    NSPopUpButton *choice = [[NSPopUpButton alloc]
        initWithFrame:NSMakeRect(0, 0, ValueWidth, GWSearchBarControlHeight)];
    [choice setFont:BarFont()];
    [choice addItemsWithTitles:CoreTitles(criterion.choiceTitles)];
    NSUInteger at = row.value != nil ? [criterion.choices indexOfObject:row.value] : 0;
    [choice selectItemAtIndex:at == NSNotFound ? 0 : (NSInteger)at];
    [choice setTag:(NSInteger)index];
    [choice setTarget:self];
    [choice setAction:@selector(valueChanged:)];
    [view addSubview:choice];
  }
  else if (type != GWSearchValueNone) {
    NSTextField *field =
        [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, ValueWidth, GWMetricsTextFieldHeight)];
    [field setFont:BarFont()];
    [field setTag:(NSInteger)index];
    [field setDelegate:self];
    if (type == GWSearchValueSize) {
      [field
          setStringValue:row.value != nil
                             ? [NSString stringWithFormat:@"%lld", [row.value longLongValue] / 1024]
                             : @""];
    }
    else if (type == GWSearchValueDate) {
      NSDate *date = [row.value isKindOfClass:[NSDate class]] ? row.value : [NSDate date];
      [field setStringValue:[date descriptionWithCalendarFormat:@"%Y-%m-%d"
                                                       timeZone:nil
                                                         locale:nil]];
    }
    else {
      [field setStringValue:row.value ?: @""];
    }
    [view addSubview:field];
    if (type == GWSearchValueSize) {
      [view addSubview:BarLabel(GWLocalized(@"KB", @"unit of a size"), BarFont())];
    }
  }
  NSButton *remove = [self button:@"-" action:@selector(removeRow:)];
  [remove setFrameSize:NSMakeSize(MAX(NSWidth([remove frame]), MinimumRemoveWidth),
                                  GWSearchBarControlHeight)];
  [remove setTag:(NSInteger)index];
  [view addSubview:remove];
  return view;
}

/* A criteria row is a line of its own: its controls from the left, the
 * remove button at the right edge. */
- (void)layOutRow:(NSView *)row width:(CGFloat)width
{
  NSArray *views = [row subviews];
  NSUInteger count = [views count];
  GWSearchBarItem items[count];
  NSRect frames[count];
  for (NSUInteger i = 0; i < count; i++) {
    NSView *view = [views objectAtIndex:i];
    BOOL remove =
        [view isKindOfClass:[NSButton class]] && ![view isKindOfClass:[NSPopUpButton class]];
    items[i] = LineItem(view, remove, 0);
  }
  GWSearchBarLayOutLine(width, ScaleOf(_bar), items, count, frames);
  for (NSUInteger i = 0; i < count; i++) {
    Place([views objectAtIndex:i], frames[i], 0);
  }
}

- (void)rebuildRows
{
  for (NSView *view in _rowViews) {
    [view removeFromSuperview];
  }
  [_rowViews removeAllObjects];
  for (NSUInteger i = 0; i < [_spec.rows count]; i++) {
    NSView *view = [self rowViewFor:[_spec.rows objectAtIndex:i] index:i];
    [_bar addSubview:view];
    [_rowViews addObject:view];
  }
  [_bar setFrameSize:NSMakeSize(NSWidth([_bar frame]), [self barHeight])];
  [self layOutBarInWidth:NSWidth([_bar frame])];
  [self updateState];
}

- (NSMutableArray *)mutableRows
{
  NSMutableArray *rows = [NSMutableArray array];
  for (GWSearchRow *row in _spec.rows) {
    [rows addObject:[row copy]];
  }
  return rows;
}

/* The first criterion not yet used, in the order rows offer them. */
- (NSString *)unusedCriterion
{
  NSSet *used = [NSSet setWithArray:[_spec.rows valueForKey:@"criterion"]];
  for (GWSearchCriterion *c in [GWSearchCriterion allCriteria]) {
    if (![used containsObject:c.identifier]) {
      return c.identifier;
    }
  }
  return nil;
}

- (GWSearchRow *)freshRowFor:(NSString *)identifier
{
  GWSearchCriterion *c = [GWSearchCriterion criterionWithIdentifier:identifier];
  NSString *op = [c.operators firstObject];
  id value = nil;
  if (c.valueType == GWSearchValueChoice) {
    value = [c.choices firstObject];
  }
  return [GWSearchRow rowWithCriterion:identifier operator:op value:value];
}

- (void)addRow:(id)sender
{
  NSString *identifier = [self unusedCriterion];
  if (identifier == nil) {
    return;
  }
  NSMutableArray *rows = [self mutableRows];
  [rows addObject:[self freshRowFor:identifier]];
  _spec.rows = rows;
  [self rebuildRows];
  /* A fresh row with nothing to look for does not change the results
   * (S-SRCH-014); a choice row does, so it runs. */
  [self restartNow];
  [_host searchDidChange];
}

- (void)removeRow:(id)sender
{
  NSMutableArray *rows = [self mutableRows];
  NSInteger index = [sender tag];
  if (index < 0 || index >= (NSInteger)[rows count]) {
    return;
  }
  [rows removeObjectAtIndex:(NSUInteger)index];
  _spec.rows = rows;
  [self rebuildRows];
  [self restartNow];
  [_host searchDidChange];
}

- (void)criterionChanged:(NSPopUpButton *)sender
{
  NSMutableArray *rows = [self mutableRows];
  NSInteger index = [sender tag];
  NSString *identifier = [[sender selectedItem] representedObject];
  if (index < 0 || index >= (NSInteger)[rows count] || identifier == nil) {
    return;
  }
  [rows replaceObjectAtIndex:(NSUInteger)index withObject:[self freshRowFor:identifier]];
  _spec.rows = rows;
  [self rebuildRows];
  [self restartNow];
}

- (void)operatorChanged:(NSPopUpButton *)sender
{
  NSMutableArray *rows = [self mutableRows];
  NSInteger index = [sender tag];
  if (index < 0 || index >= (NSInteger)[rows count]) {
    return;
  }
  GWSearchRow *row = [rows objectAtIndex:(NSUInteger)index];
  GWSearchCriterion *c = [GWSearchCriterion criterionWithIdentifier:row.criterion];
  NSString *before = row.op;
  row.op = [c.operators objectAtIndex:(NSUInteger)[sender indexOfSelectedItem]];
  BOOL reshaped =
      [row.op isEqualToString:GWSearchWithin] != [before isEqualToString:GWSearchWithin] ||
      [c valueTypeForOperator:row.op] != [c valueTypeForOperator:before];
  if (reshaped) {
    row.value = [row.op isEqualToString:GWSearchWithin] ? [GWSearchSpanCodes() firstObject]
                : c.valueType == GWSearchValueDate      ? [NSDate date]
                                                        : row.value;
  }
  _spec.rows = rows;
  if (reshaped) {
    [self rebuildRows];
  }
  [self restartNow];
}

/* Reads the value controls of every row back into the model. */
- (void)readRowValues
{
  NSMutableArray *rows = [self mutableRows];
  for (NSUInteger i = 0; i < [rows count] && i < [_rowViews count]; i++) {
    GWSearchRow *row = [rows objectAtIndex:i];
    GWSearchCriterion *c = [GWSearchCriterion criterionWithIdentifier:row.criterion];
    NSArray *subviews = [[_rowViews objectAtIndex:i] subviews];
    /* The third control is the value: a pop-up or a field. */
    NSView *value = [subviews count] > 2 ? [subviews objectAtIndex:2] : nil;
    if ([value isKindOfClass:[NSPopUpButton class]]) {
      NSInteger at = [(NSPopUpButton *)value indexOfSelectedItem];
      NSArray *list = [row.op isEqualToString:GWSearchWithin] ? GWSearchSpanCodes() : c.choices;
      if (at >= 0 && at < (NSInteger)[list count]) {
        row.value = [list objectAtIndex:(NSUInteger)at];
      }
    }
    else if ([value isKindOfClass:[NSTextField class]]) {
      NSString *text = [(NSTextField *)value stringValue];
      if (c.valueType == GWSearchValueSize) {
        row.value = [text length] > 0 ? @([text longLongValue] * 1024) : nil;
      }
      else if (c.valueType == GWSearchValueDate) {
        NSCalendarDate *date = [NSCalendarDate dateWithString:text calendarFormat:@"%Y-%m-%d"];
        row.value =
            date != nil
                ? [NSDate
                      dateWithTimeIntervalSinceReferenceDate:[date timeIntervalSinceReferenceDate]]
                : nil;
      }
      else {
        row.value = text;
      }
    }
  }
  _spec.rows = rows;
}

- (void)valueChanged:(id)sender
{
  [self readRowValues];
  [self restartNow];
}

- (void)controlTextDidChange:(NSNotification *)note
{
  if ([note object] == _barField) {
    [self fieldTextChanged:[_barField stringValue]];
    return;
  }
  [self readRowValues];
  [self restartAfterPause];
}

#pragma mark - Scope and match

- (void)scopeChanged:(id)sender
{
  /* The folder is kept, so switching back finds it again (S-SRCH-011). */
  _spec.scope = [_scope selectedSegment] == 0 ? GWSearchScopeComputer : _folder;
  [self updateTitle];
  [self restartNow];
  [_host searchDidChange];
}

- (void)matchChanged:(id)sender
{
  _spec.match = GWSearchMatchForSegment([_match selectedSegment]);
  [self restartNow];
}

#pragma mark - Running

- (void)fieldTextChanged:(NSString *)text
{
  if (!_active) {
    return;
  }
  _spec.text = text ?: @"";
  /* Emptying a plain text search leaves it; a saved one stays
   * (S-SRCH-002). */
  if ([_spec.text length] == 0 && [_spec.rows count] == 0 && _savedTitle == nil) {
    [_pause invalidate];
    _pause = nil;
    [_host searchShouldEnd];
    return;
  }
  [self restartAfterPause];
}

- (void)restartAfterPause
{
  /* Each key restarts the wait; one search runs for the final text. */
  [_pause invalidate];
  _pause = [NSTimer scheduledTimerWithTimeInterval:TypingPause
                                            target:self
                                          selector:@selector(pauseEnded:)
                                          userInfo:nil
                                           repeats:NO];
}

- (void)pauseEnded:(NSTimer *)timer
{
  _pause = nil;
  [self run];
}

- (void)restartNow
{
  [_pause invalidate];
  _pause = nil;
  [self run];
}

- (void)run
{
  if (!_active) {
    return;
  }
  /* Starting stops the one that runs and clears the list first. */
  [_query stopQuery];
  [_items removeAllObjects];
  _resultItems = @[];
  _spec.hidesDotFiles = [GWSettings sharedSettings].hideDotFiles;
  _query.spec = _spec;
  [_query startQuery];
  [self updateState];
  [_host searchDidChange];
}

- (void)queryChanged:(NSNotification *)note
{
  if ([note object] != _query) {
    return;
  }
  NSArray *results = [_query results];
  for (NSUInteger i = [_items count]; i < [results count]; i++) {
    GWItem *item = [GWItem itemAtPath:[[results objectAtIndex:i] path]];
    if (item != nil) {
      [_items addObject:item];
    }
  }
  _resultItems = [_items copy];
  [self updateState];
  [_host searchDidChange];
}

/* Results are a snapshot: a file the user deleted, moved or renamed
 * leaves the list on the change notice of the operation, without a new
 * search (S-SRCH-231).  Only results at or below the paths the operation
 * named are looked at again. */
- (void)fileSystemChanged:(NSNotification *)note
{
  NSString *source = [[note userInfo] objectForKey:GWFileSystemSourceKey];
  NSMutableSet *touched = [NSMutableSet set];
  for (NSString *name in [[note userInfo] objectForKey:GWFileSystemOrigFilesKey]) {
    [touched addObject:[source stringByAppendingPathComponent:name]];
  }
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableArray *kept = [NSMutableArray array];
  for (GWItem *item in _items) {
    BOOL gone = NO;
    for (NSString *path = item.path; [path length] > 1 && !gone;
         path = [path stringByDeletingLastPathComponent]) {
      /* Attributes of the link itself, so a dangling link stays. */
      gone = [touched containsObject:path] &&
             [files attributesOfItemAtPath:item.path error:NULL] == nil;
    }
    if (!gone) {
      [kept addObject:item];
    }
  }
  if ([kept count] == [_items count]) {
    return;
  }
  _items = kept;
  _resultItems = [_items copy];
  [self updateState];
  [_host searchDidChange];
}

- (void)stop:(id)sender
{
  /* The results found so far stay (S-SRCH-015). */
  [_query stopQuery];
  [self updateState];
  [_host searchDidChange];
}

- (void)save:(id)sender
{
  /* The panel and the file are GWSavedSearchCommands's (S-SRCH-500). */
  GWSaveSearchSpec(_spec, _savedTitle);
}

- (void)updateState
{
  BOOL running = [_query isGathering];
  if (running) {
    [_spinner startAnimation:nil];
  }
  else {
    [_spinner stopAnimation:nil];
  }
  [_stop setEnabled:running];
  /* Only a query a saved search can hold (S-SRCH-015, S-SRCH-503). */
  [_save setEnabled:[_spec hasSomethingToFind] &&
                    [GWSavedSearch rawQueryOfSpec:_spec error:NULL] != nil];
  [_add setEnabled:[self unusedCriterion] != nil];
  NSUInteger count = [_resultItems count];
  NSString *text = GWResultCountText(count);
  /* A longer count, or the spinner, needs more room, which may leave too
   * little for the count. */
  if (![[_count stringValue] isEqualToString:text] || running != _laidOutRunning) {
    [_count setStringValue:text];
    [self layOutBarInWidth:NSWidth([_bar frame])];
  }
}

@end
