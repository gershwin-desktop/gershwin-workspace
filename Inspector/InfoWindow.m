/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoWindow.h"
#import "AppearanceMetrics.h"
#import "FSNBrowser.h"
#import "FSNPreviewProvider.h"
#import "FSNFunctions.h"
#import "FSNRenameController.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FinderInfoModel.h"
#import "InfoControls.h"
#import "InfoModel.h"
#import "SummaryInfoModel.h"

/* The sections in the order they are shown; the keys name them in the
 * defaults and are the English titles. */
static NSString *const InfoSectionComments = @"Comments";
static NSString *const InfoSectionGeneral = @"General";
static NSString *const InfoSectionName = @"Name & Extension";
static NSString *const InfoSectionPreview = @"Preview";
static NSString *const InfoSectionPermissions = @"Ownership & Permissions";
#ifdef INFO_HAS_UNIX
static NSString *const InfoSectionUnix = @"Unix";
#endif

/* Which sections are open; one choice for every Info window. */
static NSString *const InfoOpenSectionsKey = @"InfoWindowOpenSections";

/* Where the next new window goes; each one is cascaded from the last. */
static NSPoint nextTopLeft = { 0, 0 };

static NSArray *sectionKeys(void)
{
  return [NSArray arrayWithObjects:InfoSectionComments, InfoSectionGeneral, InfoSectionName,
                                   InfoSectionPreview, InfoSectionPermissions,
#ifdef INFO_HAS_UNIX
                                   InfoSectionUnix,
#endif
                                   nil];
}

static NSArray *openSectionKeys(void)
{
  NSArray *open = [[NSUserDefaults standardUserDefaults] arrayForKey:InfoOpenSectionsKey];

  /* What the item is comes first; the rest is asked for. */
  return open ? open : [NSArray arrayWithObject:InfoSectionGeneral];
}

/* The theme has no disclosure triangle, so one is drawn: pointing right
 * when the section is closed, down when it is open. */
static NSImage *disclosureImage(BOOL open)
{
  CGFloat side = METRICS_INFO_DISCLOSURE_SIDE;
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(side, side)] autorelease];
  NSBezierPath *p = [NSBezierPath bezierPath];
  CGFloat inset = 3.0;

  if (open) {
    [p moveToPoint:NSMakePoint(inset - 1, side - inset - 1)];
    [p lineToPoint:NSMakePoint(side - inset + 1, side - inset - 1)];
    [p lineToPoint:NSMakePoint(side / 2, inset)];
  }
  else {
    [p moveToPoint:NSMakePoint(inset + 1, side - inset + 1)];
    [p lineToPoint:NSMakePoint(side - inset, side / 2)];
    [p lineToPoint:NSMakePoint(inset + 1, inset - 1)];
  }
  [p closePath];
  [image lockFocus];
  [[NSColor darkGrayColor] set];
  [p fill];
  [image unlockFocus];
  return image;
}

static NSString *accessTitle(InfoAccess access)
{
  switch (access) {
    case InfoAccessReadWrite:
      return NSLocalizedString(@"Read & Write", @"Info access");
    case InfoAccessReadOnly:
      return NSLocalizedString(@"Read only", @"Info access");
    case InfoAccessWriteOnly:
      return NSLocalizedString(@"Write only (Drop Box)", @"Info access");
    default:
      return NSLocalizedString(@"No Access", @"Info access");
  }
}

@interface InfoWindow (Private)
- (void)buildWindow;
- (void)layoutSections;
- (void)startSizing;
#ifdef INFO_HAS_UNIX
- (void)refreshModeControlsEnabled:(BOOL)canChange;
- (void)refreshUnixInfo;
#endif
- (void)refreshACLEnabled:(BOOL)canChange;
- (void)saveComment;
- (void)fileSystemDidChange:(NSNotification *)notification;
- (void)volumeNameDidChange:(NSNotification *)notification;
- (NSString *)editableName;
- (void)updatePreviewOfNode:(FSNode *)node;
@end

@implementation InfoWindow

- (id)initWithPath:(NSString *)path labelWriter:(id)writer
{
  self = [super init];
  if (self) {
    _info = [[InfoModel modelForPath:path] retain];
    if (_info == nil) {
      [self release];
      return nil;
    }
    _path = [path copy];
    _labelWriter = writer;
    _disclosures = [NSMutableArray new];
    _bodies = [NSMutableArray new];
    [self buildWindow];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(fileSystemDidChange:)
                                                 name:@"GWFileSystemDidChangeNotification"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(volumeNameDidChange:)
                                                 name:FSNVolumeNameDidChangeNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_sizer cancel];
  [_sizer release];
  [_window setDelegate:nil];
  [_window release];
  [_path release];
  [_info release];
  [_disclosures release];
  [_bodies release];
  [_executeBoxes release];
  [_specialBoxes release];
  [_unixRows release];
  [_providedPreview release];
  [_previewStamp release];
  [super dealloc];
}

- (NSString *)path
{
  return _path;
}

- (NSWindow *)window
{
  return _window;
}

+ (NSPoint)cascadeStartAfter:(NSPoint)last forSize:(NSSize)size inArea:(NSRect)visible
{
  /* A window taller than the screen loses its bottom wherever it goes;
   * it is placed well while its upper half shows. */
  CGFloat shownHeight = MIN(size.height, NSHeight(visible) / 2);

  if (NSEqualPoints(last, NSZeroPoint) || last.y - shownHeight < NSMinY(visible) ||
      last.x + size.width > NSMaxX(visible)) {
    /* Right of the middle, where viewers seldom keep their items. */
    return NSMakePoint(NSMidX(visible) + METRICS_INFO_WIN_WIDTH / 2,
                       NSMaxY(visible) - METRICS_SPACE_24);
  }
  return last;
}

- (void)show
{
  if ([_window isVisible] == NO) {
    nextTopLeft = [InfoWindow cascadeStartAfter:nextTopLeft
                                        forSize:[_window frame].size
                                         inArea:[[NSScreen mainScreen] visibleFrame]];
    nextTopLeft = [_window cascadeTopLeftFromPoint:nextTopLeft];
  }
  [self refresh];
  [self startSizing];
  [_window makeKeyAndOrderFront:nil];
  /* Nothing is being edited until the user clicks into a field. */
  [_window makeFirstResponder:nil];
}

#pragma mark - Building

- (NSTextField *)addRowTo:(NSView *)body caption:(NSString *)caption y:(CGFloat *)y
{
  return [self addRowTo:body caption:caption lines:1 y:y];
}

- (NSTextField *)addRowTo:(NSView *)body
                  caption:(NSString *)caption
                    lines:(NSUInteger)lines
                        y:(CGFloat *)y
{
  return InfoAddRow(body, caption, METRICS_INFO_WIN_WIDTH, lines, y);
}

