/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerChrome.h"
#import "GWImageDrawing.h"
#import "GWInspector.h"
#import "GWLayoutHost.h"
#import "GWLocalization.h"
#import "GWLookInsidePreview.h"
#import <GNUstepGUI/GSTheme.h>
#import <GNUstepGUI/GSToolbarView.h>

static NSFont *ChromeFont(void)
{
  return [NSFont systemFontOfSize:11];
}

#pragma mark - Toolbar

/* The identifiers are stored in the user's defaults and never change
 * (S-VIEW-309). */
NSString *const GWToolbarIdentifier = @"GWBrowsingViewerToolbar";
static NSString *const BackForwardItem = @"GWToolbarBackForwardItem";
static NSString *const ViewModeItem = @"GWToolbarViewModeItem";
static NSString *const SearchItem = @"GWToolbarSearchItem";
static NSString *const PathItem = @"GWToolbarPathItem";

/* The pictures at 16 points in 22-point controls (S-VIEW-347). */
static const CGFloat ToolbarControlHeight = 22;
static const CGFloat SegmentWidth = 28;
const CGFloat GWToolbarSearchMaxWidth = 240;
/* The field shrinks to this in the palette and grows to the maximum in a
 * wide window, as in the old application. */
const CGFloat GWToolbarSearchMinWidth = 97;
NSString *const GWToolbarBackForwardLabel = GWLocalizedNoop(@"Back", @"toolbar item");

/* The pictures are the old application's own 16-point TIFFs, drawn at
 * their size (the Action picture is 24 points wide); the palette copies the
 * controls by archiving, which keeps only the name of a picture. */
static NSImage *ToolbarImage(NSString *name)
{
  return [NSImage imageNamed:name];
}

/* The toolbar asks every control to size itself to its picture before it
 * places it, which makes the segments 24 points tall; the controls keep
 * the 22 points of S-VIEW-347. */
@interface GWToolbarSegments : NSSegmentedControl
@end
@implementation GWToolbarSegments
- (void)sizeToFit
{
}
@end

/* The cancel button of GNUstep's search field sees no click while the
 * field editor, which reaches across it, is up, and its own tracking sends
 * no action in the toolbar; the field answers a press on it itself. */
@interface GWToolbarSearchField : NSSearchField
@end
@implementation GWToolbarSearchField
- (BOOL)pointIsOnCancelButton:(NSPoint)point
{
  /* Read from the editor while there is one, so a pointer passing by
   * does not end the typing. */
  NSText *editor = [self currentEditor];
  NSString *text = editor != nil ? [editor string] : [[self cell] stringValue];
  return [text length] > 0 &&
         NSPointInRect(point, [[self cell] cancelButtonRectForBounds:[self bounds]]);
}

- (NSView *)hitTest:(NSPoint)point
{
  NSView *hit = [super hitTest:point];
  if (hit != nil && [self pointIsOnCancelButton:[self convertPoint:point
                                                          fromView:[self superview]]]) {
    return self;
  }
  return hit;
}

- (void)mouseDown:(NSEvent *)event
{
  if ([self pointIsOnCancelButton:[self convertPoint:[event locationInWindow] fromView:nil]]) {
    NSButtonCell *cancel = [[self cell] cancelButtonCell];
    [NSApp sendAction:[cancel action] to:[cancel target] from:self];
    return;
  }
  [super mouseDown:event];
}
@end

@interface GWToolbarButton : NSButton
@property (nonatomic) BOOL opensOnPress;
@end
@implementation GWToolbarButton
- (void)sizeToFit
{
}

/* A button that opens a menu does it when the mouse goes down, and shows
 * pressed while the menu is up (S-VIEW-311). */
- (void)mouseDown:(NSEvent *)event
{
  if (!self.opensOnPress || ![self isEnabled]) {
    [super mouseDown:event];
    return;
  }
  [self highlight:YES];
  [self sendAction:[self action] to:[self target]];
  [self highlight:NO];
}
@end

