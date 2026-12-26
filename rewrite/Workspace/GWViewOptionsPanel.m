/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewOptionsPanel.h"
#import "GWLocalization.h"
#import "GWViewerWindowController.h"

NSString *const GWViewOptionsPanelPlacementKey = @"GWViewOptionsPanelPlacement";
NSString *const GWColumnViewOptionsDidChangeNotification = @"GWColumnViewOptionsDidChange";

/* Each column option writes only its own key, so an option never set can
 * still change its default later (S-PREF-303). */
static NSString *const ColumnTextSizeKey = @"GWColumnViewTextSize";
static NSString *const ColumnShowIconsKey = @"GWColumnViewShowIcons";
static NSString *const ColumnShowIconPreviewKey = @"GWColumnViewShowIconPreview";
static NSString *const ColumnArrangeByKey = @"GWColumnViewArrangeBy";
static NSString *const ColumnShowPreviewKey = @"GWColumnViewShowPreviewColumn";
static NSString *const ColumnWidthKey = @"GWColumnViewWidth";

/* Applied 0.4 s after the last change, so a slider drag writes once. */
static const NSTimeInterval WriteDelay = 0.4;
static const CGFloat MinWidth = 520;
static const CGFloat MaxWidth = 800;
static const CGFloat Margin = 16;
static const CGFloat LabelWidth = 110;

/* Store name and title of the optional list columns, in Finder's order
 * (S-PREF-302). */
static NSArray *OptionalColumns(void)
{
  return @[
    @[ @"dateModified", GWLocalizedNoop(@"Date Modified", @"view options") ],
    @[ @"dateCreated", GWLocalizedNoop(@"Date Created", @"view options") ],
    @[ @"dateLastOpened", GWLocalizedNoop(@"Date Last Opened", @"view options") ],
    @[ @"size", GWLocalizedNoop(@"Size", @"view options") ],
    @[ @"kind", GWLocalizedNoop(@"Kind", @"view options") ],
    @[ @"label", GWLocalizedNoop(@"Label", @"view options") ],
    @[ @"version", GWLocalizedNoop(@"Version", @"view options") ],
    @[ @"comments", GWLocalizedNoop(@"Comments", @"view options") ]
  ];
}

/* Stored value and title of each arrangement (S-PREF-301, S-PREF-303). */
static NSArray *Arrangements(BOOL grid)
{
  NSMutableArray *all =
      [NSMutableArray arrayWithObject:@[ @"none", GWLocalizedNoop(@"None", @"view options") ]];
  if (grid) {
    [all addObject:@[ @"grid", GWLocalizedNoop(@"Snap to Grid", @"view options") ]];
  }
  [all addObjectsFromArray:@[
    @[ @"name", GWLocalizedNoop(@"Name", @"view options") ],
    @[ @"kind", GWLocalizedNoop(@"Kind", @"view options") ],
    @[ @"dateModified", GWLocalizedNoop(@"Date Modified", @"view options") ],
    @[ @"dateCreated", GWLocalizedNoop(@"Date Created", @"view options") ],
    @[ @"size", GWLocalizedNoop(@"Size", @"view options") ],
    @[ @"label", GWLocalizedNoop(@"Label", @"view options") ]
  ]];
  return all;
}

/* Column index of pairs; -valueForKey: would reach into the inner arrays. */
static NSArray *Column(NSArray *pairs, NSUInteger index)
{
  NSMutableArray *values = [NSMutableArray array];
  for (NSArray *pair in pairs) {
    [values addObject:[pair objectAtIndex:index]];
  }
  return values;
}

/* The column view stores its arrangement as a four-character code; "none"
 * is the only value that has no code (S-VIEW-211). */
static NSDictionary *ArrangementCodes(void)
{
  return @{
    @"name" : @"dnam",
    @"dateModified" : @"modd",
    @"dateCreated" : @"ascd",
    @"size" : @"phys",
    @"kind" : @"kipl",
    @"label" : @"labl"
  };
}

