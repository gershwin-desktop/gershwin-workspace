/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSearchBar.h"
#import "AppearanceMetrics.h"
#import "GWViewerChrome.h"
#import "FindModuleView.h"
#import "FinderModulesProtocol.h"

/* The row with the scope, as high as a small button and its margins. */
static const CGFloat kScopeRowHeight = 30.0;
static const CGFloat kMargin = 8.0;
static const CGFloat kGap = 12.0;
static const CGFloat kSmallGap = 6.0;
static const CGFloat kSegmentPadding = 18.0;
static const CGFloat kSpinnerSide = 16.0;
static const CGFloat kSquareButton = 20.0;
static const CGFloat kCountWidth = 90.0;
/* Typing in a criterion waits for a pause, as a search walks the disk. */
static const NSTimeInterval kTypingDelay = 0.6;

/* The modules in the order they are offered; others follow by name.  The
 * search field already looks for names and contents, so a new row starts
 * with what it cannot: kind, then dates. */
static NSString *const kModuleOrder[] = {
  @"FModuleKind",     @"FModuleModDate", @"FModuleCrDate", @"FModuleName",  @"FModuleSize",
  @"FModuleContents", @"FModuleLabel",   @"FModuleTags",   @"FModuleOwner", @"FModuleAnnotations",
};

/* Every search module bundle, loaded once; each bar makes instances of
 * its own, as a module's controls can be in one bar only. */
static NSArray *moduleClasses(void)
{
  static NSMutableArray *classes = nil;
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir;
  NSMutableDictionary *byName;
  NSUInteger i;

  if (classes != nil) {
    return classes;
  }
  classes = [NSMutableArray new];
  byName = [NSMutableDictionary dictionary];
  for (dir in NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES)) {
    NSString *bundles = [dir stringByAppendingPathComponent:@"Bundles"];
    NSString *entry;

    for (entry in [fm directoryContentsAtPath:bundles]) {
      NSBundle *b;
      Class c;

      if ([[entry pathExtension] isEqual:@"finder"] == NO) {
        continue;
      }
      b = [NSBundle bundleWithPath:[bundles stringByAppendingPathComponent:entry]];
      c = [b principalClass];
      if (c != Nil && [c conformsToProtocol:@protocol(FinderModulesProtocol)] &&
          [byName objectForKey:NSStringFromClass(c)] == nil) {
        [byName setObject:c forKey:NSStringFromClass(c)];
      }
    }
  }
  for (i = 0; i < sizeof(kModuleOrder) / sizeof(kModuleOrder[0]); i++) {
    Class c = [byName objectForKey:kModuleOrder[i]];

    if (c != Nil) {
      [classes addObject:c];
      [byName removeObjectForKey:kModuleOrder[i]];
    }
  }
  for (dir in [[byName allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    [classes addObject:[byName objectForKey:dir]];
  }
  return classes;
}

/* Stands in as the target of a module's control: the control does what it
 * did, and the bar learns that a criterion changed.  The modules know
 * nothing of the bar, and each builds its controls its own way. */
@interface GWSearchControlRelay : NSObject {
@public
  id target;
  SEL action;
  GWSearchBar *bar; /* not retained, it owns the relay */
}
- (void)relay:(id)sender;
@end

@interface GWSearchBar (Private)
- (void)tile;
- (void)wrapControls;
- (void)reportCriteria;
- (void)updateRowButtons;
- (FindModuleView *)newRowForModule:(id)module;
@end

@implementation GWSearchControlRelay

- (void)relay:(id)sender
{
  if (target != nil) {
    [target performSelector:action withObject:sender];
  }
  else {
    [NSApp sendAction:action to:nil from:sender];
  }
  /* The module may have shown more controls (a date field), which are
   * then wrapped too. */
  [bar wrapControls];
  [bar reportCriteria];
}

@end

@implementation GWSearchBar

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  RELEASE(modules);
  RELEASE(rowViews);
  RELEASE(relays);
  RELEASE(folderName);
  [super dealloc];
}

