/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreferencesWindow.h"
#import "GWDesktopBackground.h"
#import "GWWindowPlace.h"
#import <GWCore/GWCore.h>

static const CGFloat Margin = 16;
static const CGFloat Indent = 20;
static const CGFloat LineGap = 8;
static const CGFloat PaneWidth = 396;
/* Where the pane shown last is kept (S-PREF-002). */
static NSString *const LastPaneKey = @"WorkspacePreferencesPane";

/* Under the lowest row of every pane, so all panes end alike (S-PREF-001). */
static const CGFloat BottomMargin = 20;

/* The toolkit lays out a pictured toolbar item this wide at least, and
 * wider by its label's width and this inset on each side. */
static const CGFloat ToolbarItemWidth = 60;
static const CGFloat ToolbarLabelInset = 3;

/* The width that shows every item of the toolbar, so none is moved to its
 * overflow menu (S-PREF-002).  One point more per item covers the item's
 * own border. */
static CGFloat ToolbarWidth(NSToolbar *toolbar)
{
  NSDictionary *attributes =
      @{ NSFontAttributeName : [NSFont systemFontOfSize:[NSFont systemFontSize]] };
  CGFloat width = 0;
  for (NSToolbarItem *item in [toolbar items]) {
    CGFloat label = ceil([[item label] sizeWithAttributes:attributes].width);
    width += MAX(ToolbarItemWidth, label + 2 * ToolbarLabelInset) + 1;
  }
  return width;
}

static NSFont *PaneFont(void)
{
  return [NSFont systemFontOfSize:12];
}

/* Whether the file is one the toolkit reads as a picture. */
static BOOL GWPathIsPicture(NSString *path)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  for (NSString *type in [NSImage imageFileTypes]) {
    if ([[type lowercaseString] isEqualToString:extension]) {
      return YES;
    }
  }
  return NO;
}

@interface GWPreferencesPaneView : NSView
@end

@implementation GWPreferencesPaneView
- (BOOL)isFlipped
{
  return YES;
}
@end

/* The picture file of a drag, or nil when it holds no single picture. */
static NSString *DraggedPicture(id<NSDraggingInfo> info)
{
  NSArray *paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  NSString *path = [paths count] == 1 ? [paths firstObject] : nil;
  return path != nil && GWPathIsPicture(path) ? path : nil;
}

/* Where a picture file is dropped to become the desktop picture
 * (S-PREF-107). */
@interface GWPictureDropView : NSView
@property (nonatomic, weak) GWPreferencesWindow *preferences;
@property (nonatomic, copy) NSString *prompt;
@property (nonatomic) BOOL targeted;
@end

@implementation GWPictureDropView

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
  }
  return self;
}

- (void)drawRect:(NSRect)rect
{
  NSRect box = NSInsetRect([self bounds], 0.5, 0.5);
  [(_targeted ? [NSColor selectedControlColor] : [NSColor controlBackgroundColor]) set];
  NSRectFill(box);
  [[NSColor controlShadowColor] set];
  NSFrameRect(box);
  NSDictionary *attributes = @{
    NSFontAttributeName : PaneFont(),
    NSForegroundColorAttributeName : [NSColor disabledControlTextColor]
  };
  NSSize size = [_prompt sizeWithAttributes:attributes];
  [_prompt drawAtPoint:NSMakePoint(NSMidX(box) - size.width / 2, NSMidY(box) - size.height / 2)
        withAttributes:attributes];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  _targeted = DraggedPicture(info) != nil;
  [self setNeedsDisplay:YES];
  return _targeted ? NSDragOperationCopy : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
  _targeted = NO;
  [self setNeedsDisplay:YES];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  _targeted = NO;
  [self setNeedsDisplay:YES];
  NSString *path = DraggedPicture(info);
  return path != nil && [_preferences useBackgroundPicture:path];
}

@end

@interface GWPreferencesWindow () <NSTableViewDataSource, NSTextFieldDelegate, NSToolbarDelegate>
- (void)windowWillAppear;
@end

/* The window tells its controller when it is about to come on screen, from
 * whichever command shows it, so it is placed by the screen as it is then
 * (S-PREF-001). */
@interface GWPreferencesFrameWindow : NSWindow
@end

@implementation GWPreferencesFrameWindow
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWindow
{
  if (place != NSWindowOut && ![self isVisible]) {
    [(GWPreferencesWindow *)[self windowController] windowWillAppear];
  }
  [super orderWindow:place relativeTo:otherWindow];
}
@end