static NSNumber *SortKeyOfArrangement(NSString *arrangement)
{
  NSDictionary *keys = @{
    @"kipl" : @(GWSortByKind),
    @"modd" : @(GWSortByDateModified),
    @"ascd" : @(GWSortByDateCreated),
    @"phys" : @(GWSortBySize),
    @"labl" : @(GWSortByLabel)
  };
  return [keys objectForKey:arrangement ?: @""] ?: @(GWSortByName);
}

static id DefaultValue(NSString *key, id fallback)
{
  return [[NSUserDefaults standardUserDefaults] objectForKey:key] ?: fallback;
}

NSDictionary *GWColumnViewOptions(void)
{
  double textSize = [DefaultValue(ColumnTextSizeKey, @12) doubleValue];
  /* Never set, the pop-up shows the name order the columns are in. */
  NSString *arrangement = DefaultValue(ColumnArrangeByKey, @"dnam");
  return @{
    @"textSize" : @(MIN(16, MAX(10, textSize))),
    @"showsIcons" : DefaultValue(ColumnShowIconsKey, @YES),
    @"showsIconPreview" : DefaultValue(ColumnShowIconPreviewKey, @YES),
    @"showsPreviewColumn" : DefaultValue(ColumnShowPreviewKey, @YES),
    @"columnWidth" : DefaultValue(ColumnWidthKey, @205),
    @"arrangement" : arrangement,
    @"sortKey" : SortKeyOfArrangement(arrangement)
  };
}

void GWSetColumnViewDefault(NSString *key, id value)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([[defaults objectForKey:key] isEqual:value]) {
    return;
  }
  [defaults setObject:value forKey:key];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWColumnViewOptionsDidChangeNotification
                    object:nil];
}

/* Laid out top down. */
@interface GWViewOptionsContent : NSView
@end

@implementation GWViewOptionsContent
- (BOOL)isFlipped
{
  return YES;
}
@end

@implementation GWViewOptionsPanel {
  __weak GWViewerWindowController *_pendingViewer;
  GWViewOptionsContent *_content;
  NSMutableDictionary *_controls; /* name -> control */
  CGFloat _y;
  BOOL _placing;
}

+ (instancetype)sharedPanel
{
  static GWViewOptionsPanel *shared;
  if (shared == nil) {
    shared = [[self alloc]
        initWithContentRect:NSMakeRect(600, 300, MinWidth, 300)
                  styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:NO];
  }
  return shared;
}

- (instancetype)initWithContentRect:(NSRect)rect
                          styleMask:(NSUInteger)style
                            backing:(NSBackingStoreType)backing
                              defer:(BOOL)defer
{
  self = [super initWithContentRect:rect styleMask:style backing:backing defer:defer];
  if (self != nil) {
    [self setTitle:GWLocalized(@"View Options", @"window title")];
    [self setReleasedWhenClosed:NO];
    [self setFloatingPanel:YES];
    [self setBecomesKeyOnlyIfNeeded:YES];
    /* It keeps its window while a menu in the menu process deactivates
     * the application (S-PREF-300). */
    [self setHidesOnDeactivate:NO];
    [self setDelegate:self];
    _controls = [NSMutableDictionary dictionary];
  }
  return self;
}

#pragma mark - Place (S-PREF-306)

- (CGFloat)scale
{
  CGFloat scale = [self userSpaceScaleFactor];
  return scale > 0 ? scale : 1;
}

/* The height follows the pane; only the width is the user's. */
- (void)fitHeight:(CGFloat)contentHeight
{
  NSRect old = [self frame];
  NSRect content = [self contentRectForFrameRect:old];
  content.size.height = contentHeight;
  NSRect frame = [self frameRectForContentRect:content];
  frame.origin.y = NSMaxY(old) - NSHeight(frame);
  /* Minimum and frame are both pixels here (Q-C-0251). */
  CGFloat scale = [self scale];
  [self setMinSize:NSMakeSize(MinWidth * scale, NSHeight(frame))];
  [self setMaxSize:NSMakeSize(MaxWidth * scale, NSHeight(frame))];
  _placing = YES;
  [self setFrame:frame display:YES];
  _placing = NO;
}