- (NSTextField *)labelWithString:(NSString *)s bold:(BOOL)bold
{
  NSTextField *f = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];

  [f setEditable:NO];
  [f setSelectable:NO];
  [f setBezeled:NO];
  [f setBordered:NO];
  [f setDrawsBackground:NO];
  [f setFont:bold ? METRICS_FONT_SYSTEM_BOLD_11 : METRICS_FONT_SYSTEM_REGULAR_11];
  [f setStringValue:s];
  [f sizeToFit];
  return f;
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)sel
{
  NSButton *b = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];

  [b setButtonType:NSMomentaryPushInButton];
  [b setBezelStyle:NSRoundedBezelStyle];
  [b setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [b setTitle:title];
  [b setTarget:self];
  [b setAction:sel];
  [b sizeToFit];
  [b setFrameSize:NSMakeSize([b frame].size.width + kMargin, METRICS_BUTTON_SMALL_HEIGHT + 3)];
  return b;
}

- (NSSegmentedControl *)segmentsWithLabels:(NSArray *)labels action:(SEL)sel
{
  NSSegmentedControl *c = [[[NSSegmentedControl alloc] initWithFrame:NSZeroRect] autorelease];
  NSUInteger i;

  [c setSegmentCount:[labels count]];
  [c setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [[c cell] setTrackingMode:NSSegmentSwitchTrackingSelectOne];
  for (i = 0; i < [labels count]; i++) {
    [c setLabel:[labels objectAtIndex:i] forSegment:i];
  }
  [c setTarget:self];
  [c setAction:sel];
  return c;
}

/* Every segment as wide as its label needs, and the control as wide as its
 * segments: slack would go to the last segment and push its label off center. */
- (void)sizeSegments:(NSSegmentedControl *)c
{
  NSDictionary *attrs = [NSDictionary dictionaryWithObject:METRICS_FONT_SYSTEM_REGULAR_11
                                                    forKey:NSFontAttributeName];
  CGFloat total = 0;
  NSInteger i;

  for (i = 0; i < [c segmentCount]; i++) {
    CGFloat w = ceil([[c labelForSegment:i] sizeWithAttributes:attrs].width) + kSegmentPadding;

    [c setWidth:w forSegment:i];
    total += w;
  }
  [c setFrameSize:NSMakeSize(total, METRICS_BUTTON_HEIGHT)];
}

- (id)initWithFrame:(NSRect)frame delegate:(id<GWSearchBarDelegate>)aDelegate
{
  self = [super initWithFrame:frame];
  if (self) {
    Class c;

    delegate = aDelegate;
    rowViews = [NSMutableArray new];
    relays = [NSMutableArray new];
    modules = [NSMutableArray new];
    for (c in moduleClasses()) {
      id m = [[c alloc] initInterface];

      if (m != nil) {
        [modules addObject:m];
        RELEASE(m);
      }
    }

    searchLabel = [self labelWithString:NSLocalizedString(@"Search:", @"") bold:YES];
    [self addSubview:searchLabel];

    scopeControl =
        [self segmentsWithLabels:[NSArray arrayWithObjects:NSLocalizedString(@"This Computer", @""),
                                                           @"", nil]
                          action:@selector(scopeAction:)];
    [self addSubview:scopeControl];

    matchControl = [self
        segmentsWithLabels:[NSArray arrayWithObjects:NSLocalizedString(@"Contents", @""),
                                                     NSLocalizedString(@"File Name", @""), nil]
                    action:@selector(matchAction:)];
    [self sizeSegments:matchControl];
    [self addSubview:matchControl];

    spinner = [[[NSProgressIndicator alloc]
        initWithFrame:NSMakeRect(0, 0, kSpinnerSide, kSpinnerSide)] autorelease];
    [spinner setStyle:NSProgressIndicatorSpinningStyle];
    [spinner setDisplayedWhenStopped:NO];
    [spinner setIndeterminate:YES];
    [self addSubview:spinner];

    countLabel = [self labelWithString:@"" bold:NO];
    [countLabel setAlignment:NSRightTextAlignment];
    [self addSubview:countLabel];

    stopButton = [self buttonWithTitle:NSLocalizedString(@"Stop", @"") action:@selector(stop:)];
    [stopButton setEnabled:NO];
    [self addSubview:stopButton];

    saveButton = [self buttonWithTitle:NSLocalizedString(@"Save", @"") action:@selector(save:)];
    [self addSubview:saveButton];

    addButton = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 0, kSquareButton, kSquareButton)]
        autorelease];
    [addButton setButtonType:NSMomentaryPushInButton];
    [addButton setBordered:NO];
    [addButton setImagePosition:NSImageOnly];
    [addButton setImage:[NSImage imageNamed:@"add"]];
    [addButton setToolTip:NSLocalizedString(@"Add a search criterion", @"")];
    [addButton setTarget:self];
    [addButton setAction:@selector(addFirstRow:)];
    [self addSubview:addButton];

    [self setScope:GWSearchScopeFolder];
    [self setMatch:GWSearchMatchName];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(textDidChange:)
                                                 name:NSControlTextDidChangeNotification
                                               object:nil];
    [self tile];
  }
  return self;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)rect
{
  [GWViewerChrome drawBarInBounds:[self bounds] dirtyRect:rect];
}