BOOL GWToolbarActionOpensOnPress(NSString *action)
{
  return [action isEqual:@"showActionMenu:"] || [action isEqual:@"showPathMenu:"];
}

/* The picture buttons: identifier -> label, picture, width, action. */
NSDictionary *GWToolbarButtonSpecs(void)
{
  static NSDictionary *specs;
  if (specs == nil) {
    specs = @{
      @"GWToolbarLookInsideItem" : @[
        GWLocalizedNoop(@"Look Inside", @"toolbar item"), @"GWToolbarLookInside", @57,
        @"lookInside:"
      ],
      @"GWToolbarActionItem" : @[
        GWLocalizedNoop(@"Action", @"toolbar item"), @"GWToolbarAction", @57, @"showActionMenu:"
      ],
      PathItem :
          @[ GWLocalizedNoop(@"Path", @"toolbar item"), @"GWToolbarPath", @44, @"showPathMenu:" ],
      @"GWToolbarNewFolderItem" : @[
        GWLocalizedNoop(@"New Folder", @"toolbar item"), @"GWToolbarNewFolder", @58, @"newFolder:"
      ],
      @"GWToolbarDeleteItem" : @[
        GWLocalizedNoop(@"Delete", @"toolbar item"), @"GWToolbarDelete", @40, @"moveToTrash:"
      ],
      @"GWToolbarGetInfoItem" :
          @[ GWLocalizedNoop(@"Get Info", @"toolbar item"), @"GWToolbarGetInfo", @40, @"getInfo:" ],
      @"GWToolbarEjectItem" : @[
        GWLocalizedNoop(@"Eject", @"toolbar item"), @"GWToolbarEject", @40, @"ejectSelection:"
      ],
      @"GWToolbarConnectItem" : @[
        GWLocalizedNoop(@"Connect", @"toolbar item"), @"GWToolbarConnect", @40, @"connectToServer:"
      ]
    };
  }
  return specs;
}

/* The segments of the two segmented items: picture and action. */
static NSArray *SegmentSpecs(NSString *identifier)
{
  if ([identifier isEqual:BackForwardItem]) {
    return @[
      @[ GWLocalizedNoop(@"Back", @"toolbar segment"), @"GWToolbarBack", @"goBack:" ],
      @[ GWLocalizedNoop(@"Forward", @"toolbar segment"), @"GWToolbarForward", @"goForward:" ]
    ];
  }
  return @[
    @[ GWLocalizedNoop(@"Icons", @"toolbar segment"), @"GWToolbarIconView", @"viewAsIcons:" ],
    @[ GWLocalizedNoop(@"List", @"toolbar segment"), @"GWToolbarListView", @"viewAsList:" ],
    @[ GWLocalizedNoop(@"Columns", @"toolbar segment"), @"GWToolbarColumnView", @"viewAsColumns:" ],
    @[ GWLocalizedNoop(@"Item Flow", @"toolbar segment"), @"GWToolbarItemFlowView", @"viewAsFlow:" ]
  ];
}

/* Back and Forward, view mode, Look Inside, Action, then Search at the
 * right, the middle ones centred between flexible spaces (S-VIEW-309). */
NSArray *GWToolbarDefaultIdentifiers(void)
{
  return @[
    BackForwardItem, NSToolbarFlexibleSpaceItemIdentifier, ViewModeItem, @"GWToolbarLookInsideItem",
    @"GWToolbarActionItem", NSToolbarFlexibleSpaceItemIdentifier, SearchItem
  ];
}

/* The order of the palette. */
NSArray *GWToolbarAllowedIdentifiers(void)
{
  return @[
    BackForwardItem, PathItem, ViewModeItem, @"GWToolbarActionItem", @"GWToolbarEjectItem",
    NSToolbarCustomizeToolbarItemIdentifier, @"GWToolbarNewFolderItem", @"GWToolbarDeleteItem",
    @"GWToolbarConnectItem", @"GWToolbarGetInfoItem", SearchItem, @"GWToolbarLookInsideItem",
    NSToolbarSeparatorItemIdentifier, NSToolbarSpaceItemIdentifier,
    NSToolbarFlexibleSpaceItemIdentifier
  ];
}