/* Not the window system's frame autosave, which loses the theme border a
 * little each time the panel opens (Q-C-0246). */
- (void)restorePlace
{
  NSDictionary *place =
      [[NSUserDefaults standardUserDefaults] dictionaryForKey:GWViewOptionsPanelPlacementKey];
  CGFloat scale = [self scale];
  NSRect frame = [self frame];
  if (place != nil) {
    CGFloat width = MIN(MaxWidth, MAX(MinWidth, [[place objectForKey:@"width"] doubleValue]));
    frame.size.width = width * scale;
    frame.origin.x = [[place objectForKey:@"left"] doubleValue];
    frame.origin.y = [[place objectForKey:@"top"] doubleValue] - NSHeight(frame);
  }
  else {
    frame.size.width = MinWidth * scale;
  }
  _placing = YES;
  [self setFrame:frame display:NO];
  _placing = NO;
}

- (void)storePlace
{
  if (_placing || ![self isVisible]) {
    return;
  }
  NSRect frame = [self frame];
  [[NSUserDefaults standardUserDefaults] setObject:@{
    @"left" : @(NSMinX(frame)),
    @"top" : @(NSMaxY(frame)),
    @"width" : @(round(NSWidth(frame) / [self scale]))
  }
                                            forKey:GWViewOptionsPanelPlacementKey];
}

- (void)windowDidMove:(NSNotification *)note
{
  [self storePlace];
}

- (void)windowDidResize:(NSNotification *)note
{
  [self storePlace];
}

- (void)orderFront:(id)sender
{
  if (![self isVisible]) {
    [self restorePlace];
  }
  [super orderFront:sender];
}

- (void)close
{
  [self writePending];
  [super close];
}

#pragma mark - Building

- (CGFloat)contentWidth
{
  return NSWidth([[self contentView] bounds]);
}

- (NSTextField *)labelAt:(CGFloat)x width:(CGFloat)width text:(NSString *)text
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(x, _y + 2, width, 18)];
  [label setStringValue:GWLocalizedKey(text)];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [_content addSubview:label];
  return label;
}

- (NSButton *)button:(NSString *)title
                type:(NSButtonType)type
                  at:(CGFloat)x
               width:(CGFloat)width
              action:(SEL)action
                name:(NSString *)name
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(x, _y, width, 22)];
  [button setButtonType:type];
  [button setTitle:GWLocalizedKey(title)];
  [button setTarget:self];
  [button setAction:action];
  [_content addSubview:button];
  [_controls setObject:button forKey:name];
  return button;
}

- (NSButton *)checkbox:(NSString *)title action:(SEL)action name:(NSString *)name
{
  NSButton *box = [self button:title
                          type:NSSwitchButton
                            at:Margin
                         width:[self contentWidth] - 2 * Margin
                        action:action
                          name:name];
  [box setAutoresizingMask:NSViewWidthSizable];
  _y += 24;
  return box;
}

/* A row of radio buttons after a label; tags count from 0. */
- (void)radios:(NSArray *)titles label:(NSString *)label action:(SEL)action name:(NSString *)name
{
  [self labelAt:Margin width:LabelWidth text:label];
  CGFloat x = Margin + LabelWidth;
  NSInteger tag = 0;
  for (NSString *title in titles) {
    NSButton *radio = [self button:title
                              type:NSRadioButton
                                at:x
                             width:90
                            action:action
                              name:[NSString stringWithFormat:@"%@.%ld", name, (long)tag]];
    [radio setTag:tag++];
    x += 94;
  }
  _y += 26;
}

- (NSPopUpButton *)popUp:(NSArray *)titles
                   label:(NSString *)label
                  action:(SEL)action
                    name:(NSString *)name
{
  [self labelAt:Margin width:LabelWidth text:label];
  NSPopUpButton *popUp =
      [[NSPopUpButton alloc] initWithFrame:NSMakeRect(Margin + LabelWidth, _y, 160, 24)
                                 pullsDown:NO];
  for (NSString *title in titles) {
    [popUp addItemWithTitle:GWLocalizedKey(title)];
  }
  [popUp setTarget:self];
  [popUp setAction:action];
  [_content addSubview:popUp];
  [_controls setObject:popUp forKey:name];
  _y += 30;
  return popUp;
}