@implementation GWPreferencesWindow {
  GWPreferencesPaneView *_pane;
  /* The control of each setting shown, and the setting of each control. */
  NSMutableDictionary *_controlsByKey;
  NSMapTable *_settingsByControl;
  /* The Hidden Files list, written as soon as it is edited. */
  NSMutableArray *_hiddenPaths;
  NSTableView *_hiddenTable;
  /* Desktop, Background tab: the color, the picture switch, its file name and placement. */
  NSColorWell *_colorWell;
  NSButton *_useImage;
  NSTextField *_imageName;
  NSPopUpButton *_imageStyle;
  /* Editor: the icon of the default editor. */
  NSImageView *_editorIcon;
  BOOL _updating;
}

+ (instancetype)sharedWindow
{
  static GWPreferencesWindow *shared;
  if (shared == nil) {
    shared = [[GWPreferencesWindow alloc] init];
  }
  return shared;
}

/* The label as the user's language has it: looked up by its English text
 * as the key, never put together from parts (S-PREF-201). */
- (NSString *)localized:(NSString *)label
{
  return [_stringsBundle localizedStringForKey:label value:label table:@"Preferences"];
}

- (instancetype)init
{
  _stringsBundle = [NSBundle mainBundle];
  NSWindow *window = [[GWPreferencesFrameWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, PaneWidth, 300)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  self = [super initWithWindow:window];
  if (self == nil) {
    return nil;
  }
  [window setReleasedWhenClosed:NO];
  [window setTitle:@"Workspace Preferences"];
  _controlsByKey = [NSMutableDictionary dictionary];
  _settingsByControl = [NSMapTable strongToStrongObjectsMapTable];
  /* The panes are a row of pictured items, the one shown selected
   * (S-PREF-002). */
  NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"GWPreferencesToolbar"];
  [toolbar setDelegate:self];
  [toolbar setAllowsUserCustomization:NO];
  [toolbar setDisplayMode:NSToolbarDisplayModeIconAndLabel];
  [window setToolbar:toolbar];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(settingsChanged:)
                                               name:GWSettingsDidChangeNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(settingsChanged:)
                                               name:NSUserDefaultsDidChangeNotification
                                             object:nil];
  /* The window opens on the pane shown last, in this launch or an earlier
   * one, as Mail's does; on the first pane when that one is gone
   * (S-PREF-002). */
  NSString *last = [[self defaults] stringForKey:LastPaneKey];
  NSArray *names = [GWPreferencesDescriptions paneNames];
  [self showPane:[names containsObject:last] ? last : [names firstObject]];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSUserDefaults *)defaults
{
  return [NSUserDefaults standardUserDefaults];
}

#pragma mark - Toolbar

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  return [GWPreferencesDescriptions paneNames];
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  return [GWPreferencesDescriptions paneNames];
}