/* The delegate of its search field, for Escape. */
@interface GWToolbar () <NSTextFieldDelegate>
@end

void GWWarmToolbarImages(void)
{
  NSMutableArray *images = [NSMutableArray array];
  for (NSArray *spec in [GWToolbarButtonSpecs() allValues]) {
    NSImage *image = ToolbarImage([spec objectAtIndex:1]);
    if (image != nil) {
      [images addObject:image];
    }
  }
  for (NSString *identifier in @[ BackForwardItem, ViewModeItem ]) {
    for (NSArray *segment in SegmentSpecs(identifier)) {
      NSImage *image = ToolbarImage([segment objectAtIndex:1]);
      if (image != nil) {
        [images addObject:image];
      }
    }
  }
  GWDrawImagesOnce(images);
}

@implementation GWToolbar {
  NSToolbar *_toolbar;
  /* The toolkit's palette window while it customizes this toolbar. */
  NSWindow *_palette;
}

- (instancetype)init
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  /* One identifier for every browsing window, so the toolkit keeps their
   * configurations alike and stores it once (S-VIEW-309). */
  _toolbar = [[NSToolbar alloc] initWithIdentifier:GWToolbarIdentifier];
  /* Before the delegate: setting the delegate loads the stored
   * configuration, which keeps the user's display mode. */
  [_toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
  [_toolbar setDelegate:self];
  [_toolbar setAllowsUserCustomization:YES];
  [_toolbar setAutosavesConfiguration:YES];
  return self;
}

- (NSToolbar *)toolbar
{
  return _toolbar;
}

#pragma mark Delegate

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return GWToolbarDefaultIdentifiers();
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return GWToolbarAllowedIdentifiers();
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)inserted
{
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
  NSArray *spec = [GWToolbarButtonSpecs() objectForKey:identifier];
  NSView *view = nil;
  NSString *label = nil;
  NSString *paletteLabel = nil;
  if (spec != nil) {
    NSButton *button = [[GWToolbarButton alloc]
        initWithFrame:NSMakeRect(0, 0, [[spec objectAtIndex:2] doubleValue], ToolbarControlHeight)];
    [button setBezelStyle:NSTexturedRoundedBezelStyle];
    [button setTitle:@""];
    [button setImage:ToolbarImage([spec objectAtIndex:1])];
    [button setImagePosition:NSImageOnly];
    [button setTarget:self];
    [button setAction:@selector(buttonClicked:)];
    ((GWToolbarButton *)button).opensOnPress = GWToolbarActionOpensOnPress([spec objectAtIndex:3]);
    view = button;
    label = GWLocalizedKey([spec objectAtIndex:0]);
  }
  else if ([identifier isEqual:BackForwardItem] || [identifier isEqual:ViewModeItem]) {
    NSArray *segments = SegmentSpecs(identifier);
    NSSegmentedControl *control = [[GWToolbarSegments alloc]
        initWithFrame:NSMakeRect(0, 0, SegmentWidth * [segments count], ToolbarControlHeight)];
    [control setSegmentCount:[segments count]];
    for (NSUInteger i = 0; i < [segments count]; i++) {
      [control setWidth:SegmentWidth forSegment:i];
      [control setLabel:@"" forSegment:i];
      [control setImage:ToolbarImage([[segments objectAtIndex:i] objectAtIndex:1]) forSegment:i];
    }
    if ([identifier isEqual:BackForwardItem]) {
      [[control cell] setTrackingMode:NSSegmentSwitchTrackingMomentary];
    }
    [control setTarget:self];
    [control setAction:@selector(segmentClicked:)];
    view = control;
    label = [identifier isEqual:BackForwardItem] ? GWLocalizedKey(GWToolbarBackForwardLabel)
                                                 : GWLocalized(@"View", @"toolbar item");
    if ([identifier isEqual:BackForwardItem]) {
      paletteLabel = GWLocalized(@"Back/Forward", @"toolbar item in the palette");
    }
  }
  else if ([identifier isEqual:SearchItem]) {
    NSSearchField *search = [[GWToolbarSearchField alloc]
        initWithFrame:NSMakeRect(0, 0, GWToolbarSearchMaxWidth, ToolbarControlHeight)];
    [[search cell] setPlaceholderString:GWLocalized(@"Search", @"toolbar item")];
    /* The cell sends its action on every key; the window pauses before
     * searching (Q-C-0171). */
    [search setTarget:self];
    [search setAction:@selector(searchFieldChanged:)];
    [search setDelegate:self];
    /* The toolkit's cancel button empties only the cell, and the text still
     * being edited comes back when the field is read. */
    NSButtonCell *cancel = [[search cell] cancelButtonCell];
    [cancel setTarget:self];
    [cancel setAction:@selector(cancelSearch:)];
    view = search;
    label = GWLocalized(@"Search", @"toolbar item");
  }
  else if (![identifier isEqual:NSToolbarCustomizeToolbarItemIdentifier] &&
           ![identifier isEqual:NSToolbarSeparatorItemIdentifier] &&
           ![identifier isEqual:NSToolbarSpaceItemIdentifier] &&
           ![identifier isEqual:NSToolbarFlexibleSpaceItemIdentifier]) {
    return nil;
  }
  if (view != nil) {
    [item setView:view];
    NSSize size = [view frame].size;
    [item setMaxSize:size];
    size.width = [identifier isEqual:SearchItem] ? GWToolbarSearchMinWidth : size.width;
    [item setMinSize:size];
    [item setLabel:label];
    /* A label wider than the control would widen the item, so the window
     * says "Back" where the palette says "Back/Forward". */
    [item setPaletteLabel:paletteLabel != nil ? paletteLabel : label];
  }
  return item;
}