- (NSSlider *)slider:(NSString *)label
                 min:(double)min
                 max:(double)max
              action:(SEL)action
                name:(NSString *)name
{
  /* The label carries the value, as "Icon size: 48 x 48". */
  NSTextField *title = [self labelAt:Margin width:LabelWidth text:label];
  [_controls setObject:title forKey:[name stringByAppendingString:@".label"]];
  NSSlider *slider = [[NSSlider alloc]
      initWithFrame:NSMakeRect(Margin + LabelWidth, _y,
                               [self contentWidth] - 2 * Margin - LabelWidth, 22)];
  [slider setMinValue:min];
  [slider setMaxValue:max];
  [slider setTarget:self];
  [slider setAction:action];
  [slider setAutoresizingMask:NSViewWidthSizable];
  [_content addSubview:slider];
  [_controls setObject:slider forKey:name];
  _y += 28;
  return slider;
}

- (void)separator
{
  NSBox *line =
      [[NSBox alloc] initWithFrame:NSMakeRect(Margin, _y + 4, [self contentWidth] - 2 * Margin, 1)];
  [line setBoxType:NSBoxSeparator];
  [line setAutoresizingMask:NSViewWidthSizable];
  [_content addSubview:line];
  _y += 12;
}

- (NSArray *)textSizeTitles
{
  NSMutableArray *titles = [NSMutableArray array];
  for (int size = 10; size <= 16; size++) {
    [titles
        addObject:[NSString stringWithFormat:GWLocalized(@"%d pt", @"text size in points"), size]];
  }
  return titles;
}

- (NSString *)viewName
{
  NSDictionary *names = @{
    @"icon" : GWLocalized(@"icon view", @"in: Always open in %@"),
    @"list" : GWLocalized(@"list view", @"in: Always open in %@"),
    @"column" : GWLocalized(@"column view", @"in: Always open in %@"),
    @"flow" : GWLocalized(@"Item Flow view", @"in: Always open in %@")
  };
  return [names objectForKey:_viewer.viewType] ?: [names objectForKey:@"icon"];
}