- (NSArray *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar
{
  return [GWPreferencesDescriptions paneNames];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
        itemForItemIdentifier:(NSString *)identifier
    willBeInsertedIntoToolbar:(BOOL)flag
{
  NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:identifier];
  [item setLabel:[self localized:identifier]];
  /* The picture is named after the pane without its spaces and hyphen:
   * GWPrefsSortingOrder for "Sorting Order". */
  NSCharacterSet *other = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
  NSString *name =
      [[identifier componentsSeparatedByCharactersInSet:other] componentsJoinedByString:@""];
  [item setImage:[NSImage imageNamed:[@"GWPrefs" stringByAppendingString:name]]];
  [item setTarget:self];
  [item setAction:@selector(paneClicked:)];
  return item;
}

- (void)paneClicked:(NSToolbarItem *)sender
{
  [self showPane:[sender itemIdentifier]];
}

#pragma mark - Panes

- (void)showPane:(NSString *)pane
{
  if (![[GWPreferencesDescriptions paneNames] containsObject:pane]) {
    return;
  }
  _shownPane = [pane copy];
  [[self defaults] setObject:pane forKey:LastPaneKey];
  /* Looked up again each time, as the strings bundle can change after the
   * window is made (S-PREF-201). */
  NSToolbar *toolbar = [[self window] toolbar];
  for (NSToolbarItem *item in [toolbar items]) {
    [item setLabel:[self localized:[item itemIdentifier]]];
  }
  [toolbar setSelectedItemIdentifier:pane];
  [_pane removeFromSuperview];
  [_controlsByKey removeAllObjects];
  [_settingsByControl removeAllObjects];
  _hiddenTable = nil;
  _colorWell = nil;
  _useImage = nil;
  _imageName = nil;
  _imageStyle = nil;
  _pane = [[GWPreferencesPaneView alloc] initWithFrame:NSMakeRect(0, 0, PaneWidth, 100)];
  CGFloat y = Margin;
  if ([pane isEqualToString:@"Desktop"]) {
    y = [self addBackgroundAt:y] + LineGap;
  }
  NSString *group = nil;
  for (GWSettingDescription *setting in [GWPreferencesDescriptions descriptionsForPane:pane]) {
    if (setting.group != nil && ![setting.group isEqual:group]) {
      y = [self addTitle:setting.group at:y] + 2;
    }
    group = setting.group;
    y = [self addControlFor:setting at:y] + LineGap;
  }
  [self refreshValues];
  /* The pane is as wide as the toolbar's items need, as far as the screen
   * allows, and as its widest control needs, never under 396; the window
   * follows (S-PREF-002, S-PREF-201, S-PREF-001).  Controls anchored to the
   * right edge move with it.  The screen is device pixels (S-PLAT-206). */
  NSWindow *window = [self window];
  CGFloat screenWidth =
      NSWidth([[NSScreen mainScreen] visibleFrame]) / [window userSpaceScaleFactor];
  CGFloat width = MAX(PaneWidth, MIN(ToolbarWidth(toolbar), screenWidth));
  for (NSView *control in [_pane subviews]) {
    width = MAX(width, NSMaxX([control frame]) + Margin);
  }
  [_pane setFrameSize:NSMakeSize(width, 100)];
  /* The window takes the height of the pane that shows, its rows and the
   * margin under the lowest, keeping its top edge; while it is on screen it
   * gets there in an animation (S-PREF-001). */
  CGFloat lowest = 0;
  for (NSView *control in [_pane subviews]) {
    lowest = MAX(lowest, NSMaxY([control frame]));
  }
  CGFloat height = lowest + BottomMargin;
  /* Grown from its top, it must not reach under the Dock (S-PREF-001). */
  [window setFrame:GWFrameClearOfBottom([self frameForContentSize:NSMakeSize(width, height)],
                                        [[NSScreen mainScreen] visibleFrame])
           display:YES
           animate:[window isVisible]];
  [_pane setFrame:NSMakeRect(0, 0, width, height)];
  [[window contentView] addSubview:_pane];
}

/* Before the window comes on screen: the first time at the place kept
 * under the window system's frame name, centered when none is kept; then
 * as big as its pane, keeping the top edge, and clear of the Dock
 * (S-PREF-001).  The name is given only now, as the toolkit saves the
 * frame as soon as it has the name. */
- (void)windowWillAppear
{
  NSWindow *window = [self window];
  if ([[window frameAutosaveName] length] == 0) {
    NSSize content = [[window contentView] frame].size;
    if (![window setFrameUsingName:@"preferencesWin"]) {
      [window center];
    }
    [window setFrame:[self frameForContentSize:content] display:NO];
    [window setFrameAutosaveName:@"preferencesWin"];
  }
  [window setFrame:GWFrameClearOfBottom([window frame], [[NSScreen mainScreen] visibleFrame])
           display:NO];
}

/* The window's frame for content of this size, keeping its top edge.  The
 * toolbar is in the frame but not in the content, so the frame changes by
 * the difference; the frame is device pixels and the content points
 * (S-PLAT-206). */
- (NSRect)frameForContentSize:(NSSize)size
{
  NSWindow *window = [self window];
  CGFloat scale = [window userSpaceScaleFactor];
  NSSize now = [[window contentView] frame].size;
  NSRect frame = [window frame];
  CGFloat taller = (size.height - now.height) * scale;
  frame.origin.y -= taller;
  frame.size.height += taller;
  frame.size.width += (size.width - now.width) * scale;
  return frame;
}

- (CGFloat)addTitle:(NSString *)title at:(CGFloat)y
{
  NSTextField *label = [self labelWithText:title];
  [label setFont:[NSFont boldSystemFontOfSize:12]];
  [label sizeToFit];
  [label setFrameOrigin:NSMakePoint(Margin, y)];
  [_pane addSubview:label];
  return NSMaxY([label frame]);
}

- (NSTextField *)labelWithText:(NSString *)text
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSZeroRect];
  [label setStringValue:[self localized:text]];
  [label setFont:PaneFont()];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  /* Sized to its text, so no label is cut off in any language. */
  [label sizeToFit];
  return label;
}