- (CGFloat)rowHeight
{
  if ([rowViews count] > 0) {
    return [[[rowViews objectAtIndex:0] mainBox] frame].size.height;
  }
  return 0;
}

- (CGFloat)preferredHeight
{
  return kScopeRowHeight + [rowViews count] * [self rowHeight] + 1;
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [self tile];
}

- (void)tile
{
  NSRect b = [self bounds];
  CGFloat mid = floor(kScopeRowHeight / 2);
  CGFloat x = kMargin;
  CGFloat right = NSMaxX(b) - kMargin;
  NSRect r;
  NSUInteger i;

  r = [searchLabel frame];
  [searchLabel setFrameOrigin:NSMakePoint(x, mid - floor(r.size.height / 2))];
  x += r.size.width + kSmallGap;

  r = [scopeControl frame];
  [scopeControl setFrameOrigin:NSMakePoint(x, mid - floor(r.size.height / 2))];
  x += r.size.width + kGap;

  r = [matchControl frame];
  [matchControl setFrameOrigin:NSMakePoint(x, mid - floor(r.size.height / 2))];
  x += r.size.width + kGap;

  [addButton setFrameOrigin:NSMakePoint(right - kSquareButton, mid - kSquareButton / 2)];
  right -= kSquareButton + kSmallGap;
  r = [saveButton frame];
  [saveButton setFrameOrigin:NSMakePoint(right - r.size.width, mid - floor(r.size.height / 2))];
  right -= r.size.width + kSmallGap;
  r = [stopButton frame];
  [stopButton setFrameOrigin:NSMakePoint(right - r.size.width, mid - floor(r.size.height / 2))];
  right -= r.size.width + kSmallGap;
  [spinner setFrameOrigin:NSMakePoint(right - kSpinnerSide, mid - kSpinnerSide / 2)];
  right -= kSpinnerSide + kSmallGap;
  r = [countLabel frame];
  r.size.width = MIN(kCountWidth, MAX(0, right - x));
  r.origin = NSMakePoint(right - r.size.width, mid - floor(r.size.height / 2));
  [countLabel setFrame:r];
  [countLabel setHidden:(r.size.width < kCountWidth / 2)];

  for (i = 0; i < [rowViews count]; i++) {
    NSBox *box = [[rowViews objectAtIndex:i] mainBox];

    [box setFrameOrigin:NSMakePoint(kMargin, kScopeRowHeight + i * [self rowHeight])];
  }
  [self setNeedsDisplay:YES];
}

/* ------------------------------------------------------------ scope */

