/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreferencesWindow.h"
#import "GWAlert.h"
#import "GWDesktopBackground.h"
#import "GWItemCollectionController.h"
#import "GWLocalization.h"
#import "GWPanelMetrics.h"
#import "GWWindowPlace.h"
#import <GWCore/GWCore.h>

/* Where the pane shown last is kept (S-PREF-002). */
static NSString *const LastPaneKey = @"WorkspacePreferencesPane";

/* A window's selection changed.  Looked up by its name's text, so the
 * tests that build this window alone do not link the collections. */
static NSString *const SelectionNotice = @"GWItemCollectionSelectionDidChangeNotification";

/* The tabs of the Hidden Files pane (S-PREF-106). */
static NSString *const FilesTab = GWLocalizedNoop(@"Files", @"tab of the Hidden Files pane");
static NSString *const FoldersTab = GWLocalizedNoop(@"Folders", @"tab of the Hidden Files pane");

/* The height of the lists of the Hidden Files pane. */
/* The Desktop pane's preview of the background (S-PREF-107). */
static const CGFloat PreviewHeight = 90;
static const CGFloat HiddenListHeight = 110;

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
  return [NSFont systemFontOfSize:GWPrefsFontSize];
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

/* A small desktop showing the background as set, and where a picture file
 * is dropped to become the desktop picture (S-PREF-107). */
@interface GWPictureDropView : NSImageView
@property (nonatomic, weak) GWPreferencesWindow *preferences;
@property (nonatomic, copy) NSString *prompt;
@property (nonatomic, strong) NSImage *preview;
@property (nonatomic) BOOL targeted;
@end

@implementation GWPictureDropView

/* An image view, so the preview reads as a picture to assistive and test
 * tools, but drawn and dropped on here: the rendering is the desktop's
 * own, and a drop sets the setting rather than the view's image. */
- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self setEditable:NO];
    [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
  }
  return self;
}

- (void)drawRect:(NSRect)rect
{
  NSRect box = [self bounds];
  [[NSColor controlBackgroundColor] set];
  NSRectFill(box);
  if (_preview != nil) {
    GWDrawBackgroundRendering(_preview, box);
  }
  /* A drag that will be taken is told by a wide frame in the selection
   * color, which shows on any picture. */
  [(_targeted ? [NSColor selectedControlColor] : [NSColor controlShadowColor]) set];
  NSFrameRectWithWidth(box, _targeted ? 3 : 1);
  if ([_prompt length] == 0) {
    return;
  }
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

@interface GWPreferencesWindow () <NSTabViewDelegate, NSTableViewDataSource, NSTextFieldDelegate,
                                   NSToolbarDelegate>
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
  /* Hidden Files, Files tab: the folder whose `.hidden` file is edited, its
   * names as hidden and shown, their lists, the folder's icon and name,
   * Activate changes, and the tab shown. */
  NSString *_hiddenFolder;
  NSMutableArray *_hiddenNames;
  NSMutableArray *_shownNames;
  NSTableView *_hiddenNamesTable;
  NSTableView *_shownNamesTable;
  NSImageView *_folderIcon;
  NSTextField *_folderName;
  NSButton *_activateButton;
  NSString *_hiddenFilesTab;
  /* Desktop, Background tab: the color, the picture switch, its file name and placement. */
  NSColorWell *_colorWell;
  NSButton *_useImage;
  NSTextField *_imageName;
  NSPopUpButton *_imageStyle;
  GWPictureDropView *_picturePreview;
  NSString *_previewPath;
  NSImage *_previewPicture;
  /* Editor: the icon of the default editor. */
  NSImageView *_editorIcon;
  /* The pane being built: its width, where its labels end, and the widest
   * label's own width. */
  CGFloat _paneWidth;
  CGFloat _labelRight;
  CGFloat _widestLabel;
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
  NSString *text = [_stringsBundle localizedStringForKey:label value:label table:@"Preferences"];
  if (![text isEqualToString:label]) {
    return text;
  }
  /* Then the application's own strings, then GWCore's, which names the
   * settings (S-SHELL-400). */
  text = [_stringsBundle localizedStringForKey:label value:label table:nil];
  return [text isEqualToString:label] ? GWCoreLocalizedString(label) : text;
}