- (NSButton *)buttonTitled:(NSString *)title action:(SEL)action
{
  NSButton *button = [[NSButton alloc] initWithFrame:NSZeroRect];
  [button setTitle:[self localized:title]];
  [button setFont:PaneFont()];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTarget:self];
  [button setAction:action];
  [button sizeToFit];
  [_pane addSubview:button];
  return button;
}

- (void)remember:(NSControl *)control for:(GWSettingDescription *)setting
{
  [_settingsByControl setObject:setting forKey:control];
  [_controlsByKey setObject:control forKey:setting.key];
}

/* One control per setting, chosen by its type (S-PREF-200); answers the
 * bottom of what it placed. */
- (CGFloat)addControlFor:(GWSettingDescription *)setting at:(CGFloat)y
{
  CGFloat x = Margin + (setting.dependsOn != nil || setting.group != nil ? Indent : 0);
  CGFloat width = PaneWidth - x - Margin;
  switch (setting.type) {
    case GWSettingBool: {
      NSButton *box = [[NSButton alloc] initWithFrame:NSZeroRect];
      [box setButtonType:NSSwitchButton];
      [box setTitle:[self localized:setting.label]];
      [box setFont:PaneFont()];
      [box sizeToFit];
      [box setFrameOrigin:NSMakePoint(x, y)];
      [box setTarget:self];
      [box setAction:@selector(controlChanged:)];
      [_pane addSubview:box];
      [self remember:box for:setting];
      return NSMaxY([box frame]);
    }
    case GWSettingChoice: {
      NSTextField *label = [self labelWithText:setting.label];
      [label setFrame:NSMakeRect(x, y, width, 34)];
      [[label cell] setWraps:YES];
      [_pane addSubview:label];
      NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, y + 38, 160, 24)];
      [popup setFont:PaneFont()];
      for (NSString *title in setting.choiceTitles) {
        [popup addItemWithTitle:[self localized:title]];
      }
      [popup setTarget:self];
      [popup setAction:@selector(controlChanged:)];
      [_pane addSubview:popup];
      [self remember:popup for:setting];
      return NSMaxY([popup frame]);
    }
    case GWSettingInteger:
    case GWSettingReal: {
      NSTextField *label = [self labelWithText:setting.label];
      [label setFrameOrigin:NSMakePoint(x, y + 2)];
      [_pane addSubview:label];
      if (setting.rangeTitles == nil) {
        /* A field with a stepper (History). */
        NSTextField *field =
            [[NSTextField alloc] initWithFrame:NSMakeRect(NSMaxX([label frame]) + 8, y, 70, 22)];
        [field setFont:PaneFont()];
        [field setTarget:self];
        [field setAction:@selector(controlChanged:)];
        [_pane addSubview:field];
        NSStepper *stepper =
            [[NSStepper alloc] initWithFrame:NSMakeRect(NSMaxX([field frame]) + 4, y, 16, 22)];
        [stepper setMinValue:setting.minimum];
        [stepper setMaxValue:setting.maximum];
        [stepper setIncrement:1];
        [stepper setTarget:self];
        [stepper setAction:@selector(stepperChanged:)];
        [_pane addSubview:stepper];
        [self remember:field for:setting];
        [_settingsByControl setObject:setting forKey:stepper];
        return NSMaxY([field frame]);
      }
      NSSlider *slider =
          [[NSSlider alloc] initWithFrame:NSMakeRect(x, NSMaxY([label frame]) + 4, width, 22)];
      [slider setMinValue:setting.minimum];
      [slider setMaxValue:setting.maximum];
      [slider setContinuous:NO];
      if ([setting.stops count] > 1) {
        /* One evenly spaced mark per stop, whatever the values between them:
         * the slider's value is the index of the stop.  Only stops can be
         * written, so each is applied while the slider is dragged. */
        [slider setMinValue:0];
        [slider setMaxValue:[setting.stops count] - 1];
        [slider setNumberOfTickMarks:(NSInteger)[setting.stops count]];
        [slider setAllowsTickMarkValuesOnly:YES];
        [slider setContinuous:YES];
      }
      [slider setTarget:self];
      [slider setAction:@selector(controlChanged:)];
      [_pane addSubview:slider];
      NSTextField *low = [self labelWithText:[setting.rangeTitles firstObject]];
      NSTextField *high = [self labelWithText:[setting.rangeTitles lastObject]];
      [low setFrameOrigin:NSMakePoint(x, NSMaxY([slider frame]) + 2)];
      [high setFrameOrigin:NSMakePoint(x + width - NSWidth([high frame]),
                                       NSMaxY([slider frame]) + 2)];
      [_pane addSubview:low];
      [_pane addSubview:high];
      [self remember:slider for:setting];
      return NSMaxY([low frame]);
    }
    case GWSettingText: {
      NSTextField *label = [self labelWithText:setting.label];
      [label setFrameOrigin:NSMakePoint(x, y + 2)];
      [_pane addSubview:label];
      NSTextField *field =
          [[NSTextField alloc] initWithFrame:NSMakeRect(x + 90, y, width - 90, 22)];
      [field setFont:PaneFont()];
      /* Written on Return and when the field loses the focus (S-PREF-004). */
      [field setTarget:self];
      [field setAction:@selector(textChanged:)];
      [field setDelegate:self];
      [_pane addSubview:field];
      [self remember:field for:setting];
      return NSMaxY([field frame]);
    }
    case GWSettingApplication: {
      /* The editor shows as a framed icon and name with Choose below, centred in the pane. */
      static const CGFloat BoxWidth = 196, BoxHeight = 110, IconSide = 48;
      CGFloat top = y + 32;
      NSBox *box = [[NSBox alloc]
          initWithFrame:NSMakeRect((PaneWidth - BoxWidth) / 2, top, BoxWidth, BoxHeight)];
      [box setTitle:[self localized:@"Default Editor"]];
      [box setTitleFont:PaneFont()];
      [box setContentViewMargins:NSZeroSize];
      NSSize inside = [[box contentView] frame].size;
      _editorIcon = [[NSImageView alloc]
          initWithFrame:NSMakeRect((inside.width - IconSide) / 2, inside.height - IconSide - 14,
                                   IconSide, IconSide)];
      [_editorIcon setImageScaling:NSImageScaleProportionallyUpOrDown];
      [[box contentView] addSubview:_editorIcon];
      NSTextField *name = [self labelWithText:@"No Default Editor"];
      [name setAlignment:NSCenterTextAlignment];
      [name setFrame:NSMakeRect(8, 8, inside.width - 16, 18)];
      [[box contentView] addSubview:name];
      [_pane addSubview:box];
      NSButton *choose = [self buttonTitled:@"Choose" action:@selector(chooseApplication:)];
      [choose setFrameOrigin:NSMakePoint((PaneWidth - NSWidth([choose frame])) / 2,
                                         NSMaxY([box frame]) + 10)];
      /* Centered in the pane however wide the toolbar makes it. */
      [box setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin];
      [choose setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin];
      [self remember:name for:setting];
      [_settingsByControl setObject:setting forKey:choose];
      return NSMaxY([choose frame]);
    }
    case GWSettingPathList:
      return [self addPathListFor:setting x:x y:y width:width];
  }
  return y;
}