#pragma mark Actions

- (BOOL)enabledForAction:(SEL)action
{
  /* The window answers for what it handles, so a window behind another
   * still shows its own state; the rest goes the menus' way (S-VIEW-310). */
  if ([(id)_validator respondsToSelector:action]) {
    return [_validator validateToolbarAction:action];
  }
  return [NSApp targetForAction:action to:nil from:self] != nil;
}

- (void)buttonClicked:(NSButton *)sender
{
  SEL action = [self actionOfButton:sender];
  if (action != NULL) {
    [NSApp sendAction:action
                   to:[(id)_validator respondsToSelector:action] ? _validator : nil
                 from:sender];
  }
}

- (void)segmentClicked:(NSSegmentedControl *)sender
{
  NSString *identifier = [self identifierOfView:sender];
  NSArray *spec = [SegmentSpecs(identifier) objectAtIndex:(NSUInteger)[sender selectedSegment]];
  [NSApp sendAction:NSSelectorFromString([spec objectAtIndex:2]) to:_validator from:self];
}

- (void)searchFieldChanged:(id)sender
{
  /* The text is read from the field itself (S-VIEW-311). */
  [_validator searchFieldChanged:[[self searchField] stringValue]];
}

- (void)cancelSearch:(id)sender
{
  [_validator searchFieldCancelled];
}

/* The text system names Escape cancelOperation: or, by GNUstep's default
 * bindings, complete:; the search field offers no completion. */
- (BOOL)control:(NSControl *)control
               textView:(NSTextView *)textView
    doCommandBySelector:(SEL)command
{
  if (control != [self searchField] || !(sel_isEqual(command, @selector(cancelOperation:)) ||
                                         sel_isEqual(command, @selector(complete:)))) {
    return NO;
  }
  [_validator searchFieldCancelled];
  return YES;
}

#pragma mark Items

/* The identifier of the item that shows view. */
- (NSString *)identifierOfView:(NSView *)view
{
  for (NSToolbarItem *item in [_toolbar items]) {
    if ([item view] == view) {
      return [item itemIdentifier];
    }
  }
  return nil;
}