- (void)followViewer:(GWViewerWindowController *)viewer
{
  /* A change made for the window shown so far is written to it first
   * (Q-C-0248). */
  if (_pendingViewer != nil && _pendingViewer != viewer) {
    [self writePending];
  }
  _viewer = viewer;
  [_content removeFromSuperview];
  [_controls removeAllObjects];
  _content = [[GWViewOptionsContent alloc] initWithFrame:[[self contentView] bounds]];
  [_content setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [[self contentView] addSubview:_content];
  _y = Margin;
  if (viewer == nil) {
    [self setTitle:GWLocalized(@"View Options", @"window title")];
    [self labelAt:Margin
            width:[self contentWidth] - 2 * Margin
             text:GWLocalizedNoop(@"Nothing to edit", @"view options")];
    _y += 30;
    [self fitHeight:_y];
    return;
  }
  [self setTitle:[NSString stringWithFormat:GWLocalized(@"%@ View Options",
                                                        @"window title: name of the folder"),
                                            [[viewer window] title]]];
  [self checkbox:[NSString
                     stringWithFormat:GWLocalized(@"Always open in %@", @"view options checkbox"),
                                      [self viewName]]
          action:@selector(alwaysOpenChanged:)
            name:@"always"];
  [self separator];
  NSString *type = viewer.viewType;
  if ([type isEqualToString:@"icon"]) {
    [self buildIconPane];
  }
  else if ([type isEqualToString:@"column"]) {
    [self buildColumnPane];
  }
  else {
    [self buildListPane];
  }
  _y += 12;
  [self fitHeight:_y];
  [_content setFrame:[[self contentView] bounds]];
  [self syncControls];
}

- (void)buildIconPane
{
  [self slider:GWLocalizedNoop(@"Icon size:", @"view options")
           min:16
           max:512
        action:@selector(iconSizeChanged:)
          name:@"iconSize"];
  [self slider:GWLocalizedNoop(@"Grid spacing:", @"view options")
           min:54
           max:100
        action:@selector(gridSpacingChanged:)
          name:@"gridSpacing"];
  [self popUp:[self textSizeTitles]
        label:GWLocalizedNoop(@"Text size:", @"view options")
       action:@selector(textSizeChanged:)
         name:@"textSize"];
  [self popUp:@[
    GWLocalizedNoop(@"Bottom", @"view options"), GWLocalizedNoop(@"Right", @"view options")
  ]
        label:GWLocalizedNoop(@"Label position:", @"view options")
       action:@selector(labelPositionChanged:)
         name:@"label"];
  [self checkbox:GWLocalizedNoop(@"Show item info", @"view options")
          action:@selector(itemInfoChanged:)
            name:@"itemInfo"];
  [self checkbox:GWLocalizedNoop(@"Show icon preview", @"view options")
          action:@selector(iconPreviewChanged:)
            name:@"iconPreview"];
  [self popUp:Column(Arrangements(YES), 1)
        label:GWLocalizedNoop(@"Arrange by:", @"view options")
       action:@selector(arrangeChanged:)
         name:@"arrange"];
  [self popUp:@[
    GWLocalizedNoop(@"White", @"view options"), GWLocalizedNoop(@"Color", @"view options"),
    GWLocalizedNoop(@"Picture", @"view options")
  ]
        label:GWLocalizedNoop(@"Background:", @"view options")
       action:@selector(backgroundChanged:)
         name:@"background"];
  /* The colour and the picture are offered once the background is not white, so the panel of a
   * plain folder is as small as it can be. */
  if ([[self icon:@"backgroundType"] integerValue] == 0) {
    return;
  }
  CGFloat x = Margin + LabelWidth;
  NSColorWell *well = [[NSColorWell alloc] initWithFrame:NSMakeRect(x, _y, 52, 26)];
  [well setTarget:self];
  [well setAction:@selector(colorChanged:)];
  [_content addSubview:well];
  [_controls setObject:well forKey:@"color"];
  NSImageView *picture = [[NSImageView alloc] initWithFrame:NSMakeRect(x + 64, _y, 40, 40)];
  [picture setImageFrameStyle:NSImageFrameGrayBezel];
  [picture setImageScaling:NSImageScaleProportionallyDown];
  [_content addSubview:picture];
  [_controls setObject:picture forKey:@"picture"];
  [self button:GWLocalizedNoop(@"Choose...", @"view options")
          type:NSMomentaryPushInButton
            at:x + 116
         width:100
        action:@selector(choosePicture:)
          name:@"choose"];
  _y += 48;
}

- (void)buildListPane
{
  [self popUp:[self textSizeTitles]
        label:GWLocalizedNoop(@"Text size:", @"view options")
       action:@selector(textSizeChanged:)
         name:@"textSize"];
  [self radios:@[
    GWLocalizedNoop(@"Small", @"view options"), GWLocalizedNoop(@"Large", @"view options")
  ]
         label:GWLocalizedNoop(@"Icon size:", @"view options")
        action:@selector(listIconSizeChanged:)
          name:@"listIcon"];
  [self labelAt:Margin width:LabelWidth text:GWLocalizedNoop(@"Show columns:", @"view options")];
  _y += 22;
  NSInteger tag = 0;
  for (NSArray *column in OptionalColumns()) {
    NSButton *box = [self checkbox:[column lastObject]
                            action:@selector(columnToggled:)
                              name:[@"column." stringByAppendingString:[column firstObject]]];
    [box setTag:tag++];
    NSRect frame = [box frame];
    frame.origin.x += 20;
    [box setFrame:frame];
  }
  [self separator];
  [self checkbox:GWLocalizedNoop(@"Use relative dates", @"view options")
          action:@selector(relativeDatesChanged:)
            name:@"relative"];
  [self checkbox:GWLocalizedNoop(@"Calculate all sizes", @"view options")
          action:@selector(calculateSizesChanged:)
            name:@"sizes"];
}

- (void)buildColumnPane
{
  [self popUp:[self textSizeTitles]
        label:GWLocalizedNoop(@"Text size:", @"view options")
       action:@selector(columnTextSizeChanged:)
         name:@"textSize"];
  [self checkbox:GWLocalizedNoop(@"Show icons", @"view options")
          action:@selector(columnIconsChanged:)
            name:@"showIcons"];
  [self checkbox:GWLocalizedNoop(@"Show icon preview", @"view options")
          action:@selector(columnIconPreviewChanged:)
            name:@"iconPreview"];
  [self checkbox:GWLocalizedNoop(@"Show preview column", @"view options")
          action:@selector(previewColumnChanged:)
            name:@"previewColumn"];
  [self popUp:Column(Arrangements(NO), 1)
        label:GWLocalizedNoop(@"Arrange by:", @"view options")
       action:@selector(columnArrangeChanged:)
         name:@"arrange"];
}

#pragma mark - Showing the values

- (id)control:(NSString *)name
{
  return [_controls objectForKey:name];
}

- (void)setState:(BOOL)on of:(NSString *)name
{
  [[self control:name] setState:on ? NSOnState : NSOffState];
}

- (id)icon:(NSString *)key
{
  return [_viewer viewOption:key ofRecord:GWViewRecordIcons];
}

- (id)list:(NSString *)key
{
  return [_viewer viewOption:key ofRecord:GWViewRecordList];
}

- (void)selectTextSize:(double)size
{
  [[self control:@"textSize"] selectItemAtIndex:(NSInteger)MIN(16, MAX(10, round(size))) - 10];
}

/* An arrangement the pop-up does not offer shows as None (S-VIEW-018). */
- (void)selectArrangement:(NSString *)value grid:(BOOL)grid
{
  NSArray *values = Column(Arrangements(grid), 0);
  NSUInteger index = [values indexOfObject:value ?: @"none"];
  [[self control:@"arrange"] selectItemAtIndex:index == NSNotFound ? 0 : (NSInteger)index];
}

- (void)syncControls
{
  GWViewerWindowController *viewer = _viewer;
  if (viewer == nil) {
    return;
  }
  [self setState:viewer.alwaysOpensInViewType of:@"always"];
  NSString *type = viewer.viewType;
  if ([type isEqualToString:@"icon"]) {
    double iconSize = MIN(512, MAX(16, [[self icon:@"iconSize"] doubleValue]));
    [[self control:@"iconSize"] setDoubleValue:iconSize];
    [[self control:@"iconSize.label"]
        setStringValue:[NSString
                           stringWithFormat:GWLocalized(@"Icon size: %d x %d", @"view options"),
                                            (int)iconSize, (int)iconSize]];
    double spacing = MIN(100, MAX(54, [[self icon:@"gridSpacing"] doubleValue]));
    [[self control:@"gridSpacing"] setDoubleValue:spacing];
    [self selectTextSize:[[self icon:@"textSize"] doubleValue]];
    [[self control:@"label"] selectItemAtIndex:[[self icon:@"labelOnBottom"] boolValue] ? 0 : 1];
    [self setState:[[self icon:@"showItemInfo"] boolValue] of:@"itemInfo"];
    [self setState:[[self icon:@"showIconPreview"] boolValue] of:@"iconPreview"];
    [self selectArrangement:[self icon:@"arrangeBy"] grid:YES];
    NSInteger background = [[self icon:@"backgroundType"] integerValue];
    [[self control:@"background"] selectItemAtIndex:background];
    [[self control:@"color"]
        setColor:[NSColor colorWithCalibratedRed:[[self icon:@"backgroundColorRed"] doubleValue]
                                           green:[[self icon:@"backgroundColorGreen"] doubleValue]
                                            blue:[[self icon:@"backgroundColorBlue"] doubleValue]
                                           alpha:1]];
    NSString *picture = [viewer backgroundPicture];
    [[self control:@"picture"]
        setImage:[picture length] > 0 ? [[NSImage alloc] initWithContentsOfFile:picture] : nil];
  }
  else if ([type isEqualToString:@"column"]) {
    NSDictionary *options = GWColumnViewOptions();
    [self selectTextSize:[[options objectForKey:@"textSize"] doubleValue]];
    [self setState:[[options objectForKey:@"showsIcons"] boolValue] of:@"showIcons"];
    [self setState:[[options objectForKey:@"showsIconPreview"] boolValue] of:@"iconPreview"];
    /* No effect while icons are off (S-PREF-303). */
    [[self control:@"iconPreview"] setEnabled:[[options objectForKey:@"showsIcons"] boolValue]];
    [self setState:[[options objectForKey:@"showsPreviewColumn"] boolValue] of:@"previewColumn"];
    NSString *code = [options objectForKey:@"arrangement"];
    [self selectArrangement:[[ArrangementCodes() allKeysForObject:code] firstObject] ?: code
                       grid:NO];
  }
  else {
    [self selectTextSize:[[self list:@"textSize"] doubleValue]];
    BOOL large = [[self list:@"iconSize"] doubleValue] >= 32;
    [self setState:!large of:@"listIcon.0"];
    [self setState:large of:@"listIcon.1"];
    NSArray *shown = [viewer visibleListColumns];
    for (NSArray *column in OptionalColumns()) {
      [self setState:[shown containsObject:[column firstObject]]
                  of:[@"column." stringByAppendingString:[column firstObject]]];
    }
    [self setState:[[self list:@"useRelativeDates"] boolValue] of:@"relative"];
    [self setState:[[self list:@"calculateAllSizes"] boolValue] of:@"sizes"];
  }
}

#pragma mark - Writing

- (void)changed
{
  _pendingViewer = _viewer;
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(writePending)
                                             object:nil];
  [self performSelector:@selector(writePending) withObject:nil afterDelay:WriteDelay];
  [self syncControls];
}