- (CGFloat)addPathListFor:(GWSettingDescription *)setting
                        x:(CGFloat)x
                        y:(CGFloat)y
                    width:(CGFloat)width
{
  NSTextField *label = [self labelWithText:setting.label];
  [label setFrameOrigin:NSMakePoint(x, y)];
  [_pane addSubview:label];
  NSScrollView *scroll =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(x, NSMaxY([label frame]) + 4, width, 110)];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  _hiddenTable = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"path"];
  [column setWidth:width - 20];
  [_hiddenTable addTableColumn:column];
  [_hiddenTable setHeaderView:nil];
  [_hiddenTable setDataSource:self];
  [scroll setDocumentView:_hiddenTable];
  [_pane addSubview:scroll];
  _hiddenPaths = [[GWPreferencesDescriptions valueOf:setting in:[self defaults]] mutableCopy];
  /* The table counted its rows when it got its data source, before the list. */
  [_hiddenTable reloadData];
  CGFloat below = NSMaxY([scroll frame]) + 6;
  NSButton *add = [self buttonTitled:@"Add" action:@selector(addHiddenPath:)];
  [add setFrameOrigin:NSMakePoint(x, below)];
  NSButton *remove = [self buttonTitled:@"Remove" action:@selector(removeHiddenPath:)];
  [remove setFrameOrigin:NSMakePoint(NSMaxX([add frame]) + 6, below)];
  return NSMaxY([add frame]);
}