- (NSPopUpButton *)addPopUpTo:(NSView *)body
                      caption:(NSString *)caption
                            x:(CGFloat)x
                            y:(CGFloat *)y
                       action:(SEL)action
{
  NSPopUpButton *p = [[NSPopUpButton alloc]
      initWithFrame:NSMakeRect(x, *y, METRICS_INFO_WIN_WIDTH - x - METRICS_INFO_SIDE_MARGIN,
                               METRICS_TEXT_INPUT_FIELD_HEIGHT)
          pullsDown:NO];
  NSTextField *cap = InfoMakeText(METRICS_FONT_SYSTEM_BOLD_11, NSRightTextAlignment);

  [cap setSelectable:NO];
  [cap setStringValue:caption];
  [cap setFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN,
                           *y + (METRICS_TEXT_INPUT_FIELD_HEIGHT - METRICS_INFO_LINE_HEIGHT) / 2,
                           METRICS_INFO_CAPTION_WIDTH, METRICS_INFO_LINE_HEIGHT)];
  [p setTarget:self];
  [p setAction:action];
  [body addSubview:cap];
  [body addSubview:p];
  [cap release];
  [p release];
  *y += METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_INFO_LINE_GAP;
  return p;
}

- (NSButton *)addCheckBoxTo:(NSView *)body title:(NSString *)title y:(CGFloat *)y action:(SEL)action
{
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  NSButton *b = [[NSButton alloc]
      initWithFrame:NSMakeRect(valueX, *y,
                               METRICS_INFO_WIN_WIDTH - valueX - METRICS_INFO_SIDE_MARGIN,
                               METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP)];

  [b setButtonType:NSSwitchButton];
  [b setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [b setTitle:title];
  [b setTarget:self];
  [b setAction:action];
  [body addSubview:b];
  [b release];
  *y += METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP * 2;
  return b;
}

- (NSView *)newBodyOfHeight:(CGFloat)height
{
  return [[InfoFlippedView alloc] initWithFrame:NSMakeRect(0, 0, METRICS_INFO_WIN_WIDTH, height)];
}

- (NSView *)buildComments
{
  CGFloat w = METRICS_INFO_WIN_WIDTH - 2 * METRICS_INFO_SIDE_MARGIN;
  CGFloat h = 3 * METRICS_INFO_LINE_HEIGHT + METRICS_SPACE_8;
  NSView *body = [self newBodyOfHeight:h];
  NSScrollView *scroll =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, 0, w, h)];
  NSSize content = [NSScrollView contentSizeForFrameSize:NSMakeSize(w, h)
                                   hasHorizontalScroller:NO
                                     hasVerticalScroller:YES
                                              borderType:NSBezelBorder];

  [scroll setBorderType:NSBezelBorder];
  [scroll setHasVerticalScroller:YES];
  /* A field until the comment outgrows it, without an empty scroller. */
  [scroll setAutohidesScrollers:YES];
  _commentView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, content.width, content.height)];
  [_commentView setAutoresizingMask:NSViewWidthSizable];
  [_commentView setMinSize:NSMakeSize(0, content.height)];
  [_commentView setMaxSize:NSMakeSize(1.0e7, 1.0e7)];
  [_commentView setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [_commentView setRichText:NO];
  [_commentView setVerticallyResizable:YES];
  [_commentView setHorizontallyResizable:NO];
  [[_commentView textContainer] setWidthTracksTextView:YES];
  /* Saved when the user leaves the field or closes the window. */
  [_commentView setDelegate:(id)self];
  [scroll setDocumentView:_commentView];
  [_commentView release];
  [body addSubview:scroll];
  [scroll release];
  return [body autorelease];
}

- (NSString *)volumeFormat
{
  return [InfoModel formatDescriptionForFileSystemType:
                      [[FSNodeRep sharedInstance] fileSystemTypeOfVolumeAtPath:_path]];
}

- (NSView *)buildGeneral
{
  NSView *body = [self newBodyOfHeight:0];
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  CGFloat y = 0;

  _kindValue = [self addRowTo:body caption:NSLocalizedString(@"Kind:", @"Info caption") y:&y];
  if ([_info isVolumeRoot]) {
    /* A disk whose format is not known has no Format row, rather than an
     * empty one. */
    if ([self volumeFormat] != nil) {
      _formatValue = [self addRowTo:body
                            caption:NSLocalizedString(@"Format:", @"Info caption")
                                  y:&y];
    }
    _capacityValue = [self addRowTo:body
                            caption:NSLocalizedString(@"Capacity:", @"Info caption")
                                  y:&y];
    _availableValue = [self addRowTo:body
                             caption:NSLocalizedString(@"Available:", @"Info caption")
                                   y:&y];
    _sizeValue = [self addRowTo:body caption:NSLocalizedString(@"Used:", @"Info caption") y:&y];
  }
  else {
    /* A folder's size is followed by the number of items it holds. */
    _sizeValue = [self addRowTo:body
                        caption:NSLocalizedString(@"Size:", @"Info caption")
                          lines:[_info isDirectory] ? 2 : 1
                              y:&y];
  }
  _whereValue = [self addRowTo:body caption:NSLocalizedString(@"Where:", @"Info caption") y:&y];
  if ([_info creationDate] != nil) {
    _createdValue = [self addRowTo:body
                           caption:NSLocalizedString(@"Created:", @"Info caption")
                                 y:&y];
  }
  _modifiedValue = [self addRowTo:body
                          caption:NSLocalizedString(@"Modified:", @"Info caption")
                                y:&y];
  if ([_info applicationVersion] != nil) {
    _versionValue = [self addRowTo:body
                           caption:NSLocalizedString(@"Version:", @"Info caption")
                                 y:&y];
  }
  if ([_info isAlias]) {
    _originalValue = [self addRowTo:body
                            caption:NSLocalizedString(@"Original:", @"Info caption")
                                  y:&y];
  }
  y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;
  _labelPopUp = [self addPopUpTo:body
                         caption:NSLocalizedString(@"Label:", @"Info caption")
                               x:valueX
                               y:&y
                          action:@selector(labelChanged:)];
  y += METRICS_INFO_LINE_GAP;
  /* A folder's FinderInfo has no stationery flag. */
  if ([_info isDirectory] == NO) {
    _stationeryBox = [self addCheckBoxTo:body
                                   title:NSLocalizedString(@"Stationery Pad", @"Info check box")
                                       y:&y
                                  action:@selector(stationeryChanged:)];
  }
  if ([FinderInfoModel supportsLocking]) {
    _lockedBox = [self addCheckBoxTo:body
                               title:NSLocalizedString(@"Locked", @"Info check box")
                                   y:&y
                              action:@selector(lockedChanged:)];
  }
  [body setFrameSize:NSMakeSize(METRICS_INFO_WIN_WIDTH, y)];
  return [body autorelease];
}

