/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWConnectToServerPanel.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"
#import "GWServerStore.h"

/* The favorite servers show this many rows before they scroll. */
static const CGFloat FavoritesListHeight = 128;
/* The clock face of the recent servers button. */
static const CGFloat ClockSide = 14;

/* Escape closes the window, as Cancel would in a dialog.  It is caught
 * before the address field sees it, whose editor would take it for word
 * completion. */
@interface GWConnectToServerWindow : NSPanel
@end

@implementation GWConnectToServerWindow
- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSKeyDown && [[event charactersIgnoringModifiers] isEqual:@"\e"] &&
      ([event modifierFlags] & NSDeviceIndependentModifierFlagsMask) == 0) {
    [self performClose:self];
    return;
  }
  [super sendEvent:event];
}

- (BOOL)canBecomeKeyWindow
{
  return YES;
}
@end

static NSTextField *Label(NSString *text, NSRect frame)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [label setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  [label setAlignment:NSLeftTextAlignment];
  return label;
}

/* A push button as wide as its title needs, but no narrower than the
 * minimum, so the title keeps its room on both sides. */
static NSButton *PushButton(NSString *title, id target, SEL action)
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
  NSFont *font = [NSFont systemFontOfSize:GWMetricsSystemFontSize];
  CGFloat text = [title sizeWithAttributes:@{ NSFontAttributeName : font }].width;
  [button setTitle:title];
  [button setFont:font];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:target];
  [button setAction:action];
  [button setFrameSize:NSMakeSize(MAX(GWMetricsButtonMinWidth,
                                      ceil(text + 2 * GWMetricsContentSideMargin)),
                                  GWMetricsButtonHeight)];
  return button;
}

/* A clock face: the recent servers are the ones used last. */
static NSImage *ClockPicture(void)
{
  NSImage *clock = [[NSImage alloc] initWithSize:NSMakeSize(ClockSide, ClockSide)];
  NSRect face = NSInsetRect(NSMakeRect(0, 0, ClockSide, ClockSide), 1, 1);
  NSBezierPath *hands = [NSBezierPath bezierPath];
  [clock lockFocus];
  [[NSColor darkGrayColor] set];
  NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:face];
  [ring setLineWidth:1.2];
  [ring stroke];
  [hands moveToPoint:NSMakePoint(NSMidX(face), NSMaxY(face) - 3)];
  [hands lineToPoint:NSMakePoint(NSMidX(face), NSMidY(face))];
  [hands lineToPoint:NSMakePoint(NSMaxX(face) - 3.5, NSMidY(face))];
  [hands setLineWidth:1.2];
  [hands stroke];
  [clock unlockFocus];
  return clock;
}

@interface GWConnectToServerPanel () <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate>
@end

@implementation GWConnectToServerPanel {
  GWServerStore *_store;
  NSTextField *_field;
  NSButton *_plus;
  NSPopUpButton *_recent;
  NSTableView *_favorites;
  NSButton *_remove;
  NSButton *_browse;
  NSButton *_connect;
}

+ (instancetype)sharedPanel
{
  static GWConnectToServerPanel *shared;
  if (shared == nil) {
    shared = [[GWConnectToServerPanel alloc] initWithStore:[GWServerStore sharedStore]];
  }
  return shared;
}