#pragma mark - Desktop background

/* The Background tab (S-PREF-107): not a described setting, since it is one
 * record of `desktopinfo` that the desktop follows (S-DESK-029). */
- (CGFloat)addBackgroundAt:(CGFloat)y
{
  y = [self addTitle:@"Background" at:y] + 2;
  NSTextField *colorLabel = [self labelWithText:@"Color:"];
  [colorLabel setFrameOrigin:NSMakePoint(Margin + Indent, y + 4)];
  [_pane addSubview:colorLabel];
  _colorWell =
      [[NSColorWell alloc] initWithFrame:NSMakeRect(NSMaxX([colorLabel frame]) + 6, y, 44, 24)];
  [_colorWell setTarget:self];
  [_colorWell setAction:@selector(backgroundChanged:)];
  [_pane addSubview:_colorWell];
  y = NSMaxY([_colorWell frame]) + LineGap;
  _useImage = [[NSButton alloc] initWithFrame:NSZeroRect];
  [_useImage setButtonType:NSSwitchButton];
  [_useImage setTitle:[self localized:@"Use image"]];
  [_useImage setFont:PaneFont()];
  [_useImage sizeToFit];
  [_useImage setFrameOrigin:NSMakePoint(Margin + Indent, y)];
  [_useImage setTarget:self];
  [_useImage setAction:@selector(backgroundChanged:)];
  [_pane addSubview:_useImage];
  NSButton *choose = [self buttonTitled:@"Choose..." action:@selector(chooseBackground:)];
  [choose setFrameOrigin:NSMakePoint(PaneWidth - Margin - NSWidth([choose frame]), y)];
  [choose setAutoresizingMask:NSViewMinXMargin];
  _imageName = [self labelWithText:@""];
  [_imageName setFrame:NSMakeRect(NSMaxX([_useImage frame]) + 6, y + 4,
                                  NSMinX([choose frame]) - NSMaxX([_useImage frame]) - 12, 18)];
  [[_imageName cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [_pane addSubview:_imageName];
  y = NSMaxY([choose frame]) + LineGap;
  NSTextField *styleLabel = [self labelWithText:@"Placement:"];
  [styleLabel setFrameOrigin:NSMakePoint(Margin + Indent, y + 4)];
  [_pane addSubview:styleLabel];
  _imageStyle =
      [[NSPopUpButton alloc] initWithFrame:NSMakeRect(NSMaxX([styleLabel frame]) + 6, y, 120, 24)];
  [_imageStyle setFont:PaneFont()];
  for (NSString *title in @[ @"Center", @"Fit", @"Tile", @"Scale" ]) {
    [_imageStyle addItemWithTitle:[self localized:title]];
  }
  [_imageStyle setTarget:self];
  [_imageStyle setAction:@selector(backgroundChanged:)];
  [_pane addSubview:_imageStyle];
  y = NSMaxY([_imageStyle frame]) + LineGap;
  GWPictureDropView *drop = [[GWPictureDropView alloc]
      initWithFrame:NSMakeRect(Margin + Indent, y, PaneWidth - 2 * Margin - Indent, 36)];
  drop.preferences = self;
  drop.prompt = [self localized:@"Drop a picture file here"];
  [drop setAutoresizingMask:NSViewWidthSizable];
  [_pane addSubview:drop];
  return NSMaxY([drop frame]);
}

- (void)refreshBackground
{
  NSDictionary *info = [GWPreferencesDescriptions desktopBackgroundIn:[self defaults]];
  [_colorWell setColor:GWBackgroundColorFromRecord([info objectForKey:@"backcolor"])];
  [_useImage setState:[[info objectForKey:@"usebackimage"] boolValue] ? NSOnState : NSOffState];
  [_imageName setStringValue:[[info objectForKey:@"imagepath"] lastPathComponent] ?: @""];
  [_imageStyle selectItemAtIndex:MAX(0, MIN(3, [[info objectForKey:@"imagestyle"] integerValue]))];
}

- (void)backgroundChanged:(id)sender
{
  if (_updating) {
    return;
  }
  _updating = YES;
  [GWPreferencesDescriptions setDesktopBackground:@{
    @"backcolor" : GWBackgroundRecordFromColor([_colorWell color]),
    @"usebackimage" : @([_useImage state] == NSOnState),
    @"imagestyle" : @([_imageStyle indexOfSelectedItem])
  }
                                               in:[self defaults]];
  _updating = NO;
}

/* Choosing a picture, by the panel or by a drop, also switches it on, as
 * the user means to see it. */
- (BOOL)useBackgroundPicture:(NSString *)path
{
  if (!GWPathIsPicture(path)) {
    return NO;
  }
  _updating = YES;
  [GWPreferencesDescriptions setDesktopBackground:@{ @"imagepath" : path, @"usebackimage" : @YES }
                                               in:[self defaults]];
  _updating = NO;
  [self refreshValues];
  return YES;
}

- (void)chooseBackground:(id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setCanChooseDirectories:NO];
  if ([panel runModalForDirectory:nil file:nil types:[NSImage imageFileTypes]] != NSOKButton) {
    return;
  }
  [self useBackgroundPicture:[panel filename]];
}

#pragma mark - Values

- (BOOL)dependencyHolds:(NSString *)dependsOn
{
  if (dependsOn == nil) {
    return YES;
  }
  BOOL negated = [dependsOn hasPrefix:@"!"];
  NSString *key = negated ? [dependsOn substringFromIndex:1] : dependsOn;
  GWSettingDescription *setting = [GWPreferencesDescriptions descriptionForKey:key];
  BOOL on = [[GWPreferencesDescriptions valueOf:setting in:[self defaults]] boolValue];
  return negated ? !on : on;
}

/* Shows every setting's value as read, corrected but never written back
 * (S-PREF-202). */
- (void)refreshValues
{
  _updating = YES;
  for (NSString *key in _controlsByKey) {
    NSControl *control = [_controlsByKey objectForKey:key];
    GWSettingDescription *setting = [_settingsByControl objectForKey:control];
    id value = [GWPreferencesDescriptions valueOf:setting in:[self defaults]];
    BOOL enabled = [self dependencyHolds:setting.dependsOn];
    switch (setting.type) {
      case GWSettingBool:
        [(NSButton *)control setState:[value boolValue] ? NSOnState : NSOffState];
        break;
      case GWSettingChoice:
        [(NSPopUpButton *)control selectItemAtIndex:[value integerValue]];
        break;
      case GWSettingInteger:
      case GWSettingReal:
        if ([control isKindOfClass:[NSSlider class]] && [setting.stops count] > 1) {
          [control setDoubleValue:[setting indexOfStopNearest:[value doubleValue]]];
        }
        else if ([control isKindOfClass:[NSSlider class]]) {
          [control setDoubleValue:[value doubleValue]];
        }
        else {
          [control setStringValue:[value description]];
          for (NSView *sub in [_pane subviews]) {
            if ([sub isKindOfClass:[NSStepper class]]) {
              [(NSStepper *)sub setDoubleValue:[value doubleValue]];
            }
          }
        }
        break;
      case GWSettingText:
        if ([[control window] firstResponder] != [control currentEditor]) {
          [control setStringValue:value ?: @""];
        }
        /* Not selectable while the Terminal service is used (S-PREF-101). */
        [(NSTextField *)control setEditable:enabled];
        [(NSTextField *)control setSelectable:enabled];
        break;
      case GWSettingApplication: {
        NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:value];
        [_editorIcon setImage:path == nil ? nil : [[NSWorkspace sharedWorkspace] iconForFile:path]];
        [control
            setStringValue:[value length] == 0 ? @"No Default Editor"
                           : path == nil
                               ? [NSString
                                     stringWithFormat:@"%@ seems not a valid application!", value]
                               : value];
        break;
      }
      case GWSettingPathList:
        break;
    }
    [control setEnabled:enabled];
  }
  if (_colorWell != nil) {
    [self refreshBackground];
  }
  _updating = NO;
}