- (void)writePending
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(writePending)
                                             object:nil];
  GWViewerWindowController *viewer = _pendingViewer;
  _pendingViewer = nil;
  [viewer saveState];
}

- (void)setIcon:(id)value forKey:(NSString *)key
{
  [_viewer setViewOption:value forKey:key ofRecord:GWViewRecordIcons];
  [self changed];
}

- (void)setList:(id)value forKey:(NSString *)key
{
  [_viewer setViewOption:value forKey:key ofRecord:GWViewRecordList];
  [self changed];
}

- (void)setColumnDefault:(id)value forKey:(NSString *)key
{
  GWSetColumnViewDefault(key, value);
  [self syncControls];
}

#pragma mark - Actions

- (void)alwaysOpenChanged:(NSButton *)sender
{
  _viewer.alwaysOpensInViewType = [sender state] == NSOnState;
  [self changed];
}

- (void)iconSizeChanged:(NSSlider *)sender
{
  [self setIcon:@(round([sender doubleValue])) forKey:@"iconSize"];
}

- (void)gridSpacingChanged:(NSSlider *)sender
{
  [self setIcon:@(round([sender doubleValue])) forKey:@"gridSpacing"];
}

- (void)textSizeChanged:(NSPopUpButton *)sender
{
  NSNumber *size = @([sender indexOfSelectedItem] + 10);
  if ([_viewer.viewType isEqualToString:@"icon"]) {
    [self setIcon:size forKey:@"textSize"];
  }
  else {
    [self setList:size forKey:@"textSize"];
  }
}