- (instancetype)initWithStore:(GWServerStore *)store
{
  CGFloat width = GWMetricsWindowMinWidth;
  CGFloat height = GWMetricsContentTopMargin + GWMetricsLabelHeight + GWMetricsLabelGap +
                   GWMetricsTextFieldHeight + GWMetricsControlGap + GWMetricsLabelHeight +
                   GWMetricsLabelGap + FavoritesListHeight + GWMetricsGroupGap +
                   GWMetricsButtonHeight + GWMetricsContentBottomMargin;
  NSPanel *window =
      [[GWConnectToServerWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                                 styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:YES];
  self = [super initWithWindow:window];
  if (self != nil) {
    _store = store;
    [window setTitle:GWLocalized(@"Connect to Server", @"window title")];
    [window setFloatingPanel:NO];
    [window setHidesOnDeactivate:NO];
    [window setReleasedWhenClosed:NO];
    [window setDelegate:self];
    [self buildIn:[window contentView] width:width height:height];
  }
  return self;
}

/* Top to bottom: the address and its buttons, the favorites, the buttons
 * of the window (the alternate at the left, the default at the right). */
- (void)buildIn:(NSView *)content width:(CGFloat)width height:(CGFloat)height
{
  CGFloat left = GWMetricsContentSideMargin;
  CGFloat right = width - GWMetricsContentSideMargin;
  CGFloat side = GWMetricsTextFieldHeight;
  CGFloat y = height - GWMetricsContentTopMargin - GWMetricsLabelHeight;
  NSScrollView *scroll;
  NSTableColumn *column;

  [content addSubview:Label(GWLocalized(@"Server Address:", @"label"),
                            NSMakeRect(left, y, right - left, GWMetricsLabelHeight))];
  y -= GWMetricsLabelGap + GWMetricsTextFieldHeight;
  _recent = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(right - side, y, side, side)
                                       pullsDown:YES];
  _plus = [[NSButton alloc]
      initWithFrame:NSMakeRect(right - side - GWMetricsLabelGap - side, y, side, side)];
  _field = [[NSTextField alloc]
      initWithFrame:NSMakeRect(left, y, NSMinX([_plus frame]) - GWMetricsButtonSpacing - left,
                               GWMetricsTextFieldHeight)];
  [_field setEditable:YES];
  [_field setBezeled:YES];
  [_field setFont:[NSFont systemFontOfSize:GWMetricsSystemFontSize]];
  [_field setTarget:self];
  [_field setAction:@selector(connect:)];
  [content addSubview:_field];
  [_plus setTitle:@"+"];
  [_plus setBezelStyle:NSRegularSquareBezelStyle];
  [_plus setTarget:self];
  [_plus setAction:@selector(addFavorite:)];
  [_plus setToolTip:GWLocalized(@"Add to Favorite Servers", @"tooltip")];
  [content addSubview:_plus];
  [_recent setBezelStyle:NSRegularSquareBezelStyle];
  [_recent setTarget:self];
  [_recent setAction:@selector(pickRecent:)];
  [_recent setToolTip:GWLocalized(@"Recent Servers", @"tooltip")];
  [content addSubview:_recent];

  y -= GWMetricsControlGap + GWMetricsLabelHeight;
  [content addSubview:Label(GWLocalized(@"Favorite Servers:", @"label"),
                            NSMakeRect(left, y, right - left, GWMetricsLabelHeight))];
  y -= GWMetricsLabelGap + FavoritesListHeight;
  scroll =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(left, y, right - left, FavoritesListHeight)];
  [scroll setBorderType:NSBezelBorder];
  [scroll setHasVerticalScroller:YES];
  [scroll setAutohidesScrollers:YES];
  _favorites = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
  column = [[NSTableColumn alloc] initWithIdentifier:@"address"];
  [column setWidth:NSWidth([[scroll contentView] bounds])];
  [column setEditable:NO];
  [_favorites addTableColumn:column];
  [_favorites setHeaderView:nil];
  [_favorites setAllowsMultipleSelection:YES];
  [_favorites setDataSource:self];
  [_favorites setDelegate:self];
  [_favorites setTarget:self];
  [_favorites setDoubleAction:@selector(connectFavorite:)];
  [scroll setDocumentView:_favorites];
  [content addSubview:scroll];

  y = GWMetricsContentBottomMargin;
  _remove = PushButton(GWLocalized(@"Remove", @"button"), self, @selector(removeFavorite:));
  [_remove setFrameOrigin:NSMakePoint(left, y)];
  [content addSubview:_remove];
  _connect = PushButton(GWLocalized(@"Connect", @"button"), self, @selector(connect:));
  [_connect setKeyEquivalent:@"\r"];
  [_connect setFrameOrigin:NSMakePoint(right - NSWidth([_connect frame]), y)];
  [content addSubview:_connect];
  _browse = PushButton(GWLocalized(@"Browse", @"button"), self, @selector(browse:));
  [_browse setFrameOrigin:NSMakePoint(NSMinX([_connect frame]) - GWMetricsButtonSpacing -
                                          NSWidth([_browse frame]),
                                      y)];
  [content addSubview:_browse];
}