- (void)settingsChanged:(NSNotification *)note
{
  /* A change made elsewhere shows while the window is open (S-PREF-004). */
  if (!_updating && [[self window] isVisible]) {
    [self refreshValues];
  }
}

- (void)controlChanged:(NSControl *)control
{
  if (_updating) {
    return;
  }
  GWSettingDescription *setting = [_settingsByControl objectForKey:control];
  id value = nil;
  switch (setting.type) {
    case GWSettingBool:
      value = @([(NSButton *)control state] == NSOnState);
      break;
    case GWSettingChoice:
      value = @([(NSPopUpButton *)control indexOfSelectedItem]);
      break;
    case GWSettingInteger:
    case GWSettingReal:
      value = @([control doubleValue]);
      if ([control isKindOfClass:[NSSlider class]] && [setting.stops count] > 1) {
        NSUInteger index = (NSUInteger)MAX(0, round([control doubleValue]));
        value = [setting.stops objectAtIndex:MIN(index, [setting.stops count] - 1)];
        /* Dragged, the slider reports every move; only a new stop is written. */
        if ([[[self defaults] objectForKey:setting.key] isEqual:value]) {
          return;
        }
      }
      break;
    default:
      return;
  }
  _updating = YES;
  [GWPreferencesDescriptions setValue:value of:setting in:[self defaults]];
  _updating = NO;
  [self refreshValues];
}