- (void)labelPositionChanged:(NSPopUpButton *)sender
{
  [self setIcon:@([sender indexOfSelectedItem] == 0) forKey:@"labelOnBottom"];
}

- (void)itemInfoChanged:(NSButton *)sender
{
  [self setIcon:@([sender state] == NSOnState) forKey:@"showItemInfo"];
}

- (void)iconPreviewChanged:(NSButton *)sender
{
  [self setIcon:@([sender state] == NSOnState) forKey:@"showIconPreview"];
}

- (void)arrangeChanged:(NSPopUpButton *)sender
{
  NSArray *values = Column(Arrangements(YES), 0);
  [self setIcon:[values objectAtIndex:(NSUInteger)MAX(0, [sender indexOfSelectedItem])]
         forKey:@"arrangeBy"];
}

- (void)backgroundChanged:(NSPopUpButton *)sender
{
  NSInteger type = [sender indexOfSelectedItem];
  if (type == 2 && [[_viewer backgroundPicture] length] == 0) {
    [self choosePicture:sender];
  }
  else {
    [self setIcon:@(type) forKey:@"backgroundType"];
  }
  /* The colour and picture controls come and go with the type, after this action returns. */
  [self performSelector:@selector(rebuild) withObject:nil afterDelay:0];
}

- (void)rebuild
{
  [self followViewer:_viewer];
}