- (void)setFolderName:(NSString *)name
{
  NSString *label = [NSString stringWithFormat:NSLocalizedString(@"“%@”", @""), name ? name : @""];

  ASSIGN(folderName, name);
  [scopeControl setLabel:label forSegment:GWSearchScopeFolder];
  [self sizeSegments:scopeControl];
  [self tile];
}

- (GWSearchScope)scope
{
  return ([scopeControl selectedSegment] == GWSearchScopeComputer) ? GWSearchScopeComputer
                                                                   : GWSearchScopeFolder;
}

- (void)setScope:(GWSearchScope)scope
{
  [scopeControl setSelectedSegment:scope];
}

/* The segments run Contents, File Name, as the scope's run wide to
 * narrow; the match values do not follow that order. */
- (GWSearchMatch)match
{
  return ([matchControl selectedSegment] == 0) ? GWSearchMatchContents : GWSearchMatchName;
}

- (void)setMatch:(GWSearchMatch)match
{
  [matchControl setSelectedSegment:(match == GWSearchMatchContents) ? 0 : 1];
}

- (void)scopeAction:(id)sender
{
  [delegate searchBarDidChangeScope:self];
}

- (void)matchAction:(id)sender
{
  [delegate searchBarDidChangeMatch:self];
}

- (void)stop:(id)sender
{
  [delegate searchBarStop:self];
}

- (void)save:(id)sender
{
  [delegate searchBarSave:self];
}

- (void)setSearching:(BOOL)searching
{
  if (searching) {
    [spinner startAnimation:nil];
  }
  else {
    [spinner stopAnimation:nil];
  }
  [stopButton setEnabled:searching];
}

- (void)setResultCount:(NSUInteger)count
{
  NSString *s = (count == 1) ? NSLocalizedString(@"1 item", @"")
                             : [NSString stringWithFormat:NSLocalizedString(@"%lu items", @""),
                                                          (unsigned long)count];

  [countLabel setStringValue:s];
}

- (void)setSaveEnabled:(BOOL)flag
{
  [saveButton setEnabled:flag];
}

/* ------------------------------------------------------------ rows */

- (NSArray *)modules
{
  return modules;
}

- (id)moduleOfClass:(NSString *)name
{
  id m;

  for (m in modules) {
    if ([NSStringFromClass([m class]) isEqual:name]) {
      return m;
    }
  }
  return nil;
}

/* A module is in use while a row shows it: each criterion once. */
- (BOOL)isModuleUsed:(id)module
{
  FindModuleView *row;

  for (row in rowViews) {
    if ([row module] == module) {
      return YES;
    }
  }
  return NO;
}

- (id)firstUnusedModule
{
  id m;

  for (m in modules) {
    if ([self isModuleUsed:m] == NO) {
      return m;
    }
  }
  return nil;
}

- (FindModuleView *)newRowForModule:(id)module
{
  FindModuleView *row = [[FindModuleView alloc] initWithDelegate:self];

  [row setModule:module];
  return row;
}

- (void)rowsDidChange
{
  NSUInteger i;

  for (i = 0; i < [rowViews count]; i++) {
    [[rowViews objectAtIndex:i] updateMenuForModules:modules];
  }
  [self updateRowButtons];
  [self wrapControls];
  [self tile];
  [delegate searchBarDidChangeHeight:self];
}

- (void)updateRowButtons
{
  BOOL more = ([self firstUnusedModule] != nil);
  FindModuleView *row;

  for (row in rowViews) {
    [row setAddEnabled:more];
    /* The last row goes too: the bar then has its scope row only. */
    [row setRemoveEnabled:YES];
  }
  [addButton setEnabled:more];
}

- (void)insertRowForModule:(id)module atIndex:(NSUInteger)index
{
  FindModuleView *row = [self newRowForModule:module];

  [self addSubview:[row mainBox]];
  [rowViews insertObject:row atIndex:index];
  RELEASE(row);
}

- (void)addFirstRow:(id)sender
{
  id module = [self firstUnusedModule];

  if (module == nil) {
    return;
  }
  [self insertRowForModule:module atIndex:[rowViews count]];
  [self rowsDidChange];
  [self reportCriteria];
}