- (NSView *)buildName
{
  CGFloat w = METRICS_INFO_WIN_WIDTH - 2 * METRICS_INFO_SIDE_MARGIN;
  NSView *body = [self newBodyOfHeight:0];
  CGFloat y = 0;

  _nameField = [[NSTextField alloc]
      initWithFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, y, w, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [_nameField setFont:METRICS_FONT_SYSTEM_REGULAR_11];
  [_nameField setTarget:self];
  [_nameField setAction:@selector(nameChanged:)];
  [body addSubview:_nameField];
  [_nameField release];
  y += METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_INFO_LINE_GAP * 2;

  /* A folder's extension is part of what it is (a package), not hidden. */
  if ([_info isDirectory] == NO) {
    _hideExtensionBox = [[NSButton alloc]
        initWithFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, y, w,
                                 METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP)];
    [_hideExtensionBox setButtonType:NSSwitchButton];
    [_hideExtensionBox setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_hideExtensionBox setTitle:NSLocalizedString(@"Hide extension", @"Info check box")];
    [_hideExtensionBox setTarget:self];
    [_hideExtensionBox setAction:@selector(hideExtensionChanged:)];
    [body addSubview:_hideExtensionBox];
    [_hideExtensionBox release];
    y += METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP;
  }
  [body setFrameSize:NSMakeSize(METRICS_INFO_WIN_WIDTH, y)];
  return [body autorelease];
}

- (NSView *)buildPreview
{
  NSView *body = [self newBodyOfHeight:METRICS_INFO_PREVIEW_SIDE];

  _previewView = [[NSImageView alloc]
      initWithFrame:NSMakeRect((METRICS_INFO_WIN_WIDTH - METRICS_INFO_PREVIEW_SIDE) / 2, 0,
                               METRICS_INFO_PREVIEW_SIDE, METRICS_INFO_PREVIEW_SIDE)];
  [_previewView setImageScaling:NSScaleProportionally];
  [_previewView setImageFrameStyle:NSImageFrameNone];
  [body addSubview:_previewView];
  [_previewView release];
  return [body autorelease];
}

/* The contents as the column view's preview column shows them, from the
 * same provider; the icon, or the picture's thumbnail, for what it cannot
 * show. Made again only when the item or its contents changed, so a
 * refresh for anything else leaves it be. */
- (void)updatePreviewOfNode:(FSNode *)node
{
  id<FSNPreviewProvider> provider = [FSNBrowser previewProvider];
  NSString *stamp = [NSString stringWithFormat:@"%@ %@", _path, [node modificationDate]];
  NSView *provided = nil;

  if ([stamp isEqual:_previewStamp]) {
    return;
  }
  ASSIGN(_previewStamp, stamp);

  [_providedPreview removeFromSuperview];
  DESTROY(_providedPreview);
  if (provider != nil) {
    provided = [provider previewViewForPath:_path frame:[_previewView frame]];
  }
  if (provided != nil) {
    ASSIGN(_providedPreview, provided);
    [[_previewView superview] addSubview:provided];
    [_previewView setHidden:YES];
  }
  else {
    NSImage *thumb = [[FSNodeRep sharedInstance] thumbnailForPath:_path];

    [_previewView
        setImage:thumb ? thumb
                       : [[FSNodeRep sharedInstance] iconOfSize:(int)METRICS_INFO_PREVIEW_SIDE
                                                        forNode:node]];
    [_previewView setHidden:NO];
  }
}

#ifdef INFO_HAS_UNIX
/* A caption of the window's right-aligned kind at the row of a control that
 * is `height` high. */
- (void)addCaption:(NSString *)caption to:(NSView *)body y:(CGFloat)y height:(CGFloat)height
{
  NSTextField *cap = InfoMakeText(METRICS_FONT_SYSTEM_BOLD_11, NSRightTextAlignment);

  [cap setSelectable:NO];
  [cap setStringValue:caption];
  [cap setFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, y + (height - METRICS_INFO_LINE_HEIGHT) / 2,
                           METRICS_INFO_CAPTION_WIDTH, METRICS_INFO_LINE_HEIGHT)];
  [body addSubview:cap];
  [cap release];
}

/* A row of three check boxes beside a caption; the boxes are collected in
 * `boxes` with the tag each is given. */