- (void)colorChanged:(NSColorWell *)sender
{
  NSColor *color = [[sender color] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  [_viewer setViewOption:@([color redComponent])
                  forKey:@"backgroundColorRed"
                ofRecord:GWViewRecordIcons];
  [_viewer setViewOption:@([color greenComponent])
                  forKey:@"backgroundColorGreen"
                ofRecord:GWViewRecordIcons];
  [_viewer setViewOption:@([color blueComponent])
                  forKey:@"backgroundColorBlue"
                ofRecord:GWViewRecordIcons];
  [self setIcon:@(1) forKey:@"backgroundType"];
}

- (void)choosePicture:(id)sender
{
  NSOpenPanel *open = [NSOpenPanel openPanel];
  [open setCanChooseDirectories:NO];
  [open setAllowsMultipleSelection:NO];
  if ([open runModalForTypes:[NSImage imageFileTypes]] != NSOKButton) {
    [self syncControls];
    return;
  }
  [_viewer setBackgroundPicture:[[open filenames] firstObject]];
  [self changed];
}

- (void)listIconSizeChanged:(NSButton *)sender
{
  [self setList:@([sender tag] == 1 ? 32 : 16) forKey:@"iconSize"];
}

- (void)columnToggled:(NSButton *)sender
{
  NSMutableArray *shown = [[_viewer visibleListColumns] mutableCopy];
  NSString *column = [[OptionalColumns() objectAtIndex:(NSUInteger)[sender tag]] firstObject];
  if ([sender state] == NSOnState) {
    [shown addObject:column];
  }
  else {
    [shown removeObject:column];
  }
  [_viewer setVisibleListColumns:shown];
  [self changed];
}

- (void)relativeDatesChanged:(NSButton *)sender
{
  [self setList:@([sender state] == NSOnState) forKey:@"useRelativeDates"];
}

- (void)calculateSizesChanged:(NSButton *)sender
{
  [self setList:@([sender state] == NSOnState) forKey:@"calculateAllSizes"];
}

- (void)columnTextSizeChanged:(NSPopUpButton *)sender
{
  [self setColumnDefault:@([sender indexOfSelectedItem] + 10) forKey:ColumnTextSizeKey];
}

- (void)columnIconsChanged:(NSButton *)sender
{
  [self setColumnDefault:@([sender state] == NSOnState) forKey:ColumnShowIconsKey];
}

- (void)columnIconPreviewChanged:(NSButton *)sender
{
  [self setColumnDefault:@([sender state] == NSOnState) forKey:ColumnShowIconPreviewKey];
}

- (void)previewColumnChanged:(NSButton *)sender
{
  [self setColumnDefault:@([sender state] == NSOnState) forKey:ColumnShowPreviewKey];
}

- (void)columnArrangeChanged:(NSPopUpButton *)sender
{
  NSArray *values = Column(Arrangements(NO), 0);
  NSString *arrangement = [values objectAtIndex:(NSUInteger)MAX(0, [sender indexOfSelectedItem])];
  [self setColumnDefault:[ArrangementCodes() objectForKey:arrangement] ?: arrangement
                  forKey:ColumnArrangeByKey];
}

@end