- (SEL)actionOfButton:(NSButton *)button
{
  NSString *name =
      [[GWToolbarButtonSpecs() objectForKey:[self identifierOfView:button]] lastObject];
  return name != nil ? NSSelectorFromString(name) : NULL;
}

- (NSView *)viewOfItem:(NSString *)identifier
{
  for (NSToolbarItem *item in [_toolbar items]) {
    if ([[item itemIdentifier] isEqual:identifier]) {
      return [item view];
    }
  }
  return nil;
}

- (NSTextField *)searchField
{
  return (NSTextField *)[self viewOfItem:SearchItem];
}

- (void)setShown:(BOOL)shown
{
  if ([_toolbar isVisible] != shown) {
    [_toolbar setVisible:shown];
  }
}

- (BOOL)isCustomizing
{
  return [_toolbar customizationPaletteIsRunning];
}

- (void)customize
{
  if ([self isCustomizing]) {
    return;
  }
  /* The toolkit hands out no reference to its palette; it is the window
   * that opening it adds. */
  NSArray *before = [NSApp windows];
  [_toolbar runCustomizationPalette:nil];
  for (NSWindow *window in [NSApp windows]) {
    if (![before containsObject:window] && [window isVisible]) {
      _palette = window;
    }
  }
  if (_palette != nil) {
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(paletteWillClose:)
                                                 name:NSWindowWillCloseNotification
                                               object:_palette];
  }
}

- (void)paletteWillClose:(NSNotification *)note
{
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSWindowWillCloseNotification
                                                object:_palette];
  _palette = nil;
}

- (void)endCustomizing
{
  /* The palette keeps an unretained pointer to the toolbar and, when it
   * closes, tells that toolbar so; closed after the toolbar is freed, it
   * writes into freed memory and the application dies. */
  [_palette close];
}

/* The toolbar is freed with this object, whatever freed the window. */
- (void)dealloc
{
  [self endCustomizing];
}

- (void)selectViewAction:(SEL)action
{
  NSArray *segments = SegmentSpecs(ViewModeItem);
  for (NSUInteger i = 0; i < [segments count]; i++) {
    NSSegmentedControl *control = (NSSegmentedControl *)[self viewOfItem:ViewModeItem];
    NSInteger before = [control selectedSegment];
    if ([[[segments objectAtIndex:i] lastObject] isEqual:NSStringFromSelector(action)] &&
        before != (NSInteger)i) {
      /* A segment that is not enabled is not selected, and the toolkit
       * leaves drawing a new selection to its caller. */
      [control setSelectedSegment:(NSInteger)i];
      [control setNeedsDisplay:[control selectedSegment] != before];
    }
  }
}

/* Asked after every change of the selection: a control is told only what
 * is new to it, since the toolkit draws a control again for every word it
 * is told, the same word included (S-VIEW-436). */
- (void)validateItems
{
  for (NSToolbarItem *item in [_toolbar items]) {
    NSView *view = [item view];
    if ([view isKindOfClass:[NSSegmentedControl class]]) {
      NSArray *segments = SegmentSpecs([item itemIdentifier]);
      NSSegmentedControl *control = (NSSegmentedControl *)view;
      for (NSUInteger i = 0; i < [segments count]; i++) {
        BOOL enabled = [self
            enabledForAction:NSSelectorFromString([[segments objectAtIndex:i] objectAtIndex:2])];
        if (enabled != [control isEnabledForSegment:(NSInteger)i]) {
          [control setEnabled:enabled forSegment:(NSInteger)i];
          [control setNeedsDisplay:YES];
        }
      }
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      SEL action = [self actionOfButton:(NSButton *)view];
      BOOL enabled = action != NULL && [self enabledForAction:action];
      if (enabled != [(NSButton *)view isEnabled]) {
        [(NSButton *)view setEnabled:enabled];
      }
    }
  }
}

/* The controls left to right: label, enabled, frame in the window.  A
 * segmented Back and Forward is two, the view control one. */