- (instancetype)init
{
  _stringsBundle = [NSBundle mainBundle];
  NSWindow *window = [[GWPreferencesFrameWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, GWPrefsMinimumWidth, 300)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  self = [super initWithWindow:window];
  if (self == nil) {
    return nil;
  }
  [window setReleasedWhenClosed:NO];
  [window setTitle:GWLocalized(@"Workspace Preferences", @"window title")];
  _controlsByKey = [NSMutableDictionary dictionary];
  _settingsByControl = [NSMapTable strongToStrongObjectsMapTable];
  _hiddenFolder = NSHomeDirectory();
  _hiddenNames = [NSMutableArray array];
  _shownNames = [NSMutableArray array];
  _hiddenFilesTab = FilesTab;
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
  /* The Files tab edits the folder last selected in any window. */
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(selectionChanged:)
                                               name:SelectionNotice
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
  /* The pane is as wide as the toolbar's items need, as far as the screen
   * allows (S-PREF-002); the screen is device pixels (S-PLAT-206).  The
   * label column is as wide as the widest label needs, never under its
   * usual width, so the pane is built again for a longer one
   * (S-PREF-201). */
  NSWindow *window = [self window];
  CGFloat screenWidth =
      NSWidth([[NSScreen mainScreen] visibleFrame]) / [window userSpaceScaleFactor];
  _paneWidth = MAX(GWPrefsMinimumWidth, MIN(ToolbarWidth(toolbar), screenWidth));
  _labelRight = GWPrefsLabelColumn;
  [self buildPane:pane];
  if (GWPrefsSideMargin + _widestLabel > _labelRight) {
    _labelRight = GWPrefsSideMargin + _widestLabel;
    [self buildPane:pane];
  }
  [self refreshValues];
  /* A control wider than the pane, as a long title of a switch, widens it
   * and the window follows (S-PREF-201, S-PREF-001); controls anchored to
   * the right edge move with it. */
  CGFloat width = _paneWidth;
  for (NSView *control in [_pane subviews]) {
    width = MAX(width, NSMaxX([control frame]) + GWPrefsSideMargin);
  }
  [_pane setFrameSize:NSMakeSize(width, 100)];
  /* The window takes the height of the pane that shows, its rows and the
   * margin under the lowest, keeping its top edge; while it is on screen it
   * gets there in an animation (S-PREF-001). */
  CGFloat lowest = 0;
  for (NSView *control in [_pane subviews]) {
    lowest = MAX(lowest, NSMaxY([control frame]));
  }
  CGFloat height = lowest + GWPrefsBottomMargin;
  /* Grown from its top, it must not reach under the Dock (S-PREF-001).  A
   * pane taller than the screen allows keeps the top edge and is cut at the
   * bottom, rather than the window being moved and shrunk by the toolkit. */
  NSRect usable = [[NSScreen mainScreen] visibleFrame];
  NSRect grown = [self frameForContentSize:NSMakeSize(width, height)];
  NSRect frame = GWFrameClearOfBottom(grown, usable);
  if (NSHeight(grown) > NSHeight(usable)) {
    frame.origin.y = NSMinY(usable);
    frame.size.height = MIN(NSMaxY(grown), NSMaxY(usable)) - NSMinY(usable);
  }
  [window setFrame:frame display:YES animate:[window isVisible]];
  /* Held at the top of the content, also while the window still moves to
   * its new frame, so a cut pane loses its bottom. */
  NSView *content = [window contentView];
  [_pane setFrame:NSMakeRect(0, [content isFlipped] ? 0 : NSHeight([content bounds]) - height,
                             width, height)];
  [_pane setAutoresizingMask:[content isFlipped] ? NSViewMaxYMargin : NSViewMinYMargin];
  [content addSubview:_pane];
  /* Tab walks the new pane's controls from the top down; the window itself
   * holds the focus until then, as no control of the old pane is left
   * (S-PREF-006). */
  [window recalculateKeyViewLoop];
  [window makeFirstResponder:window];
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

/* The rows of a pane, top down: the Desktop pane's background first, then
 * a row per setting.  Two switches of one group are closer than other rows,
 * and a new group is set off further (S-PREF-201). */
- (void)buildPane:(NSString *)pane
{
  [_controlsByKey removeAllObjects];
  [_settingsByControl removeAllObjects];
  _hiddenTable = nil;
  _hiddenNamesTable = nil;
  _shownNamesTable = nil;
  _folderIcon = nil;
  _folderName = nil;
  _activateButton = nil;
  _colorWell = nil;
  _picturePreview = nil;
  _useImage = nil;
  _imageName = nil;
  _imageStyle = nil;
  _editorIcon = nil;
  _widestLabel = 0;
  _pane = [[GWPreferencesPaneView alloc] initWithFrame:NSMakeRect(0, 0, _paneWidth, 100)];
  if ([pane isEqualToString:@"Hidden Files"]) {
    [self addHiddenFilesTabsAt:GWPrefsTopMargin];
    return;
  }
  BOOL desktop = [pane isEqualToString:@"Desktop"];
  CGFloat y = desktop ? [self addBackgroundAt:GWPrefsTopMargin] : GWPrefsTopMargin;
  [self addRowsOfPane:pane at:y below:desktop];
}

/* A row per described setting of the pane, from y down, set off from rows
 * above when there are some. */
- (CGFloat)addRowsOfPane:(NSString *)pane at:(CGFloat)y below:(BOOL)placed
{
  GWSettingDescription *previous = nil;
  for (GWSettingDescription *setting in [GWPreferencesDescriptions descriptionsForPane:pane]) {
    BOOL sameGroup = previous != nil && (previous.group == setting.group ||
                                         [previous.group isEqualToString:setting.group]);
    if (placed) {
      BOOL switches = previous.type == GWSettingBool && setting.type == GWSettingBool;
      y += !sameGroup ? GWPrefsGroupGap : switches ? GWPrefsLineGap : GWPrefsRowGap;
    }
    /* The group's name ends in a colon, as every label of the column; the
     * whole text is the key looked up (S-PREF-201). */
    NSString *groupLabel =
        setting.group != nil && !sameGroup ? [setting.group stringByAppendingString:@":"] : nil;
    y = [self addControlFor:setting at:y groupLabel:groupLabel];
    previous = setting;
    placed = YES;
  }
  return y;
}

/* The controls' column, right of the labels. */
- (CGFloat)controlX
{
  return _labelRight + GWPrefsLabelGap;
}

- (CGFloat)controlWidth
{
  return _paneWidth - [self controlX] - GWPrefsSideMargin;
}

/* A label of the form's left column, right-aligned against the controls
 * and centered on a row of the given height; the widest one is noted, so
 * the column can grow to it (S-PREF-201). */
- (void)addRowLabel:(NSString *)text at:(CGFloat)y height:(CGFloat)height
{
  NSTextField *label = [self labelWithText:text];
  [label setAlignment:NSRightTextAlignment];
  CGFloat natural = NSWidth([label frame]);
  _widestLabel = MAX(_widestLabel, natural);
  [label setFrame:NSMakeRect(GWPrefsSideMargin, y + floor((height - NSHeight([label frame])) / 2),
                             _labelRight - GWPrefsSideMargin, NSHeight([label frame]))];
  [_pane addSubview:label];
}

/* Small grey text under a control that says what it does, wrapped in the
 * control column (S-PREF-103). */
- (CGFloat)addNote:(NSString *)text at:(CGFloat)y
{
  NSTextField *note = [self labelWithText:text];
  [note setFont:[NSFont systemFontOfSize:GWPrefsNoteFontSize]];
  [note setTextColor:[NSColor disabledControlTextColor]];
  [[note cell] setWraps:YES];
  CGFloat width = [self controlWidth];
  NSSize size = [[note cell] cellSizeForBounds:NSMakeRect(0, 0, width, 1000)];
  [note setFrame:NSMakeRect([self controlX], y, width, ceil(size.height))];
  [_pane addSubview:note];
  return NSMaxY([note frame]);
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

- (NSButton *)checkboxTitled:(NSString *)title at:(NSPoint)origin action:(SEL)action
{
  NSButton *box = [[NSButton alloc] initWithFrame:NSZeroRect];
  [box setButtonType:NSSwitchButton];
  [box setTitle:[self localized:title]];
  [box setFont:PaneFont()];
  [box sizeToFit];
  [box setFrameOrigin:origin];
  [box setTarget:self];
  [box setAction:action];
  [_pane addSubview:box];
  return box;
}

- (NSPopUpButton *)popUpWithTitles:(NSArray *)titles at:(CGFloat)y action:(SEL)action
{
  NSPopUpButton *popup = [[NSPopUpButton alloc]
      initWithFrame:NSMakeRect([self controlX], y, GWPrefsPopUpWidth, GWPanelButtonHeight)];
  [popup setFont:PaneFont()];
  for (NSString *title in titles) {
    [popup addItemWithTitle:[self localized:title]];
  }
  [popup setTarget:self];
  [popup setAction:action];
  [_pane addSubview:popup];
  return popup;
}

- (void)remember:(NSControl *)control for:(GWSettingDescription *)setting
{
  [_settingsByControl setObject:setting forKey:control];
  [_controlsByKey setObject:control forKey:setting.key];
}

/* One row per setting, its control chosen by its type (S-PREF-200): the
 * label in the left column, the control in the right one, as Mail lays out
 * its panes.  A switch has its title beside it, and the first switch of a
 * group has the group's name in the left column.  Answers the bottom of
 * what it placed. */
- (CGFloat)addControlFor:(GWSettingDescription *)setting at:(CGFloat)y groupLabel:(NSString *)group
{
  CGFloat x = [self controlX];
  switch (setting.type) {
    case GWSettingBool: {
      NSButton *box = [self checkboxTitled:setting.label
                                        at:NSMakePoint(x, y)
                                    action:@selector(controlChanged:)];
      if (group != nil) {
        [self addRowLabel:group at:y height:NSHeight([box frame])];
      }
      [self remember:box for:setting];
      return NSMaxY([box frame]);
    }
    case GWSettingChoice: {
      [self addRowLabel:setting.label at:y height:GWPanelButtonHeight];
      NSPopUpButton *popup = [self popUpWithTitles:setting.choiceTitles
                                                at:y
                                            action:@selector(controlChanged:)];
      [self remember:popup for:setting];
      if (setting.note != nil) {
        return [self addNote:setting.note at:NSMaxY([popup frame]) + 4];
      }
      return NSMaxY([popup frame]);
    }
    case GWSettingInteger:
    case GWSettingReal: {
      [self addRowLabel:setting.label at:y height:GWPanelFieldHeight];
      if (setting.rangeTitles == nil) {
        /* A field with a stepper (History). */
        NSTextField *field =
            [[NSTextField alloc] initWithFrame:NSMakeRect(x, y, 70, GWPanelFieldHeight)];
        [field setFont:PaneFont()];
        [field setTarget:self];
        [field setAction:@selector(controlChanged:)];
        [_pane addSubview:field];
        NSStepper *stepper = [[NSStepper alloc]
            initWithFrame:NSMakeRect(NSMaxX([field frame]) + 4, y, 16, GWPanelFieldHeight)];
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
      /* As wide as the pop-ups, so the controls line up. */
      NSSlider *slider =
          [[NSSlider alloc] initWithFrame:NSMakeRect(x, y, GWPrefsPopUpWidth, GWPanelFieldHeight)];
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
      NSFont *small = [NSFont systemFontOfSize:GWPrefsNoteFontSize];
      NSTextField *low = [self labelWithText:[setting.rangeTitles firstObject]];
      NSTextField *high = [self labelWithText:[setting.rangeTitles lastObject]];
      for (NSTextField *end in @[ low, high ]) {
        [end setFont:small];
        [end sizeToFit];
        [_pane addSubview:end];
      }
      [low setFrameOrigin:NSMakePoint(x, NSMaxY([slider frame]) + 2)];
      [high setFrameOrigin:NSMakePoint(NSMaxX([slider frame]) - NSWidth([high frame]),
                                       NSMaxY([slider frame]) + 2)];
      [self remember:slider for:setting];
      return NSMaxY([low frame]);
    }
    case GWSettingText: {
      [self addRowLabel:setting.label at:y height:GWPanelFieldHeight];
      NSTextField *field = [[NSTextField alloc]
          initWithFrame:NSMakeRect(x, y, [self controlWidth], GWPanelFieldHeight)];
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
      /* The editor's icon and name, with Choose under them. */
      static const CGFloat IconSide = 32;
      [self addRowLabel:setting.label at:y height:IconSide];
      _editorIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(x, y, IconSide, IconSide)];
      [_editorIcon setImageScaling:NSImageScaleProportionallyUpOrDown];
      [_pane addSubview:_editorIcon];
      NSTextField *name =
          [self labelWithText:GWLocalizedNoop(@"No Default Editor", @"Preferences")];
      CGFloat nameX = NSMaxX([_editorIcon frame]) + GWPrefsLabelGap;
      [name setFrame:NSMakeRect(nameX, y + floor((IconSide - NSHeight([name frame])) / 2),
                                _paneWidth - GWPrefsSideMargin - nameX, NSHeight([name frame]))];
      [[name cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
      [_pane addSubview:name];
      NSButton *choose = [self buttonTitled:GWLocalizedNoop(@"Choose...", @"Preferences")
                                     action:@selector(chooseApplication:)];
      [choose setFrameOrigin:NSMakePoint(x, NSMaxY([_editorIcon frame]) + GWPrefsLineGap)];
      [self remember:name for:setting];
      [_settingsByControl setObject:setting forKey:choose];
      return NSMaxY([choose frame]);
    }
    case GWSettingPathList:
      return [self addPathListFor:setting at:y];
  }
  return y;
}

- (CGFloat)addPathListFor:(GWSettingDescription *)setting at:(CGFloat)y
{
  CGFloat x = [self controlX];
  CGFloat width = [self controlWidth];
  [self addRowLabel:setting.label at:y height:GWPrefsCheckboxHeight];
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(x, y, width, 110)];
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
  CGFloat below = NSMaxY([scroll frame]) + GWPrefsLineGap;
  NSButton *add = [self buttonTitled:GWLocalizedNoop(@"Add", @"Preferences")
                              action:@selector(addHiddenPath:)];
  [add setFrameOrigin:NSMakePoint(x, below)];
  NSButton *remove = [self buttonTitled:GWLocalizedNoop(@"Remove", @"Preferences")
                                 action:@selector(removeHiddenPath:)];
  [remove setFrameOrigin:NSMakePoint(NSMaxX([add frame]) + GWPrefsLabelGap, below)];
  return NSMaxY([add frame]);
}

#pragma mark - Hidden Files tabs

/* The Hidden Files pane (S-PREF-106): a Files tab that edits one folder's
 * `.hidden` file and a Folders tab with the hidden paths.  Each tab's page
 * is built as a pane of its own, its label column in line with the
 * window's. */
- (CGFloat)addHiddenFilesTabsAt:(CGFloat)y
{
  NSTabView *tabs = [[NSTabView alloc]
      initWithFrame:NSMakeRect(GWPrefsSideMargin, y, _paneWidth - 2 * GWPrefsSideMargin, 400)];
  [tabs setFont:PaneFont()];
  NSRect content = [tabs contentRect];
  GWPreferencesPaneView *outer = _pane;
  CGFloat outerWidth = _paneWidth;
  CGFloat outerLabels = _labelRight;
  CGFloat inset = NSMinX([tabs frame]) + NSMinX(content);
  CGFloat outerWidest = _widestLabel;
  CGFloat lowest = 0;
  for (NSString *tab in @[ FilesTab, FoldersTab ]) {
    _pane = [[GWPreferencesPaneView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(content), 100)];
    _paneWidth = NSWidth(content);
    _labelRight = outerLabels - inset;
    _widestLabel = 0;
    CGFloat bottom = tab == FilesTab
                         ? [self addHiddenFileListsAt:GWPrefsTopMargin]
                         : [self addRowsOfPane:@"Hidden Files" at:GWPrefsTopMargin below:NO];
    lowest = MAX(lowest, bottom);
    /* A long label of a page widens the window's label column. */
    outerWidest = MAX(outerWidest, _widestLabel + inset);
    NSTabViewItem *item = [[NSTabViewItem alloc] initWithIdentifier:tab];
    [item setLabel:[self localized:tab]];
    [item setView:_pane];
    [tabs addTabViewItem:item];
  }
  _pane = outer;
  _paneWidth = outerWidth;
  _labelRight = outerLabels;
  _widestLabel = outerWidest;
  NSRect frame = [tabs frame];
  frame.size.height = NSHeight(frame) - NSHeight(content) + lowest + GWPrefsBottomMargin;
  [tabs setFrame:frame];
  [tabs selectTabViewItemWithIdentifier:_hiddenFilesTab];
  /* Told only now, so building the tabs does not count as a choice. */
  [tabs setDelegate:self];
  [_pane addSubview:tabs];
  return NSMaxY(frame);
}

- (void)tabView:(NSTabView *)tabView didSelectTabViewItem:(NSTabViewItem *)item
{
  _hiddenFilesTab = [item identifier];
}

/* A table of names in a bordered scroll view, without a header. */
- (NSTableView *)nameTableIn:(NSRect)frame
{
  NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
  [scroll setHasVerticalScroller:YES];
  [scroll setBorderType:NSBezelBorder];
  NSTableView *table = [[NSTableView alloc] initWithFrame:[[scroll contentView] bounds]];
  NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"name"];
  [column setWidth:NSWidth(frame) - 20];
  [column setEditable:NO];
  [table addTableColumn:column];
  [table setHeaderView:nil];
  [table setAllowsMultipleSelection:YES];
  [table setDataSource:self];
  [scroll setDocumentView:table];
  [_pane addSubview:scroll];
  return table;
}

/* A button that shows a picture only, sized as the toolkit's buttons. */
- (NSButton *)arrowButton:(NSString *)picture action:(SEL)action
{
  NSButton *button = [self buttonTitled:@"" action:action];
  [button setImage:[NSImage imageNamed:picture]];
  [button setImagePosition:NSImageOnly];
  [button setFrameSize:NSMakeSize(GWPanelButtonHeight + 8, GWPanelButtonHeight)];
  return button;
}

/* The Files tab: the folder's icon and name, its names in two lists, Hidden
 * and Shown, with the arrows that move the selected names across and Load
 * between them, and Activate changes under them, which writes the file. */
- (CGFloat)addHiddenFileListsAt:(CGFloat)y
{
  static const CGFloat IconSide = 32;
  CGFloat left = GWPrefsSideMargin;
  CGFloat width = _paneWidth - 2 * GWPrefsSideMargin;
  _folderIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(left, y, IconSide, IconSide)];
  [_folderIcon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [_pane addSubview:_folderIcon];
  _folderName = [self labelWithText:@""];
  [_folderName setFont:[NSFont boldSystemFontOfSize:GWPrefsFontSize]];
  CGFloat nameX = left + IconSide + GWPrefsLabelGap;
  [_folderName setFrame:NSMakeRect(nameX, y + floor((IconSide - NSHeight([_folderName frame])) / 2),
                                   left + width - nameX, NSHeight([_folderName frame]))];
  [[_folderName cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [_pane addSubview:_folderName];
  y += IconSide + GWPrefsRowGap;

  NSButton *load = [self buttonTitled:GWLocalizedNoop(@"Load", @"Preferences: Hidden Files")
                               action:@selector(loadHiddenNames:)];
  CGFloat middle = MAX(NSWidth([load frame]), GWPanelButtonHeight + 8);
  CGFloat listWidth = floor((width - middle - 2 * GWPrefsLabelGap) / 2);
  CGFloat shownX = left + width - listWidth;
  NSTextField *hiddenCaption =
      [self labelWithText:GWLocalizedNoop(@"Hidden files", @"Preferences: Hidden Files")];
  NSTextField *shownCaption =
      [self labelWithText:GWLocalizedNoop(@"Shown files", @"Preferences: Hidden Files")];
  [hiddenCaption
      setFrameOrigin:NSMakePoint(left + floor((listWidth - NSWidth([hiddenCaption frame])) / 2),
                                 y)];
  [shownCaption
      setFrameOrigin:NSMakePoint(shownX + floor((listWidth - NSWidth([shownCaption frame])) / 2),
                                 y)];
  [_pane addSubview:hiddenCaption];
  [_pane addSubview:shownCaption];
  y = NSMaxY([hiddenCaption frame]) + 4;
  _hiddenNamesTable = [self nameTableIn:NSMakeRect(left, y, listWidth, HiddenListHeight)];
  _shownNamesTable = [self nameTableIn:NSMakeRect(shownX, y, listWidth, HiddenListHeight)];
  /* Left to hide, right to show, as the names move.  The buttons stand in
   * a column as tall as the lists, so Tab goes from the Hidden list to the
   * buttons and on to the Shown list, as they read (S-PREF-006). */
  GWPreferencesPaneView *column = [[GWPreferencesPaneView alloc]
      initWithFrame:NSMakeRect(left + listWidth + GWPrefsLabelGap, y, middle, HiddenListHeight)];
  NSButton *hide = [self arrowButton:@"common_ArrowLeft" action:@selector(hideNames:)];
  NSButton *show = [self arrowButton:@"common_ArrowRight" action:@selector(showNames:)];
  CGFloat stack = 3 * GWPanelButtonHeight + 2 * GWPrefsLineGap;
  CGFloat buttonY = floor((HiddenListHeight - stack) / 2);
  for (NSButton *button in @[ hide, show, load ]) {
    [button removeFromSuperview];
    [button setFrameOrigin:NSMakePoint(floor((middle - NSWidth([button frame])) / 2), buttonY)];
    [column addSubview:button];
    buttonY += GWPanelButtonHeight + GWPrefsLineGap;
  }
  [_pane addSubview:column];
  y += HiddenListHeight + GWPrefsLineGap;

  NSTextField *note =
      [self labelWithText:GWLocalizedNoop(@"Select and move the files to hide or to show",
                                          @"Preferences: Hidden Files")];
  [note setFont:[NSFont systemFontOfSize:GWPrefsNoteFontSize]];
  [note setTextColor:[NSColor disabledControlTextColor]];
  [note sizeToFit];
  [note setFrameOrigin:NSMakePoint(left + floor((width - NSWidth([note frame])) / 2), y)];
  [_pane addSubview:note];
  y = NSMaxY([note frame]) + GWPrefsRowGap;
  _activateButton =
      [self buttonTitled:GWLocalizedNoop(@"Activate changes", @"Preferences: Hidden Files")
                  action:@selector(activateHiddenNames:)];
  [_activateButton
      setFrameOrigin:NSMakePoint(left + floor((width - NSWidth([_activateButton frame])) / 2), y)];
  [_activateButton setEnabled:NO];
  [self showHiddenFolder];
  return NSMaxY([_activateButton frame]);
}

/* The folder's icon and name, and its lists as last loaded. */
- (void)showHiddenFolder
{
  if (_folderName == nil) {
    return;
  }
  [_folderIcon setImage:[[NSWorkspace sharedWorkspace] iconForFile:_hiddenFolder]];
  [_folderName setStringValue:[[NSFileManager defaultManager] displayNameAtPath:_hiddenFolder]];
  [_hiddenNamesTable reloadData];
  [_shownNamesTable reloadData];
}

/* A single folder selected in any window becomes the folder of the Files
 * tab; the names of the one before are dropped unwritten, as the old
 * application drops them. */
- (void)selectionChanged:(NSNotification *)note
{
  id collection = [note object];
  NSString *folder = [collection respondsToSelector:@selector(pathOfOnlySelectedFolder)]
                         ? [collection pathOfOnlySelectedFolder]
                         : nil;
  if (folder == nil || [folder isEqualToString:_hiddenFolder]) {
    return;
  }
  _hiddenFolder = [folder copy];
  [_hiddenNames removeAllObjects];
  [_shownNames removeAllObjects];
  [_activateButton setEnabled:NO];
  [self showHiddenFolder];
}

/* Load reads the folder on a worker, as a folder can be slow to list. */
- (void)loadHiddenNames:(id)sender
{
  [NSThread detachNewThreadSelector:@selector(readHiddenNamesOf:)
                           toTarget:self
                         withObject:_hiddenFolder];
}

- (void)readHiddenNamesOf:(NSString *)folder
{
  @autoreleasepool {
    NSArray *read = @[
      folder, [GWHiddenPolicy hiddenNamesInFolder:folder],
      [GWHiddenPolicy hideableNamesInFolder:folder]
    ];
    [self performSelectorOnMainThread:@selector(takeHiddenNames:) withObject:read waitUntilDone:NO];
  }
}

/* The lists as read, unless another folder was chosen meanwhile.  A name
 * the file lists stays hidden whether or not the item is there now. */
- (void)takeHiddenNames:(NSArray *)read
{
  if (![[read objectAtIndex:0] isEqualToString:_hiddenFolder]) {
    return;
  }
  [_hiddenNames setArray:[read objectAtIndex:1]];
  [_shownNames setArray:[read objectAtIndex:2]];
  [_shownNames removeObjectsInArray:_hiddenNames];
  [_activateButton setEnabled:NO];
  [self showHiddenFolder];
}

/* Moves the selected names of one list to the end of the other. */
- (void)moveNamesFrom:(NSTableView *)table
                 list:(NSMutableArray *)from
                   to:(NSMutableArray *)to
               sorted:(BOOL)sorted
{
  NSIndexSet *rows = [table selectedRowIndexes];
  if ([rows count] == 0 || [rows lastIndex] >= [from count]) {
    return;
  }
  [to addObjectsFromArray:[from objectsAtIndexes:rows]];
  [from removeObjectsAtIndexes:rows];
  /* Shown names keep the name order they were loaded in. */
  if (sorted) {
    [to sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
      return GWCompareNames(a, b);
    }];
  }
  [_hiddenNamesTable deselectAll:nil];
  [_shownNamesTable deselectAll:nil];
  [_activateButton setEnabled:YES];
  [self showHiddenFolder];
}

- (void)hideNames:(id)sender
{
  [self moveNamesFrom:_shownNamesTable list:_shownNames to:_hiddenNames sorted:NO];
}

- (void)showNames:(id)sender
{
  [self moveNamesFrom:_hiddenNamesTable list:_hiddenNames to:_shownNames sorted:YES];
}

/* Writes the hidden names as the folder's `.hidden` file on a worker; the
 * windows showing the folder follow the file as any change in it. */
- (void)activateHiddenNames:(id)sender
{
  [_activateButton setEnabled:NO];
  [NSThread detachNewThreadSelector:@selector(writeHiddenNames:)
                           toTarget:self
                         withObject:@[ _hiddenFolder, [_hiddenNames copy] ]];
}

- (void)writeHiddenNames:(NSArray *)job
{
  @autoreleasepool {
    NSString *folder = [job objectAtIndex:0];
    if (![GWHiddenPolicy writeHiddenNames:[job objectAtIndex:1] inFolder:folder]) {
      [self performSelectorOnMainThread:@selector(hiddenNamesNotWritten:)
                             withObject:folder
                          waitUntilDone:NO];
    }
  }
}

- (void)hiddenNamesNotWritten:(NSString *)folder
{
  if ([folder isEqualToString:_hiddenFolder]) {
    [_activateButton setEnabled:YES];
  }
  GWShowAlert(GWLocalized(@"Workspace Preferences", @"window title"),
              [NSString stringWithFormat:GWLocalized(@"The hidden files of %@ could not be saved.",
                                                     @"Preferences: Hidden Files"),
                                         [folder lastPathComponent]]);
}

#pragma mark - Desktop background

/* The Background rows (S-PREF-107): not a described setting, since it is one
 * record of `desktopinfo` that the desktop follows (S-DESK-029). */
- (CGFloat)addBackgroundAt:(CGFloat)y
{
  CGFloat x = [self controlX];
  [self addRowLabel:GWLocalizedNoop(@"Background:", @"Preferences")
                 at:y
             height:GWPanelButtonHeight];
  _colorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(x, y, 44, GWPanelButtonHeight)];
  [_colorWell setTarget:self];
  [_colorWell setAction:@selector(backgroundChanged:)];
  [_pane addSubview:_colorWell];
  y = NSMaxY([_colorWell frame]) + GWPrefsRowGap;
  NSButton *choose = [self buttonTitled:GWLocalizedNoop(@"Choose...", @"Preferences")
                                 action:@selector(chooseBackground:)];
  [choose setFrameOrigin:NSMakePoint(_paneWidth - GWPrefsSideMargin - NSWidth([choose frame]), y)];
  [choose setAutoresizingMask:NSViewMinXMargin];
  _useImage = [self
      checkboxTitled:GWLocalizedNoop(@"Use image", @"Preferences")
                  at:NSMakePoint(x,
                                 y + floor((NSHeight([choose frame]) - GWPrefsCheckboxHeight) / 2))
              action:@selector(backgroundChanged:)];
  _imageName = [self labelWithText:@""];
  [_imageName
      setFrame:NSMakeRect(NSMaxX([_useImage frame]) + GWPrefsLabelGap, NSMinY([_useImage frame]),
                          NSMinX([choose frame]) - NSMaxX([_useImage frame]) - 2 * GWPrefsLabelGap,
                          NSHeight([_useImage frame]))];
  [[_imageName cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [_imageName setAutoresizingMask:NSViewWidthSizable];
  [_pane addSubview:_imageName];
  y = NSMaxY([choose frame]) + GWPrefsRowGap;
  [self addRowLabel:GWLocalizedNoop(@"Placement:", @"Preferences") at:y height:GWPanelButtonHeight];
  _imageStyle = [self popUpWithTitles:@[
    GWLocalizedNoop(@"Center", @"Preferences"), GWLocalizedNoop(@"Fit", @"Preferences"),
    GWLocalizedNoop(@"Tile", @"Preferences"), GWLocalizedNoop(@"Scale", @"Preferences")
  ]
                                   at:y
                               action:@selector(backgroundChanged:)];
  y = NSMaxY([_imageStyle frame]) + GWPrefsLineGap;
  /* Shaped as the screen, so the placement shows as it will be, and low
   * enough that the pane still fits on the smallest screen (S-PREF-001). */
  NSSize screen = [self screenSize];
  CGFloat width =
      MIN(NSWidth([_imageStyle frame]), round(PreviewHeight * screen.width / screen.height));
  _picturePreview = [[GWPictureDropView alloc]
      initWithFrame:NSMakeRect(x, y, width, round(width * screen.height / screen.width))];
  _picturePreview.preferences = self;
  [_pane addSubview:_picturePreview];
  return NSMaxY([_picturePreview frame]);
}

- (NSSize)screenSize
{
  NSSize size = [[NSScreen mainScreen] frame].size;
  return size.width > 0 && size.height > 0 ? size : NSMakeSize(4, 3);
}

- (void)refreshBackground
{
  NSDictionary *info = [GWPreferencesDescriptions desktopBackgroundIn:[self defaults]];
  [_colorWell setColor:GWBackgroundColorFromRecord([info objectForKey:@"backcolor"])];
  [_useImage setState:[[info objectForKey:@"usebackimage"] boolValue] ? NSOnState : NSOffState];
  [_imageName setStringValue:[[info objectForKey:@"imagepath"] lastPathComponent] ?: @""];
  [_imageStyle selectItemAtIndex:MAX(0, MIN(3, [[info objectForKey:@"imagestyle"] integerValue]))];
  NSString *path =
      [[info objectForKey:@"usebackimage"] boolValue] ? [info objectForKey:@"imagepath"] : nil;
  _picturePreview.prompt =
      path == nil ? [self localized:GWLocalizedNoop(@"Drop a picture file here", @"Preferences")]
                  : nil;
  if (path != nil && ![path isEqualToString:_previewPath]) {
    /* The picture is read off the main thread; the preview shows the color
     * alone until it is there. */
    _previewPath = [path copy];
    _previewPicture = nil;
    [NSThread detachNewThreadSelector:@selector(readPreviewPicture:) toTarget:self withObject:path];
  }
  else if (path == nil) {
    _previewPath = nil;
    _previewPicture = nil;
  }
  [self renderPreview];
}

- (void)readPreviewPicture:(NSString *)path
{
  @autoreleasepool {
    NSData *data = [NSData dataWithContentsOfFile:path] ?: [NSData data];
    [self performSelectorOnMainThread:@selector(takePreviewPicture:)
                           withObject:@[ path, data ]
                        waitUntilDone:NO];
  }
}

/* The picture as read, unless another was chosen meanwhile. */
- (void)takePreviewPicture:(NSArray *)read
{
  if (![[read objectAtIndex:0] isEqualToString:_previewPath]) {
    return;
  }
  _previewPicture = [[NSImage alloc] initWithData:[read objectAtIndex:1]];
  [self renderPreview];
}

/* The desktop's own rendering (S-DESK-028) at the preview's scale: the
 * picture keeps its size relative to the screen. */
- (void)renderPreview
{
  if (_picturePreview == nil) {
    return;
  }
  NSSize size = [_picturePreview bounds].size;
  CGFloat scale = size.width / [self screenSize].width;
  NSImageRep *rep = [_previewPicture bestRepresentationForDevice:nil];
  NSSize picture = rep != nil && [rep pixelsWide] > 0
                       ? NSMakeSize([rep pixelsWide], [rep pixelsHigh])
                       : [_previewPicture size];
  _picturePreview.preview =
      GWBackgroundRendering(_previewPicture != nil ? GWDrawablePicture(_previewPicture) : nil,
                            NSMakeSize(picture.width * scale, picture.height * scale),
                            [_colorWell color], size, [_imageStyle indexOfSelectedItem]);
  [_picturePreview setNeedsDisplay:YES];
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
  [self refreshBackground];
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
        /* Kept while the user types in it; a pane being built is in no
         * window yet, so it shows the value (the default program too). */
        if ([control currentEditor] == nil) {
          [control setStringValue:value ?: @""];
        }
        /* Not selectable while the Terminal service is used (S-PREF-101). */
        [(NSTextField *)control setEditable:enabled];
        [(NSTextField *)control setSelectable:enabled];
        break;
      case GWSettingApplication: {
        NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:value];
        [_editorIcon setImage:path == nil ? nil : [[NSWorkspace sharedWorkspace] iconForFile:path]];
        [control setStringValue:[value length] == 0 ? [self localized:@"No Default Editor"]
                                : path == nil
                                    ? [NSString
                                          stringWithFormat:GWLocalized(
                                                               @"%@ seems not a valid application!",
                                                               @"Preferences"),
                                                           value]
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
    GWShowAlert(GWLocalized(@"Workspace Preferences", @"window title"),
                [NSString stringWithFormat:GWLocalized(@"%@ is not valid.", @"Preferences"), text]);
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
    GWShowAlert(
        GWLocalized(@"Workspace Preferences", @"window title"),
        [NSString stringWithFormat:GWLocalized(@"%@ is not a valid application!", @"Preferences"),
                                   [path lastPathComponent]]);
    return;
  }
  [GWPreferencesDescriptions setValue:[[path lastPathComponent] stringByDeletingPathExtension]
                                   of:setting
                                   in:[self defaults]];
  [self refreshValues];
}

#pragma mark - Hidden folders

/* The rows of the hidden paths' table and of the Files tab's lists. */
- (NSArray *)rowsOfTable:(NSTableView *)table
{
  return table == _hiddenNamesTable  ? _hiddenNames
         : table == _shownNamesTable ? _shownNames
                                     : _hiddenPaths;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
  return (NSInteger)[[self rowsOfTable:table] count];
}

- (id)tableView:(NSTableView *)table
    objectValueForTableColumn:(NSTableColumn *)column
                          row:(NSInteger)row
{
  return [[self rowsOfTable:table] objectAtIndex:(NSUInteger)row];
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