- (void)reloadLists
{
  NSArray *recent = [_store recentServers];
  NSMenuItem *title;

  [_recent removeAllItems];
  [_recent addItemWithTitle:@""];
  title = (NSMenuItem *)[_recent itemAtIndex:0];
  [title setImage:ClockPicture()];
  for (NSString *address in recent) {
    [_recent addItemWithTitle:address];
    [[_recent lastItem] setRepresentedObject:address];
  }
  if ([recent count] > 0) {
    [[_recent menu] addItem:[NSMenuItem separatorItem]];
    [_recent addItemWithTitle:GWLocalized(@"Clear Recent Servers", @"menu item")];
    [[_recent lastItem] setTag:1];
  }
  [_recent setEnabled:[recent count] > 0];
  [_favorites reloadData];
  [_remove setEnabled:[_favorites numberOfSelectedRows] > 0];
}

- (void)showWithAddress:(NSString *)text
{
  NSWindow *window = [self window];
  BOOL shown = [window isVisible];

  [self reloadLists];
  if (text != nil || !shown) {
    [_field setStringValue:text ?: [[_store recentServers] firstObject] ?: @"sftp://"];
  }
  if (!shown) {
    GWPlacePanelBelowMenuBar(window);
  }
  [window makeKeyAndOrderFront:nil];
  [window makeFirstResponder:_field];
  [_field selectText:nil];
}

- (NSString *)address
{
  return [_field stringValue];
}

- (void)setAddress:(NSString *)text
{
  [_field setStringValue:text ?: @""];
}

#pragma mark Actions

/* The address written the one way, or nil after saying why it cannot be
 * used. */
- (NSString *)usableAddress
{
  NSString *error = nil;
  NSString *address = GWNormalizedServerAddress([_field stringValue], &error);
  if (address == nil) {
    NSRunAlertPanel(GWLocalized(@"Connect to Server", @"window title"), @"%@",
                    GWLocalized(@"OK", @"button"), nil, nil,
                    error ?: GWLocalized(@"The address names no server.", @"alert"));
  }
  return address;
}

- (void)connect:(id)sender
{
  NSString *address = [self usableAddress];
  if (address == nil) {
    return;
  }
  [[self window] orderOut:nil];
  if (_connectHandler != nil) {
    _connectHandler(address);
  }
}

- (void)connectFavorite:(id)sender
{
  NSInteger row = [_favorites clickedRow];
  NSArray *favorites = [_store favoriteServers];
  if (row >= 0 && row < (NSInteger)[favorites count]) {
    [_field setStringValue:[favorites objectAtIndex:(NSUInteger)row]];
    [self connect:sender];
  }
}

- (void)browse:(id)sender
{
  if (_browseHandler != nil) {
    _browseHandler();
  }
}

- (void)addFavorite:(id)sender
{
  NSString *address = [self usableAddress];
  if (address == nil) {
    return;
  }
  [_store addFavorite:address];
  [self reloadLists];
  [_favorites selectRowIndexes:[NSIndexSet indexSetWithIndex:[[_store favoriteServers]
                                                                 indexOfObject:address]]
          byExtendingSelection:NO];
}

- (void)removeFavorite:(id)sender
{
  NSArray *favorites = [_store favoriteServers];
  NSIndexSet *rows = [_favorites selectedRowIndexes];
  NSMutableArray *gone = [NSMutableArray array];
  NSUInteger row;

  for (row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex:row]) {
    if (row < [favorites count]) {
      [gone addObject:[favorites objectAtIndex:row]];
    }
  }
  [_store removeFavorites:gone];
  [_favorites deselectAll:nil];
  [self reloadLists];
}

- (void)pickRecent:(id)sender
{
  NSMenuItem *item = (NSMenuItem *)[_recent selectedItem];
  if ([item tag] == 1) {
    [_store clearRecentServers];
    [self reloadLists];
    return;
  }
  if ([item representedObject] != nil) {
    [_field setStringValue:[item representedObject]];
  }
}

#pragma mark The favorites list

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[[_store favoriteServers] count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  NSArray *favorites = [_store favoriteServers];
  return row >= 0 && row < (NSInteger)[favorites count] ? [favorites objectAtIndex:(NSUInteger)row]
                                                        : nil;
}

- (void)tableViewSelectionDidChange:(NSNotification *)note
{
  NSInteger row = [_favorites selectedRow];
  NSArray *favorites = [_store favoriteServers];
  [_remove setEnabled:[_favorites numberOfSelectedRows] > 0];
  if ([_favorites numberOfSelectedRows] == 1 && row >= 0 && row < (NSInteger)[favorites count]) {
    [_field setStringValue:[favorites objectAtIndex:(NSUInteger)row]];
  }
}

@end