- (NSArray *)itemDescriptions
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSToolbarItem *item in [_toolbar items]) {
    NSView *view = [item view];
    if ([view window] == nil) {
      continue;
    }
    NSRect frame = [view convertRect:[view bounds] toView:nil];
    if ([view isKindOfClass:[NSSegmentedControl class]]) {
      NSSegmentedControl *control = (NSSegmentedControl *)view;
      NSArray *segments = SegmentSpecs([item itemIdentifier]);
      BOOL whole = [[item itemIdentifier] isEqual:ViewModeItem];
      BOOL any = NO;
      for (NSInteger i = 0; i < [control segmentCount]; i++) {
        any = any || [control isEnabledForSegment:i];
        if (!whole) {
          NSRect part = NSMakeRect(NSMinX(frame) + SegmentWidth * i, NSMinY(frame), SegmentWidth,
                                   NSHeight(frame));
          [items addObject:@{
            @"label" : GWLocalizedKey([[segments objectAtIndex:(NSUInteger)i] objectAtIndex:0]),
            @"enabled" : @([control isEnabledForSegment:i]),
            @"frame" : [NSValue valueWithRect:part]
          }];
        }
      }
      if (whole) {
        [items addObject:@{
          @"label" : GWLocalized(@"View", @"toolbar item"),
          @"enabled" : @(any),
          @"frame" : [NSValue valueWithRect:frame]
        }];
      }
    }
    else if ([view isKindOfClass:[NSControl class]]) {
      [items addObject:@{
        @"label" : [item label],
        @"enabled" : @([(NSControl *)view isEnabled]),
        @"frame" : [NSValue valueWithRect:frame]
      }];
    }
  }
  return items;
}

@end

NSRect GWSplitSidebarAndSearchBar(NSRect area, CGFloat sidebarWidth, CGFloat barHeight,
                                  NSRect *sidebar, NSRect *bar)
{
  *sidebar = NSMakeRect(NSMinX(area), NSMinY(area), sidebarWidth, NSHeight(area));
  area.origin.x += sidebarWidth;
  area.size.width -= sidebarWidth;
  *bar = NSMakeRect(NSMinX(area), NSMaxY(area) - barHeight, NSWidth(area), barHeight);
  area.size.height -= barHeight;
  return area;
}

#pragma mark - Status bar

static NSNumber *FreeSizeOfFolder(NSString *folder)
{
  return [[[NSFileManager defaultManager] attributesOfFileSystemForPath:folder error:NULL]
      objectForKey:NSFileSystemFreeSize];
}

static NSString *StatusText(NSUInteger count, NSUInteger selected, NSNumber *free)
{
  NSString *text =
      selected > 0 ? [NSString stringWithFormat:GWLocalized(@"%lu of %lu selected", @"status bar"),
                                                (unsigned long)selected, (unsigned long)count]
                   : GWItemCountText(count);
  if (free != nil) {
    text = [text
        stringByAppendingFormat:GWLocalized(@", %@ available", @"status bar: after the item count"),
                                GWSizeText([free unsignedLongLongValue])];
  }
  return text;
}

@implementation GWStatusBar {
  NSString *_folder;
  NSNumber *_free;
  NSUInteger _count;
  NSUInteger _selected;
  BOOL _reading;
  NSTimeInterval _readAt;
}

/* How old the free space shown may get while nothing changes in the folder. */
static const NSTimeInterval FreeSizeAge = 2.0;

+ (NSString *)textForResultCount:(NSUInteger)count selected:(NSUInteger)selected
{
  if (selected > 0) {
    return [NSString stringWithFormat:GWLocalized(@"%lu of %lu selected", @"status bar"),
                                      (unsigned long)selected, (unsigned long)count];
  }
  return GWResultCountText(count);
}

+ (NSString *)textForCount:(NSUInteger)count selected:(NSUInteger)selected folder:(NSString *)folder
{
  return StatusText(count, selected, FreeSizeOfFolder(folder));
}