- (void)addCheckBoxRowTo:(NSView *)body
                 caption:(NSString *)caption
                  titles:(NSArray *)titles
                    tags:(const NSInteger *)tags
                   boxes:(NSMutableArray *)boxes
                       y:(CGFloat *)y
                  action:(SEL)action
{
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  CGFloat w = (METRICS_INFO_WIN_WIDTH - valueX - METRICS_INFO_SIDE_MARGIN) / [titles count];
  NSUInteger i;

  [self addCaption:caption
                to:body
                 y:*y
            height:METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP];
  for (i = 0; i < [titles count]; i++) {
    NSButton *b = [[NSButton alloc]
        initWithFrame:NSMakeRect(valueX + i * w, *y, w,
                                 METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP)];

    [b setButtonType:NSSwitchButton];
    [b setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [b setTitle:[titles objectAtIndex:i]];
    [b setTag:tags[i]];
    [b setTarget:self];
    [b setAction:action];
    [body addSubview:b];
    [boxes addObject:b];
    [b release];
  }
  *y += METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP * 2;
}

#endif /* INFO_HAS_UNIX */

- (NSView *)buildPermissions
{
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  NSView *body = [self newBodyOfHeight:0];
  CGFloat y = 0;

  /* Owner and group each get a name row and an access row of their own, so
     neither a long account name nor a long translated access choice has to
     share a line with the other. */
  _youCanValue = [self addRowTo:body caption:NSLocalizedString(@"You can:", @"Info caption") y:&y];
  y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;

  _ownerValue = [self addRowTo:body caption:NSLocalizedString(@"Owner:", @"Info caption") y:&y];
  _ownerAccess = [self addPopUpTo:body
                          caption:NSLocalizedString(@"Access:", @"Info caption")
                                x:valueX
                                y:&y
                           action:@selector(accessChanged:)];
  [_ownerAccess setTag:InfoClassOwner];
  y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;

  _groupValue = [self addRowTo:body caption:NSLocalizedString(@"Group:", @"Info caption") y:&y];
  _groupAccess = [self addPopUpTo:body
                          caption:NSLocalizedString(@"Access:", @"Info caption")
                                x:valueX
                                y:&y
                           action:@selector(accessChanged:)];
  [_groupAccess setTag:InfoClassGroup];
  y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;

  _othersAccess = [self addPopUpTo:body
                           caption:NSLocalizedString(@"Others:", @"Info caption")
                                 x:valueX
                                 y:&y
                            action:@selector(accessChanged:)];
  [_othersAccess setTag:InfoClassOthers];

#ifdef INFO_HAS_ACL
  {
    CGFloat w = METRICS_INFO_WIN_WIDTH - 2 * METRICS_INFO_SIDE_MARGIN;
    CGFloat h = 4 * METRICS_INFO_LINE_HEIGHT + METRICS_SPACE_8;
    NSScrollView *scroll;
    NSSize content;

    y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;
    _aclNote = [self addRowTo:body caption:NSLocalizedString(@"ACL:", @"Info caption") y:&y];
    scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN, y, w, h)];
    content = [NSScrollView contentSizeForFrameSize:NSMakeSize(w, h)
                              hasHorizontalScroller:NO
                                hasVerticalScroller:YES
                                         borderType:NSBezelBorder];
    [scroll setBorderType:NSBezelBorder];
    [scroll setHasVerticalScroller:YES];
    [scroll setAutohidesScrollers:YES];
    _aclView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, content.width, content.height)];
    [_aclView setAutoresizingMask:NSViewWidthSizable];
    [_aclView setMinSize:NSMakeSize(0, content.height)];
    [_aclView setMaxSize:NSMakeSize(1.0e7, 1.0e7)];
    [_aclView setFont:[NSFont userFixedPitchFontOfSize:METRICS_FONT_SYSTEM_REGULAR_11.pointSize]];
    [_aclView setRichText:NO];
    [_aclView setVerticallyResizable:YES];
    [_aclView setHorizontallyResizable:NO];
    [[_aclView textContainer] setWidthTracksTextView:YES];
    [scroll setDocumentView:_aclView];
    [_aclView release];
    [body addSubview:scroll];
    [scroll release];
    y += h + METRICS_INFO_LINE_GAP * 2;

    /* Applied on request: a half-typed entry must never reach the file. */
    _aclApply = [[NSButton alloc]
        initWithFrame:NSMakeRect(METRICS_INFO_WIN_WIDTH - METRICS_INFO_SIDE_MARGIN - 110.0, y,
                                 110.0, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
    [_aclApply setButtonType:NSMomentaryPushInButton];
    [_aclApply setBezelStyle:NSRoundedBezelStyle];
    [_aclApply setFont:METRICS_FONT_SYSTEM_REGULAR_11];
    [_aclApply setTitle:NSLocalizedString(@"Apply ACL", @"Info button")];
    [_aclApply setTarget:self];
    [_aclApply setAction:@selector(aclApply:)];
    [body addSubview:_aclApply];
    [_aclApply release];
    y += METRICS_TEXT_INPUT_FIELD_HEIGHT;
  }
#endif
  [body setFrameSize:NSMakeSize(METRICS_INFO_WIN_WIDTH, y)];
  return [body autorelease];
}

#ifdef INFO_HAS_UNIX
/* What lstat() says; rows whose value the system does not know are hidden
 * by -layoutUnixRows, never shown with a guess. */
- (NSView *)buildUnix
{
  static NSString *const rows[][2] = {
    { @"Inode:", @"inode" },
    { @"Device:", @"device" },
    { @"Links:", @"links" },
    { @"Size:", @"size" },
    { @"On disk:", @"disk" },
    { @"Block size:", @"blksize" },
    { @"Device ID:", @"rdev" },
    { @"Accessed:", @"atime" },
    { @"Modified:", @"mtime" },
    { @"Changed:", @"ctime" },
    { @"Born:", @"btime" },
    { @"Link target:", @"target" },
  };
  CGFloat valueX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_CAPTION_WIDTH + METRICS_SPACE_8;
  NSView *body = [self newBodyOfHeight:0];
  CGFloat y = 0;
  NSUInteger i;
  static const NSInteger classTags[] = { InfoClassOwner, InfoClassGroup, InfoClassOthers };
  static const NSInteger specialTags[] = { InfoSpecialSetUID, InfoSpecialSetGID,
                                           InfoSpecialSticky };

  /* The same permissions as numbers, for those who think in them; the
     access pop-ups, the check boxes and this field show one mode. */
  _modeField = [[NSTextField alloc]
      initWithFrame:NSMakeRect(valueX, y, 56.0, METRICS_TEXT_INPUT_FIELD_HEIGHT)];
  [self addCaption:NSLocalizedString(@"Mode:", @"Info caption")
                to:body
                 y:y
            height:METRICS_TEXT_INPUT_FIELD_HEIGHT];
  [_modeField setFont:[NSFont userFixedPitchFontOfSize:METRICS_FONT_SYSTEM_REGULAR_11.pointSize]];
  [_modeField setTarget:self];
  [_modeField setAction:@selector(modeChanged:)];
  [body addSubview:_modeField];
  [_modeField release];
  y += METRICS_TEXT_INPUT_FIELD_HEIGHT + METRICS_INFO_LINE_GAP;

  /* The access pop-ups have no execute choice: a program stays a program
     whatever access is chosen, and this is how a script becomes one. */
  _executeBoxes = [NSMutableArray new];
  [self addCheckBoxRowTo:body
                 caption:NSLocalizedString(@"Execute:", @"Info caption")
                  titles:[NSArray arrayWithObjects:NSLocalizedString(@"Owner", @"Info check box"),
                                                   NSLocalizedString(@"Group", @"Info check box"),
                                                   NSLocalizedString(@"Others", @"Info check box"),
                                                   nil]
                    tags:classTags
                   boxes:_executeBoxes
                       y:&y
                  action:@selector(executeChanged:)];
  _specialBoxes = [NSMutableArray new];
  [self addCheckBoxRowTo:body
                 caption:NSLocalizedString(@"Special:", @"Info caption")
                  titles:[NSArray arrayWithObjects:NSLocalizedString(@"setuid", @"Info check box"),
                                                   NSLocalizedString(@"setgid", @"Info check box"),
                                                   NSLocalizedString(@"sticky", @"Info check box"),
                                                   nil]
                    tags:specialTags
                   boxes:_specialBoxes
                       y:&y
                  action:@selector(specialChanged:)];
  y += METRICS_SPACE_8 - METRICS_INFO_LINE_GAP;
  _unixRowsTop = y;

  _unixRows = [NSMutableArray new];
  for (i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
    NSTextField *value = [self addRowTo:body
                                caption:NSLocalizedString(rows[i][0], @"Info caption")
                                      y:&y];
    NSView *caption = [[body subviews] objectAtIndex:[[body subviews] count] - 2];

    [_unixRows addObject:[NSDictionary dictionaryWithObjectsAndKeys:caption, @"caption", value,
                                                                    @"value", rows[i][1], @"key",
                                                                    nil]];
  }
  [body setFrameSize:NSMakeSize(METRICS_INFO_WIN_WIDTH, y)];
  _unixBody = body;
  return [body autorelease];
}
#endif