- (void)stepperChanged:(NSStepper *)stepper
{
  GWSettingDescription *setting = [_settingsByControl objectForKey:stepper];
  NSControl *field = [_controlsByKey objectForKey:setting.key];
  [field setDoubleValue:[stepper doubleValue]];
  [self controlChanged:field];
}

#pragma mark - Text

/* A text is written once it is entered, by Return or by leaving the field;
 * a refused one shows the stored value again (S-PREF-004, S-PREF-101). */
- (void)textChanged:(NSTextField *)field
{
  if (_updating) {
    return;
  }
  GWSettingDescription *setting = [_settingsByControl objectForKey:field];
  if (setting == nil) {
    return;
  }
  NSString *text = [field stringValue];
  if ([text isEqual:[GWPreferencesDescriptions valueOf:setting in:[self defaults]]]) {
    return;
  }
  _updating = YES;
  BOOL taken = [GWPreferencesDescriptions setValue:text of:setting in:[self defaults]];
  _updating = NO;
  if (!taken) {
    [field setStringValue:[GWPreferencesDescriptions valueOf:setting in:[self defaults]] ?: @""];
    NSRunAlertPanel(@"Workspace Preferences", @"%@ is not valid.", @"OK", nil, nil, text);
  }
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
  if ([[note object] isKindOfClass:[NSTextField class]]) {
    [self textChanged:[note object]];
  }
}

#pragma mark - Application

- (void)chooseApplication:(id)sender
{
  GWSettingDescription *setting = [_settingsByControl objectForKey:sender];
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setCanChooseDirectories:YES];
  [panel setCanChooseFiles:NO];
  [panel setTreatsFilePackagesAsDirectories:NO];
  if ([panel runModalForDirectory:@"/System/Applications"
                             file:nil
                            types:@[ @"app", @"debug", @"profile" ]] != NSOKButton) {
    return;
  }
  NSString *path = [panel filename];
  NSBundle *bundle = [NSBundle bundleWithPath:path];
  if (bundle == nil || [bundle executablePath] == nil) {
    NSRunAlertPanel(@"Workspace Preferences", @"%@ is not a valid application!", @"OK", nil, nil,
                    [path lastPathComponent]);
    return;
  }
  [GWPreferencesDescriptions setValue:[[path lastPathComponent] stringByDeletingPathExtension]
                                   of:setting
                                   in:[self defaults]];
  [self refreshValues];
}

#pragma mark - Hidden folders

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[_hiddenPaths count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  return [_hiddenPaths objectAtIndex:(NSUInteger)row];
}

- (void)addHiddenPath:(id)sender
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setCanChooseDirectories:YES];
  [panel setCanChooseFiles:NO];
  if ([panel runModalForDirectory:NSHomeDirectory() file:nil types:nil] != NSOKButton) {
    return;
  }
  if (![_hiddenPaths containsObject:[panel filename]]) {
    [_hiddenPaths addObject:[panel filename]];
  }
  [self hiddenPathsEdited];
}

- (void)removeHiddenPath:(id)sender
{
  NSInteger row = [_hiddenTable selectedRow];
  if (row < 0 || row >= (NSInteger)[_hiddenPaths count]) {
    return;
  }
  [_hiddenPaths removeObjectAtIndex:(NSUInteger)row];
  [self hiddenPathsEdited];
}

/* Through the Settings object, which tells the windows at once
 * (S-PREF-106). */
- (void)hiddenPathsEdited
{
  [_hiddenTable reloadData];
  [[GWSettings sharedSettings] setHiddenPaths:_hiddenPaths];
}

@end