- (void)addModule:(id)aview
{
  id module = [self firstUnusedModule];
  NSUInteger index = [rowViews indexOfObjectIdenticalTo:aview];

  if (module == nil) {
    return;
  }
  [self insertRowForModule:module atIndex:(index == NSNotFound) ? [rowViews count] : index + 1];
  [self rowsDidChange];
  [self reportCriteria];
}

- (void)removeModule:(id)aview
{
  [[aview mainBox] removeFromSuperview];
  [rowViews removeObjectIdenticalTo:aview];
  [self rowsDidChange];
  [self reportCriteria];
}

- (void)findModuleView:(id)aview changeModuleTo:(NSString *)mname
{
  id module = nil;
  id m;

  for (m in modules) {
    if ([[m moduleName] isEqual:mname]) {
      module = m;
    }
  }
  if (module == nil || module == [aview module]) {
    return;
  }
  [aview setModule:module];
  [self rowsDidChange];
  [self reportCriteria];
}

- (NSArray *)rows
{
  NSMutableArray *rows = [NSMutableArray array];
  FindModuleView *row;

  for (row in rowViews) {
    id module = [row module];
    NSDictionary *c = [module searchCriteria];

    if (c != nil) {
      [rows addObject:[NSDictionary dictionaryWithObjectsAndKeys:NSStringFromClass([module class]),
                                                                 GWSearchRowModuleKey, c,
                                                                 GWSearchRowCriteriaKey, nil]];
    }
  }
  return rows;
}

- (void)setRows:(NSArray *)rows
{
  NSDictionary *r;
  FindModuleView *row;

  for (row in rowViews) {
    [[row mainBox] removeFromSuperview];
  }
  [rowViews removeAllObjects];
  for (r in rows) {
    NSString *name = [r objectForKey:GWSearchRowModuleKey];
    id module = [self moduleOfClass:name];

    if (module == nil || [self isModuleUsed:module]) {
      continue;
    }
    /* The modules show dates as calendar dates. */
    [module setControlsState:GWSearchResolvedCriteria(name, [r objectForKey:GWSearchRowCriteriaKey],
                                                      [NSDate date])];
    [self insertRowForModule:module atIndex:[rowViews count]];
  }
  [self rowsDidChange];
}

/* ------------------------------------------------------------ changes */

- (void)wrapControlsIn:(NSView *)view
{
  NSView *sub;

  if ([view isKindOfClass:[NSControl class]]) {
    NSControl *c = (NSControl *)view;

    if ([c action] != NULL && [[c target] isKindOfClass:[GWSearchControlRelay class]] == NO) {
      GWSearchControlRelay *relay = [[GWSearchControlRelay new] autorelease];

      relay->target = [c target];
      relay->action = [c action];
      relay->bar = self;
      [relays addObject:relay];
      [c setTarget:relay];
      [c setAction:@selector(relay:)];
    }
  }
  for (sub in [view subviews]) {
    [self wrapControlsIn:sub];
  }
}

- (void)wrapControls
{
  FindModuleView *row;

  for (row in rowViews) {
    [self wrapControlsIn:[[row module] controls]];
  }
}

- (void)reportCriteria
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(reportCriteriaNow)
                                             object:nil];
  [self reportCriteriaNow];
}

- (void)reportCriteriaNow
{
  [delegate searchBarDidChangeCriteria:self];
}

- (void)textDidChange:(NSNotification *)notification
{
  id field = [notification object];

  if ([field isKindOfClass:[NSView class]] && [field isDescendantOf:self]) {
    [NSObject cancelPreviousPerformRequestsWithTarget:self
                                             selector:@selector(reportCriteriaNow)
                                               object:nil];
    [self performSelector:@selector(reportCriteriaNow) withObject:nil afterDelay:kTypingDelay];
  }
}

- (void)removeFromSuperview
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self];
  [super removeFromSuperview];
}

@end