- (void)addSection:(NSString *)key body:(NSView *)body open:(BOOL)open
{
  NSView *content = [_window contentView];
  NSButton *b = [[NSButton alloc] initWithFrame:NSZeroRect];

  [b setButtonType:NSToggleButton];
  [b setBordered:NO];
  [b setImage:disclosureImage(NO)];
  [b setAlternateImage:disclosureImage(YES)];
  [b setImagePosition:NSImageLeft];
  [b setAlignment:NSLeftTextAlignment];
  [b setFont:METRICS_FONT_SYSTEM_BOLD_11];
  [b setTitle:NSLocalizedString(key, @"Info section")];
  [b setState:open ? NSOnState : NSOffState];
  [b setTarget:self];
  [b setAction:@selector(toggleSection:)];
  [content addSubview:b];
  [content addSubview:body];
  [_disclosures addObject:b];
  [_bodies addObject:body];
  [b release];
}

- (void)buildWindow
{
  NSArray *open = openSectionKeys();
  NSEnumerator *e = [sectionKeys() objectEnumerator];
  CGFloat textX = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_ICON_SIDE + METRICS_SPACE_8;
  CGFloat sizeWidth = 72.0;
  InfoFlippedView *content;
  NSString *key;

  _window = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, METRICS_INFO_WIN_WIDTH, 200)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  [_window setReleasedWhenClosed:NO];
  [_window setDelegate:(id)self];
  content = [[InfoFlippedView alloc] initWithFrame:NSMakeRect(0, 0, METRICS_INFO_WIN_WIDTH, 200)];
  [_window setContentView:content];
  [content release];

  /* The well draws its selection around the icon, so it is that much larger. */
  _iconView = [[InfoIconWell alloc]
      initWithFrame:NSInsetRect(NSMakeRect(METRICS_INFO_SIDE_MARGIN, METRICS_INFO_SIDE_MARGIN,
                                           METRICS_INFO_ICON_SIDE, METRICS_INFO_ICON_SIDE),
                                -METRICS_INFO_ICON_WELL_INSET, -METRICS_INFO_ICON_WELL_INSET)];
  [_iconView setOwner:self];
  [content addSubview:_iconView];
  [_iconView release];

  _titleField = InfoMakeText(METRICS_FONT_SYSTEM_BOLD_13, NSLeftTextAlignment);
  /* The name is edited under Name & Extension; here it would take the focus. */
  [_titleField setSelectable:NO];
  [_titleField
      setFrame:NSMakeRect(textX, METRICS_INFO_SIDE_MARGIN,
                          METRICS_INFO_WIN_WIDTH - textX - sizeWidth - METRICS_INFO_SIDE_MARGIN,
                          METRICS_INFO_LINE_HEIGHT)];
  [[_titleField cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  [content addSubview:_titleField];
  [_titleField release];

  _headerSize = InfoMakeText(METRICS_FONT_SYSTEM_REGULAR_11, NSRightTextAlignment);
  [_headerSize setSelectable:NO];
  [_headerSize
      setFrame:NSMakeRect(METRICS_INFO_WIN_WIDTH - METRICS_INFO_SIDE_MARGIN - sizeWidth,
                          METRICS_INFO_SIDE_MARGIN + 1, sizeWidth, METRICS_INFO_LINE_HEIGHT)];
  [content addSubview:_headerSize];
  [_headerSize release];

  _headerDate = InfoMakeText(METRICS_FONT_SYSTEM_REGULAR_11, NSLeftTextAlignment);
  [_headerDate setSelectable:NO];
  [_headerDate setFrame:NSMakeRect(textX, METRICS_INFO_SIDE_MARGIN + METRICS_INFO_LINE_HEIGHT,
                                   METRICS_INFO_WIN_WIDTH - textX - METRICS_INFO_SIDE_MARGIN,
                                   METRICS_INFO_LINE_HEIGHT)];
  [content addSubview:_headerDate];
  [_headerDate release];

  while ((key = [e nextObject]) != nil) {
    NSView *body;

    if ([key isEqual:InfoSectionComments]) {
      body = [self buildComments];
    }
    else if ([key isEqual:InfoSectionGeneral]) {
      body = [self buildGeneral];
    }
    else if ([key isEqual:InfoSectionName]) {
      body = [self buildName];
    }
    else if ([key isEqual:InfoSectionPreview]) {
      body = [self buildPreview];
    }
#ifdef INFO_HAS_UNIX
    else if ([key isEqual:InfoSectionPermissions]) {
      body = [self buildPermissions];
    }
    else {
      body = [self buildUnix];
    }
#else
    else {
      body = [self buildPermissions];
    }
#endif
    [self addSection:key body:body open:[open containsObject:key]];
  }
  [self layoutSections];
  /* Not the icon well, the first view, which would show highlighted. */
  InfoStartUnfocused(_window);
}

/* Stacks the sections under the header and fits the window around them,
 * keeping its top edge where it is. */
- (void)layoutSections
{
  CGFloat y = METRICS_INFO_SIDE_MARGIN + METRICS_INFO_ICON_SIDE + METRICS_SPACE_12;
  NSUInteger i;
  NSRect frame;
  NSRect newFrame;

  for (i = 0; i < [_disclosures count]; i++) {
    NSButton *b = [_disclosures objectAtIndex:i];
    NSView *body = [_bodies objectAtIndex:i];
    BOOL open = ([b state] == NSOnState);

    [b setFrame:NSMakeRect(METRICS_INFO_SIDE_MARGIN - 2, y,
                           METRICS_INFO_WIN_WIDTH - 2 * METRICS_INFO_SIDE_MARGIN,
                           METRICS_INFO_LINE_HEIGHT)];
    y += METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP * 2;
    [body setHidden:!open];
    if (open) {
      [body setFrameOrigin:NSMakePoint(0, y)];
      y += NSHeight([body frame]) + METRICS_SPACE_8;
    }
  }
  y += METRICS_INFO_SIDE_MARGIN - METRICS_INFO_LINE_GAP * 2;

  frame = [_window frame];
  newFrame = [_window frameRectForContentRect:NSMakeRect(0, 0, METRICS_INFO_WIN_WIDTH, y)];
  newFrame.origin.x = NSMinX(frame);
  newFrame.origin.y = NSMaxY(frame) - NSHeight(newFrame);
  [_window setFrame:newFrame display:YES];
  [[_window contentView] setNeedsDisplay:YES];
}

#pragma mark - Showing

- (void)fillAccessPopUp:(NSPopUpButton *)p access:(InfoAccess)access enabled:(BOOL)enabled
{
  static const InfoAccess choices[] = { InfoAccessReadWrite, InfoAccessReadOnly,
                                        InfoAccessWriteOnly, InfoAccessNone };
  NSUInteger i;

  [p removeAllItems];
  for (i = 0; i < sizeof(choices) / sizeof(choices[0]); i++) {
    [p addItemWithTitle:accessTitle(choices[i])];
    [[p lastItem] setTag:choices[i]];
  }
  [p selectItemAtIndex:[p indexOfItemWithTag:access]];
  [p setEnabled:enabled];
}

- (BOOL)isEditing:(NSView *)view
{
  id fr = [_window firstResponder];

  return fr == view || ([fr isKindOfClass:[NSText class]] && [fr delegate] == (id)view);
}

- (void)refresh
{
  FSNode *node;
  FinderInfoModel *finder;
  NSString *name;
  BOOL canChange;

  if ([_info reload] == NO) {
    [_window close];
    return;
  }
  node = [FSNode nodeWithPath:_path];
  finder = [FinderInfoModel modelForPath:_path];
  name = [_path lastPathComponent];

  [_window setTitle:[NSString stringWithFormat:NSLocalizedString(@"%@ Info", @"Info window title"),
                                               [node name]]];
  [_iconView setPath:_path];
  [_iconView setImage:[[FSNodeRep sharedInstance] iconOfSize:(int)METRICS_INFO_ICON_SIDE
                                                     forNode:node]];
  [_titleField setStringValue:[node name]];
  [_headerDate
      setStringValue:[NSString stringWithFormat:NSLocalizedString(@"Modified: %@", @"Info header"),
                                                InfoDateDescription([_info modificationDate],
                                                                    NSDateFormatterLongStyle)]];

  /* An alias is named as one, whatever kind of item it leads to. */
  [_kindValue setStringValue:[_info isAlias] ? NSLocalizedString(@"Alias", @"Info kind")
                                             : [node typeDescription]];
  [_whereValue setStringValue:[_path stringByDeletingLastPathComponent]];
  [_createdValue
      setStringValue:InfoDateDescription([_info creationDate], NSDateFormatterLongStyle)];
  [_modifiedValue
      setStringValue:InfoDateDescription([_info modificationDate], NSDateFormatterLongStyle)];
  [_originalValue setStringValue:[_info originalPath] ? [_info originalPath] : @""];
  [_versionValue setStringValue:[_info applicationVersion]];
  if ([_info isVolumeRoot]) {
    unsigned long long capacity = [_info volumeCapacity];
    unsigned long long available = [_info volumeAvailable];
    unsigned long long used = capacity > available ? capacity - available : 0;
    NSString *format = [self volumeFormat];

    [_formatValue setStringValue:(format != nil) ? format : @""];
    [_capacityValue setStringValue:[SummaryInfoModel descriptionForByteCount:capacity]];
    [_availableValue setStringValue:[SummaryInfoModel descriptionForByteCount:available]];
    [_sizeValue setStringValue:[SummaryInfoModel descriptionForByteCount:used]];
    [_headerSize setStringValue:FSNFinderSizeDescription(used, nil)];
  }
  else if ([_info isDirectory] == NO) {
    /* The header gives the size the list view's Size column does. */
    unsigned long long onDisk = FSNAllocatedSizeOfPath(_path);

    [_sizeValue setStringValue:[SummaryInfoModel descriptionForByteCount:[_info fileSize]
                                                                  onDisk:onDisk]];
    [_headerSize setStringValue:FSNFinderSizeDescription(onDisk, nil)];
  }

  [_labelPopUp setLabelItemsSelecting:finder ? [finder labelNumber] : 0];
  [_labelPopUp setEnabled:finder != nil];
  [_stationeryBox setState:[finder stationery] ? NSOnState : NSOffState];
  [_stationeryBox setEnabled:finder != nil];
  [_lockedBox setState:[finder locked] ? NSOnState : NSOffState];
  [_lockedBox setEnabled:finder != nil];

  if ([self isEditing:_nameField] == NO) {
    [_nameField setStringValue:[self editableName]];
  }
  /* A disk is named by its file system, not renamed as a file: only where
   * its label can be written. */
  [_nameField setEnabled:([_info isVolumeRoot] == NO ||
                          [[FSNRenameController sharedController] canRenameNode:node])];
  [_hideExtensionBox setState:[finder hideExtension] ? NSOnState : NSOffState];
  [_hideExtensionBox setEnabled:finder != nil && [[name pathExtension] length] > 0];

  if ([self isEditing:_commentView] == NO) {
    [_commentView setString:[finder comment] ? [finder comment] : @""];
  }
  [_commentView setEditable:finder != nil];

  [self updatePreviewOfNode:node];

  [_youCanValue setStringValue:accessTitle([_info userAccess])];
  [_ownerValue setStringValue:[_info owner] ? [_info owner] : @""];
  [_groupValue setStringValue:[_info group] ? [_info group] : @""];
  canChange = [_info userCanChangePermissions];
  [self fillAccessPopUp:_ownerAccess
                 access:[_info accessForClass:InfoClassOwner]
                enabled:canChange];
  [self fillAccessPopUp:_groupAccess
                 access:[_info accessForClass:InfoClassGroup]
                enabled:canChange];
  [self fillAccessPopUp:_othersAccess
                 access:[_info accessForClass:InfoClassOthers]
                enabled:canChange];
#ifdef INFO_HAS_UNIX
  [self refreshModeControlsEnabled:canChange];
  [self refreshUnixInfo];
#endif
  [self refreshACLEnabled:canChange];
}

#ifdef INFO_HAS_UNIX
/* Octal field, execute and special boxes follow the mode on disk. */
- (void)refreshModeControlsEnabled:(BOOL)canChange
{
  unsigned long mode = [_info permissions];
  /* chmod on a link would change what it leads to, not the link. */
  BOOL editable = canChange && [_info isSymbolicLink] == NO;
  NSUInteger i;

  if ([self isEditing:_modeField] == NO) {
    [_modeField setStringValue:[InfoModel octalStringForMode:mode]];
  }
  [_modeField setEnabled:editable];
  for (i = 0; i < [_executeBoxes count]; i++) {
    NSButton *b = [_executeBoxes objectAtIndex:i];

    [b setState:[InfoModel executeInMode:mode forClass:(InfoClass)[b tag]] ? NSOnState : NSOffState];
    /* A folder is opened by its read access, set above. */
    [b setEnabled:editable && [_info isDirectory] == NO];
  }
  for (i = 0; i < [_specialBoxes count]; i++) {
    NSButton *b = [_specialBoxes objectAtIndex:i];

    [b setState:(mode & (unsigned long)[b tag]) ? NSOnState : NSOffState];
    [b setEnabled:editable];
  }
}

#endif /* INFO_HAS_UNIX */

- (void)refreshACLEnabled:(BOOL)canChange
{
#ifdef INFO_HAS_ACL
  NSString *text = nil;
  BOOL trivial = NO;
  NSError *error = nil;
  BOOL ok = [_info getACLText:&text trivial:&trivial error:&error];

  if (ok) {
    if ([self isEditing:_aclView] == NO) {
      [_aclView setString:text];
    }
    [_aclNote setStringValue:trivial ? NSLocalizedString(@"Only the standard entries", @"Info ACL note")
                                     : NSLocalizedString(@"Extended entries", @"Info ACL note")];
  }
  else {
    /* Not applicable or unsupported: said, not hidden. */
    [_aclView setString:@""];
    [_aclNote setStringValue:[_info isSymbolicLink]
                                 ? NSLocalizedString(@"Not available for links", @"Info ACL note")
                                 : NSLocalizedString(@"Not supported here", @"Info ACL note")];
  }
  [_aclView setEditable:ok && canChange];
  [_aclApply setEnabled:ok && canChange];
#else
  (void)canChange;
#endif
}

#ifdef INFO_HAS_UNIX
static NSString *sizeText(NSNumber *n)
{
  return [NSString stringWithFormat:NSLocalizedString(@"%llu bytes", @"Info size"),
                                    [n unsignedLongLongValue]];
}

static NSString *deviceText(NSNumber *major, NSNumber *minor)
{
  return [NSString stringWithFormat:@"%llu, %llu", [major unsignedLongLongValue],
                                    [minor unsignedLongLongValue]];
}

/* Fills the Unix rows from lstat() and stacks the ones that have a value. */
- (void)refreshUnixInfo
{
  NSDictionary *u = [_info unixInfoWithError:NULL];
  CGFloat y = _unixRowsTop;
  NSUInteger i;
  NSRect frame;

  for (i = 0; i < [_unixRows count]; i++) {
    NSDictionary *row = [_unixRows objectAtIndex:i];
    NSString *key = [row objectForKey:@"key"];
    NSString *text = nil;
    NSDate *date = nil;
    BOOL show;

    if ([key isEqual:@"inode"]) {
      text = [[u objectForKey:InfoUnixInode] description];
    }
    else if ([key isEqual:@"device"]) {
      text = u ? deviceText([u objectForKey:InfoUnixDeviceMajor],
                            [u objectForKey:InfoUnixDeviceMinor])
               : nil;
    }
    else if ([key isEqual:@"links"]) {
      text = [[u objectForKey:InfoUnixLinkCount] description];
    }
    else if ([key isEqual:@"size"]) {
      text = u ? sizeText([u objectForKey:InfoUnixSize]) : nil;
    }
    else if ([key isEqual:@"disk"]) {
      text = u ? [NSString stringWithFormat:NSLocalizedString(@"%@ in %llu blocks", @"Info size"),
                                            sizeText([u objectForKey:InfoUnixAllocatedBytes]),
                                            [[u objectForKey:InfoUnixBlockCount]
                                                unsignedLongLongValue]]
               : nil;
    }
    else if ([key isEqual:@"blksize"]) {
      text = u ? sizeText([u objectForKey:InfoUnixBlockSize]) : nil;
    }
    else if ([key isEqual:@"rdev"]) {
      text = [u objectForKey:InfoUnixRdevMajor]
                 ? deviceText([u objectForKey:InfoUnixRdevMajor],
                              [u objectForKey:InfoUnixRdevMinor])
                 : nil;
    }
    else if ([key isEqual:@"atime"]) {
      date = [u objectForKey:InfoUnixAccessTime];
    }
    else if ([key isEqual:@"mtime"]) {
      date = [u objectForKey:InfoUnixModifyTime];
    }
    else if ([key isEqual:@"ctime"]) {
      date = [u objectForKey:InfoUnixChangeTime];
    }
    else if ([key isEqual:@"btime"]) {
      date = [u objectForKey:InfoUnixBirthTime];
    }
    else {
      text = [u objectForKey:InfoUnixLinkTarget];
    }
    if (date != nil) {
      text = InfoDateDescription(date, NSDateFormatterMediumStyle);
    }
    show = (text != nil);
    [[row objectForKey:@"caption"] setHidden:!show];
    [[row objectForKey:@"value"] setHidden:!show];
    if (show) {
      NSView *cap = [row objectForKey:@"caption"];
      NSView *val = [row objectForKey:@"value"];

      [(NSTextField *)val setStringValue:text];
      [cap setFrameOrigin:NSMakePoint(NSMinX([cap frame]), y)];
      [val setFrameOrigin:NSMakePoint(NSMinX([val frame]), y)];
      y += METRICS_INFO_LINE_HEIGHT + METRICS_INFO_LINE_GAP;
    }
  }
  frame = [_unixBody frame];
  if (NSHeight(frame) != y) {
    [_unixBody setFrameSize:NSMakeSize(NSWidth(frame), y)];
    [self layoutSections];
  }
}

#endif /* INFO_HAS_UNIX */

/* A folder has to be walked, which can take long; a file's size is known. */
- (void)startSizing
{
  if ([_info isDirectory] == NO || [_info isVolumeRoot]) {
    return;
  }
  [_sizer cancel];
  [_sizer release];
  _sizer = [[SummaryInfoModel alloc] initWithPaths:[NSArray arrayWithObject:_path]];
  [_sizeValue setStringValue:NSLocalizedString(@"Calculating...", @"Size not known yet")];
  [_headerSize setStringValue:@"--"];
  [_sizer startInBackgroundNotifying:self selector:@selector(sizerDidFinish:)];
}

/* Called on the main thread when the walk is done. */
- (void)sizerDidFinish:(SummaryInfoModel *)sizer
{
  if (sizer != _sizer || [sizer finished] == NO) {
    return;
  }
  [_sizeValue
      setStringValue:[NSString stringWithFormat:NSLocalizedString(@"%@ for %lu items",
                                                                  @"Info folder size"),
                                                [SummaryInfoModel
                                                    descriptionForByteCount:[sizer totalBytes]
                                                                     onDisk:[sizer allocatedBytes]],
                                                (unsigned long)[sizer containedItemCount]]];
  [_headerSize setStringValue:FSNFinderSizeDescription([sizer allocatedBytes], nil)];
}

#pragma mark - Actions

- (void)toggleSection:(id)sender
{
  NSMutableArray *open = [NSMutableArray array];
  NSArray *keys = sectionKeys();
  NSUInteger i;

  for (i = 0; i < [_disclosures count]; i++) {
    if ([[_disclosures objectAtIndex:i] state] == NSOnState) {
      [open addObject:[keys objectAtIndex:i]];
    }
  }
  [[NSUserDefaults standardUserDefaults] setObject:open forKey:InfoOpenSectionsKey];
  [self layoutSections];
}

- (void)showFailure:(NSError *)error
{
  NSString *reason = [error localizedDescription];

  NSRunAlertPanel([_window title], @"%@", nil, nil, nil,
                  reason ? reason
                         : NSLocalizedString(@"The change could not be made.", @"Info alert text"));
}

- (void)labelChanged:(id)sender
{
  NSInteger label = [[_labelPopUp selectedItem] tag];

  if ([_labelWriter setLabelNumber:label forPaths:[NSArray arrayWithObject:_path]
                          nodeView:nil] > 0) {
    [self showFailure:nil];
  }
  [self refresh];
}

/* Writes the changed metadata back, or tells why it could not be. */
- (void)writeFinderInfo:(FinderInfoModel *)finder
{
  NSError *error = nil;

  if ([finder write:&error] == NO) {
    [self showFailure:error];
  }
  [self refresh];
}

#pragma mark - Icon

- (BOOL)iconWellCanChangeIcon:(InfoIconWell *)well
{
  /* A folder's icon is a file inside it, so the folder has to be writable
   * as much as a file has to be. */
  return [_info isVolumeRoot] == NO && [FinderInfoModel modelForPath:_path] != nil &&
         [[NSFileManager defaultManager] isWritableFileAtPath:_path];
}

- (void)iconWell:(InfoIconWell *)well changeIconTo:(NSData *)icns
{
  FinderInfoModel *finder = [FinderInfoModel modelForPath:_path];
  NSError *error = nil;

  [finder setCustomIconICNS:icns];
  if ([finder write:&error] == NO) {
    [self showFailure:error];
  }
  /* Every window that shows the item draws it anew. */
  [[NSNotificationCenter defaultCenter] postNotificationName:@"GWCustomIconDidChangeNotification"
                                                      object:_path];
  [self refresh];
}

- (void)stationeryChanged:(id)sender
{
  FinderInfoModel *finder = [FinderInfoModel modelForPath:_path];

  [finder setStationery:[_stationeryBox state] == NSOnState];
  [self writeFinderInfo:finder];
}

- (void)lockedChanged:(id)sender
{
  FinderInfoModel *finder = [FinderInfoModel modelForPath:_path];

  [finder setLocked:[_lockedBox state] == NSOnState];
  [self writeFinderInfo:finder];
}

- (void)hideExtensionChanged:(id)sender
{
  FinderInfoModel *finder = [FinderInfoModel modelForPath:_path];

  [finder setHideExtension:[_hideExtensionBox state] == NSOnState];
  [self writeFinderInfo:finder];
}

- (void)saveComment
{
  FinderInfoModel *finder = [FinderInfoModel modelForPath:_path];
  NSString *text = [_commentView string];

  if (finder == nil || [text isEqualToString:[finder comment] ? [finder comment] : @""]) {
    return;
  }
  [finder setComment:text];
  [self writeFinderInfo:finder];
}

- (void)textDidEndEditing:(NSNotification *)notification
{
  if ([notification object] == _commentView) {
    [self saveComment];
  }
}

/* The rename controller asks and checks as renaming in a viewer does; the
 * window follows the item once the rename has gone through. */
- (void)nameChanged:(id)sender
{
  NSString *text = [_nameField stringValue];

  if ([text isEqualToString:[self editableName]]) {
    return;
  }
  /* Ended first, so the refresh after the rename may show the new name. */
  [_window endEditingFor:_nameField];
  [[FSNRenameController sharedController] renameNode:[FSNode nodeWithPath:_path] toEditedText:text];
  [_nameField setStringValue:[self editableName]];
}

/* What the Name field holds: a file's name as it is on disk, extension
 * included and never translated; a disk's name is its label. */
- (NSString *)editableName
{
  if ([_info isVolumeRoot]) {
    return [[FSNode nodeWithPath:_path] name];
  }
  return [_path lastPathComponent];
}

- (void)accessChanged:(id)sender
{
  NSError *error = nil;

  if ([_info setAccess:(InfoAccess)[[sender selectedItem] tag]
              forClass:(InfoClass)[sender tag]
                 error:&error] == NO) {
    [self showFailure:error];
  }
  [self refresh];
}

#ifdef INFO_HAS_UNIX
- (void)modeChanged:(id)sender
{
  NSError *error = nil;
  unsigned long mode = 0;
  NSString *text = [_modeField stringValue];

  /* Ended first, so the refresh may show what the file really has. */
  [_window endEditingFor:_modeField];
  if ([InfoModel parseOctalMode:text mode:&mode] == NO) {
    error = [NSError
        errorWithDomain:@"InfoWindow"
                   code:1
               userInfo:[NSDictionary
                            dictionaryWithObject:NSLocalizedString(
                                                     @"The mode must be three or four octal "
                                                     @"digits, such as 755 or 4755.",
                                                     @"Info alert text")
                                          forKey:NSLocalizedDescriptionKey]];
    [self showFailure:error];
  }
  else if ([_info setPermissions:mode error:&error] == NO) {
    [self showFailure:error];
  }
  [self refresh];
}

- (void)executeChanged:(id)sender
{
  NSError *error = nil;

  if ([_info setExecute:[sender state] == NSOnState
               forClass:(InfoClass)[sender tag]
                  error:&error] == NO) {
    [self showFailure:error];
  }
  [self refresh];
}

- (void)specialChanged:(id)sender
{
  NSError *error = nil;

  if ([_info setSpecial:(InfoSpecial)[sender tag] enabled:[sender state] == NSOnState
                  error:&error] == NO) {
    [self showFailure:error];
  }
  [self refresh];
}

#endif

- (void)aclApply:(id)sender
{
#ifdef INFO_HAS_ACL
  NSError *error = nil;

  if ([_info setACLText:[_aclView string] error:&error] == NO) {
    [self showFailure:error];
  }
  /* Shows what the file system made of the text. */
  [_window makeFirstResponder:nil];
  [self refresh];
#endif
}

#pragma mark - Window and file system

- (void)windowDidBecomeKey:(NSNotification *)notification
{
  [self refresh];
}

- (void)windowWillClose:(NSNotification *)notification
{
  [self saveComment];
  [_sizer cancel];
}

- (void)fileSystemDidChange:(NSNotification *)notification
{
  NSDictionary *info = [notification object];

  if ([info isKindOfClass:[NSDictionary class]] == NO || [_window isVisible] == NO) {
    return;
  }
  if ([[info objectForKey:@"operation"] isEqual:@"WorkspaceRenameOperation"] &&
      [[info objectForKey:@"source"] isEqual:_path]) {
    NSString *destination = [info objectForKey:@"destination"];
    InfoModel *moved = [InfoModel modelForPath:destination];

    if (moved != nil) {
      ASSIGN(_path, destination);
      ASSIGN(_info, moved);
    }
  }
  [self refresh];
}

/* A disk was renamed: the title, the header and the Name field show it. */
- (void)volumeNameDidChange:(NSNotification *)notification
{
  if ([_window isVisible] && [[notification object] isEqual:_path]) {
    [self refresh];
  }
}

@end