- (void)showCount:(NSUInteger)count selected:(NSUInteger)selected folder:(NSString *)folder
{
  _selected = selected;
  /* Free space is read off the main thread, so a disk that stops answering
   * leaves the window usable; another folder shows none until it is read. */
  BOOL fresh = _free == nil || count != _count;
  _count = count;
  if (![folder isEqualToString:_folder]) {
    _folder = [folder copy];
    _free = nil;
    fresh = YES;
  }
  /* Asked again when the folder's items changed, and after a while: a
   * selection that moves does not start a read for every step. */
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (!_reading && (fresh || now - _readAt > FreeSizeAge)) {
    _readAt = now;
    [self readFreeSize];
  }
  [self setText:StatusText(_count, _selected, _free)];
}

- (void)showResultCount:(NSUInteger)count selected:(NSUInteger)selected
{
  _folder = nil;
  _free = nil;
  [self setText:[GWStatusBar textForResultCount:count selected:selected]];
}

- (void)showLoading
{
  [self setText:GWLocalized(@"Loading...", @"status bar")];
}

/* The view is not the thread's target: the last reference to it must
 * never go on the worker, which a closing window can leave it holding. */
- (void)readFreeSize
{
  _reading = YES;
  NSString *folder = _folder;
  NSMutableArray *result = [NSMutableArray arrayWithObject:folder];
  GWDetach(
      ^{
        [result addObject:FreeSizeOfFolder(folder) ?: [NSNull null]];
      },
      ^{
        [self freeSizeRead:result];
      });
}

- (void)freeSizeRead:(NSArray *)result
{
  _reading = NO;
  if (_folder == nil) {
    /* The line shows search results now. */
    return;
  }
  if (![[result objectAtIndex:0] isEqualToString:_folder]) {
    /* The window moved on to another folder while this one was read. */
    [self readFreeSize];
    return;
  }
  id free = [result objectAtIndex:1];
  _free = free == [NSNull null] ? nil : free;
  [self setText:StatusText(_count, _selected, _free)];
}

- (void)setText:(NSString *)text
{
  if (![text isEqualToString:_text]) {
    _text = [text copy];
    [self setNeedsDisplay:YES];
  }
}

- (void)drawRect:(NSRect)dirty
{
  /* The toolbar's own gradient, as in the old application (S-VIEW-348). */
  [[GSTheme theme] drawToolbarRect:dirty frame:[self bounds] borderMask:GSToolbarViewTopBorder];
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  NSDictionary *attributes =
      @{ NSFontAttributeName : ChromeFont(), NSParagraphStyleAttributeName : centred };
  CGFloat height = [_text sizeWithAttributes:attributes].height;
  [_text drawInRect:NSMakeRect(0, floor((NSHeight([self bounds]) - 1 - height) / 2),
                               NSWidth([self bounds]), height)
      withAttributes:attributes];
}

@end

#pragma mark - Trash header

/* Measured on the old application's Trash window. */
const CGFloat GWTrashHeaderHeight = 29;
static const CGFloat TrashTitleX = 8;
static const CGFloat EmptyButtonWidth = 64;
static const CGFloat EmptyButtonHeight = 22;
static const CGFloat EmptyButtonRightInset = 9;

@implementation GWTrashHeader {
  NSButton *_empty;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _empty = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_empty setTitle:GWLocalized(@"Empty", @"button of the Trash bar")];
    [_empty setBezelStyle:NSRoundedBezelStyle];
    [_empty setFont:ChromeFont()];
    [_empty setAction:@selector(emptyTrash:)];
    [self addSubview:_empty];
  }
  return self;
}

- (void)setEmptyEnabled:(BOOL)enabled
{
  [_empty setEnabled:enabled];
}

- (void)setFrame:(NSRect)frame
{
  [super setFrame:frame];
  [_empty setFrame:NSMakeRect(NSWidth(frame) - EmptyButtonRightInset - EmptyButtonWidth, 2,
                              EmptyButtonWidth, EmptyButtonHeight)];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(dirty);
  [[NSColor colorWithCalibratedWhite:0.33 alpha:1] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth([self bounds]), 1));
  NSDictionary *attributes = @{ NSFontAttributeName : [NSFont boldSystemFontOfSize:11] };
  NSString *title = GWLocalized(@"Trash", @"title of the Trash bar");
  CGFloat height = [title sizeWithAttributes:attributes].height;
  [title drawAtPoint:NSMakePoint(TrashTitleX, floor((NSHeight([self bounds]) - height) / 2))
      withAttributes:attributes];
}

@end

#pragma mark - Preview pane

@implementation GWPreviewPane {
  /* (T-035) The compact preview of Look Inside, built for one frame
   * (S-LOOK-200, S-LOOK-202), and the button to the Info window. */
  NSView *_preview;
  NSButton *_moreInfo;
  NSUInteger _count;
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)setItem:(GWItem *)item
{
  [self setItems:item != nil ? @[ item ] : @[]];
}

- (void)setItems:(NSArray *)items
{
  GWItem *item = [items count] == 1 ? [items firstObject] : nil;
  BOOL same = _count == [items count] &&
              (item == nil ? _item == nil : [item.path isEqualToString:_item.path]);
  _item = item;
  _count = [items count];
  if (!same) {
    [self rebuild];
  }
}

- (void)setFrameSize:(NSSize)size
{
  BOOL changed = !NSEqualSizes(size, [self frame].size);
  [super setFrameSize:size];
  if (changed) {
    [self rebuild];
  }
}

- (void)setHidden:(BOOL)hidden
{
  BOOL showing = [self isHidden] && !hidden;
  [super setHidden:hidden];
  if (showing) {
    [self rebuild];
  }
}

- (void)rebuild
{
  [_preview removeFromSuperview];
  _preview = nil;
  if ([self isHidden]) {
    /* A hidden pane builds nothing; it is built when it shows. */
    return;
  }
  if (_moreInfo == nil) {
    _moreInfo = [[NSButton alloc] initWithFrame:NSZeroRect];
    [_moreInfo setTitle:GWLocalized(@"More Info...", @"button of the preview pane")];
    [_moreInfo setFont:ChromeFont()];
    [_moreInfo setBezelStyle:NSRoundedBezelStyle];
    [_moreInfo setTarget:self];
    [_moreInfo setAction:@selector(moreInfo:)];
    [_moreInfo sizeToFit];
    [self addSubview:_moreInfo];
  }
  NSRect bounds = [self bounds];
  NSSize button = [_moreInfo frame].size;
  [_moreInfo setFrameOrigin:NSMakePoint(floor((NSWidth(bounds) - button.width) / 2),
                                        NSHeight(bounds) - button.height - 8)];
  [_moreInfo setHidden:_item == nil];
  if (_item != nil && NSHeight(bounds) > button.height + 40) {
    NSRect area = NSMakeRect(1, 0, NSWidth(bounds) - 1, NSHeight(bounds) - button.height - 16);
    _preview = [GWLookInsidePreview viewForPath:_item.path frame:area style:GWPreviewStyleCompact];
    if (_preview != nil) {
      [self addSubview:_preview];
    }
  }
  [self setNeedsDisplay:YES];
}

- (void)moreInfo:(id)sender
{
  if (_item != nil) {
    [[GWInspector sharedInspector] showInfoForPaths:@[ _item.path ]];
  }
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor colorWithCalibratedWhite:0.96 alpha:1] set];
  NSRectFill(dirty);
  [[NSColor grayColor] set];
  NSRectFill(NSMakeRect(0, 0, 1, NSHeight([self bounds])));
  if (_count < 2) {
    return;
  }
  /* Several items get no preview, only their count. */
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:NSCenterTextAlignment];
  NSString *text =
      [NSString stringWithFormat:GWLocalized(@"%lu items", @"preview pane"), (unsigned long)_count];
  [text drawInRect:NSMakeRect(8, floor(NSHeight([self bounds]) / 2) - 8,
                              NSWidth([self bounds]) - 16, 18)
      withAttributes:@{
        NSFontAttributeName : ChromeFont(),
        NSParagraphStyleAttributeName : centred
      }];
}

@end
