/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorWindowController.h"
#import "GWCustomIcons.h"
#import "GWDiskRename.h"
#import "GWInspectorViews.h"
#import "GWLayoutHost.h"
#import "GWLocalization.h"
#import "GWNativeImage.h"
#import "GWOperations.h"
#import "GWOperationsQuestion.h"
#import "GWVolumePictures.h"
#import <GWCore/GWCore.h>

NSString *const GWInfoWindowOpenSectionsKey = @"InfoWindowOpenSections";

/* S-INSP-002: 300 wide, side margins of 12, rows 19 high, a 32 icon. */
static const CGFloat WindowWidth = 300;
static const CGFloat Margin = 12;
static const CGFloat HeaderHeight = 54;
static const CGFloat DisclosureHeight = 20;
static const CGFloat SectionGap = 6;
static const CGFloat BottomMargin = 7;
/* What the controls measure, and the gaps the window keeps between them. */
static const CGFloat ControlHeight = 22;
static const CGFloat BodyTop = 3;
static const CGFloat BodyPad = 3;
static const CGFloat BelowRows = 6;
static const CGFloat BelowControl = 4;
static const CGFloat BelowCheckbox = 2;
static const CGFloat BelowAccess = 8;
static const CGFloat BitBoxPitch = 61.5;

/* The sections in order (S-INSP-005), each filled by a method that lays
 * out its body from the model and answers the body's height. */
typedef struct {
  const char *title;
  const char *fill;
} GWInspectorSection;

static const GWInspectorSection Sections[] = {
  { "Comments", "fillComments:" },
  { "General", "fillGeneral:" },
  { "Name & Extension", "fillName:" },
  { "Preview", "fillPreview:" },
  { "Ownership & Permissions", "fillPermissions:" },
#if !defined(_WIN32)
  /* Windows has no Unix facts (S-PLAT-801). */
  { "Unix", "fillUnix:" },
#endif
};
static const NSUInteger SectionCount = sizeof(Sections) / sizeof(Sections[0]);

/* The titles of the sections for the strings table; the window shows
 * them translated and stores them in English. */
static NSString *const SectionNames[] __attribute__((
    unused)) = { GWLocalizedNoop(@"Comments", @"section of the Info window"),
                 GWLocalizedNoop(@"General", @"section of the Info window"),
                 GWLocalizedNoop(@"Name & Extension", @"section of the Info window"),
                 GWLocalizedNoop(@"Preview", @"section of the Info window"),
                 GWLocalizedNoop(@"Ownership & Permissions", @"section of the Info window"),
                 GWLocalizedNoop(@"Unix", @"section of the Info window") };

static NSString *SectionTitle(NSUInteger index)
{
  return [NSString stringWithUTF8String:Sections[index].title];
}

@implementation GWInspectorWindowController {
  __weak id<GWInspectorOwner> _owner;
  GWItemInfo *_info;
  NSView *_header;
  GWInspectorIconWell *_well;
  NSTextField *_nameLabel;
  NSTextField *_sizeLabel;
  NSTextField *_dateLabel;
  NSMutableArray *_disclosures;
  NSMutableArray *_bodies;
  /* Controls that live across refreshes, so an edit in progress is kept. */
  NSScrollView *_commentScroll;
  NSTextView *_commentView;
  NSString *_commentOnDisk;
  GWInspectorField *_nameField;
  GWInspectorField *_modeField;
  GWNativeImageView *_preview;
  NSString *_previewKey;
  GWSizeCounter *_counter;
  NSString *_folderSize;
  /* The finished count of a folder, for the header. */
  GWSizeCounter *_counted;
}

- (instancetype)initWithPath:(NSString *)path owner:(id<GWInspectorOwner>)owner
{
  GWItemInfo *info = [GWItemInfo infoForPath:path];
  if (info == nil) {
    return nil;
  }
  NSPanel *panel = [[GWInspectorPanel alloc]
      initWithContentRect:NSMakeRect(0, 0, WindowWidth, 200)
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:YES];
  self = [super initWithWindow:panel];
  if (self == nil) {
    return nil;
  }
  _owner = owner;
  _path = [path copy];
  _info = info;
  /* Not a dialog: it stays when the application is in the background and
   * can be the main window like any document window. */
  [panel setHidesOnDeactivate:NO];
  [panel setFloatingPanel:NO];
  [panel setBecomesKeyOnlyIfNeeded:NO];
  [panel setReleasedWhenClosed:NO];
  [panel setDelegate:self];
  [panel setContentView:[[GWInspectorSurface alloc] initWithFrame:[[panel contentView] frame]]];
  [self buildViews];
  [self startCounting];
  [self render];
  /* A disk renamed anywhere is read again (S-INSP-301). */
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(diskDidRename:)
                                               name:GWDiskDidRenameNotification
                                             object:nil];
  /* An icon changed anywhere shows here too (S-INSP-303). */
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(customIconDidChange:)
                                               name:GWCustomIconDidChangeNotification
                                             object:nil];
  /* Nothing chosen when the window comes up; Tab still enters the
   * controls (S-INSP-004). */
  [panel setInitialFirstResponder:[panel contentView]];
  return self;
}

- (BOOL)isOpen:(NSUInteger)section
{
  NSArray *open = [[NSUserDefaults standardUserDefaults] arrayForKey:GWInfoWindowOpenSectionsKey];
  if (open == nil) {
    open = @[ @"General" ];
  }
  return [open containsObject:SectionTitle(section)];
}

#pragma mark - Building

- (void)buildViews
{
  NSView *content = [[self window] contentView];
  _header =
      [[GWInspectorFlippedView alloc] initWithFrame:NSMakeRect(0, 0, WindowWidth, HeaderHeight)];
  _well = [[GWInspectorIconWell alloc] initWithFrame:NSMakeRect(Margin, 12, 32, 32)];
  __weak GWInspectorWindowController *weakSelf = self;
  [_well setChanged:^(NSString *error) {
    if (error != nil) {
      [weakSelf reportFailure:[error length] > 0 ? error : nil];
    }
    [weakSelf reread];
  }];
  [_header addSubview:_well];
  CGFloat textX = Margin + 32 + 8;
  CGFloat textWidth = WindowWidth - textX - Margin;
  /* The size stands at the right of the name's line, the date under it. */
  CGFloat sizeWidth = 60;
  _nameLabel = GWInspectorLabel([NSFont boldSystemFontOfSize:13], NSLeftTextAlignment);
  [_nameLabel setFrame:NSMakeRect(textX, 12, textWidth - sizeWidth, 17)];
  _sizeLabel = GWInspectorLabel([NSFont systemFontOfSize:11], NSRightTextAlignment);
  [_sizeLabel setFrame:NSMakeRect(WindowWidth - Margin - sizeWidth, 13, sizeWidth, 15)];
  _dateLabel = GWInspectorLabel([NSFont systemFontOfSize:11], NSLeftTextAlignment);
  [_dateLabel setFrame:NSMakeRect(textX, 29, textWidth, 15)];
  [_header addSubview:_nameLabel];
  [_header addSubview:_sizeLabel];
  [_header addSubview:_dateLabel];
  [content addSubview:_header];

  _disclosures = [NSMutableArray array];
  _bodies = [NSMutableArray array];
  for (NSUInteger i = 0; i < SectionCount; i++) {
    GWInspectorDisclosure *disclosure = [[GWInspectorDisclosure alloc]
        initWithFrame:NSMakeRect(Margin, 0, WindowWidth - 2 * Margin, DisclosureHeight)];
    [disclosure setTitle:GWLocalizedKey(SectionTitle(i))];
    [disclosure setTag:(NSInteger)i];
    [disclosure setOpen:[self isOpen:i]];
    [disclosure setTarget:self];
    [disclosure setAction:@selector(toggleSection:)];
    [content addSubview:disclosure];
    [_disclosures addObject:disclosure];
    NSView *body = [[GWInspectorFlippedView alloc] initWithFrame:NSMakeRect(0, 0, WindowWidth, 0)];
    [content addSubview:body];
    [_bodies addObject:body];
  }
}

#pragma mark - Rendering

- (BOOL)isEditing:(NSView *)control
{
  if (control == nil) {
    return NO;
  }
  NSResponder *responder = [[self window] firstResponder];
  if (responder == control) {
    return YES;
  }
  return [responder isKindOfClass:[NSTextView class]] &&
         [(NSTextView *)responder delegate] == (id)control;
}

/* The control of a section that an edit in progress lives in. */
- (NSView *)editedControlOfSection:(NSUInteger)section
{
  NSString *title = SectionTitle(section);
  if ([title isEqualToString:@"Comments"]) {
    return _commentView;
  }
  if ([title isEqualToString:@"Name & Extension"]) {
    return _nameField;
  }
  if ([title isEqualToString:@"Unix"]) {
    return _modeField;
  }
  return nil;
}

/* A disk by its label, as the desktop shows it (S-INSP-105). */
- (NSString *)shownName
{
  NSString *disk = nil;
  if (_info.isVolumeRoot && ![_path isEqualToString:@"/"]) {
    disk = GWDiskNameAtPath(_path);
  }
  return disk ?: _info.displayName;
}

- (void)render
{
  [[self window]
      setTitle:[NSString stringWithFormat:GWLocalized(@"%@ Info", @"title of the Info window"),
                                          [self shownName]]];
  GWItem *item = [GWItem itemAtPath:_path];
  [_well setImage:GWCustomIconForItem(item, 32)
                      ?: (_info.isVolumeRoot ? GWVolumePictureForPath(_path) ?: GWThemeHardDiskPicture()
                                             : nil)
                      ?: GWIconForItemShowingPreview(item, 32, YES)
                      ?: [[NSWorkspace sharedWorkspace] iconForFile:_path]];
  [_well setPath:_path];
  [_well setEditable:GWCanChangeCustomIcon(_path)];
  [_nameLabel setStringValue:[self shownName]];
  [_sizeLabel setStringValue:(_info.isFolder && !_info.isVolumeRoot && _counted != nil)
                                 ? GWInfoSizeText(_counted.bytesOnDisk, YES)
                                 : [_info headerSizeText]];
  [_dateLabel setStringValue:[NSString stringWithFormat:GWLocalized(@"Modified: %@",
                                                                    @"header of the Info window"),
                                                        GWInspectorDate(_info.modificationDate)]];
  for (NSUInteger i = 0; i < SectionCount; i++) {
    GWInspectorDisclosure *disclosure = [_disclosures objectAtIndex:i];
    NSView *body = [_bodies objectAtIndex:i];
    if (![disclosure isOpen]) {
      [body setHidden:YES];
      continue;
    }
    [body setHidden:NO];
    /* A field being edited is not overwritten (S-INSP-301). */
    if ([self isEditing:[self editedControlOfSection:i]] && NSHeight([body frame]) > 0) {
      continue;
    }
    SEL selector = sel_registerName(Sections[i].fill);
    CGFloat (*fill)(id, SEL, NSView *) =
        (CGFloat(*)(id, SEL, NSView *))[self methodForSelector:selector];
    CGFloat height = fill(self, selector, body);
    [body setFrameSize:NSMakeSize(WindowWidth, height)];
  }
  [self layoutSections];
}

/* The window grows and shrinks with its open sections and keeps its top
 * edge where it is (S-INSP-002). */
- (void)layoutSections
{
  CGFloat y = HeaderHeight;
  for (NSUInteger i = 0; i < SectionCount; i++) {
    GWInspectorDisclosure *disclosure = [_disclosures objectAtIndex:i];
    [disclosure setFrameOrigin:NSMakePoint(Margin, y)];
    y += DisclosureHeight;
    NSView *body = [_bodies objectAtIndex:i];
    if ([disclosure isOpen]) {
      [body setFrameOrigin:NSMakePoint(0, y)];
      y += NSHeight([body frame]) + SectionGap;
    }
  }
  y += BottomMargin;
  NSWindow *window = [self window];
  NSRect frame = [window frame];
  NSRect content = [window contentRectForFrameRect:frame];
  CGFloat top = NSMaxY(frame);
  content.size = NSMakeSize(WindowWidth, y);
  NSRect next = [window frameRectForContentRect:content];
  next.origin.x = NSMinX(frame);
  next.origin.y = top - NSHeight(next);
  [window setFrame:next display:[window isVisible]];
  [[window contentView] setNeedsDisplay:YES];
}

- (void)toggleSection:(GWInspectorDisclosure *)sender
{
  [sender setOpen:![sender isOpen]];
  NSMutableArray *open = [NSMutableArray array];
  for (NSUInteger i = 0; i < SectionCount; i++) {
    if ([[_disclosures objectAtIndex:i] isOpen]) {
      [open addObject:SectionTitle(i)];
    }
  }
  /* The English titles are stored whatever the language shown. */
  [[NSUserDefaults standardUserDefaults] setObject:open forKey:GWInfoWindowOpenSectionsKey];
  [self render];
}

#pragma mark - Sections

- (CGFloat)fillComments:(NSView *)body
{
  if (_commentScroll == nil) {
    _commentScroll = [[NSScrollView alloc]
        initWithFrame:NSMakeRect(Margin, BodyTop, WindowWidth - 2 * Margin, 59)];
    [_commentScroll setBorderType:NSBezelBorder];
    [_commentScroll setHasHorizontalScroller:NO];
    NSSize size = [_commentScroll contentSize];
    _commentView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    [_commentView setFont:[NSFont systemFontOfSize:11]];
    [_commentView setRichText:NO];
    [_commentView setVerticallyResizable:YES];
    [_commentView setHorizontallyResizable:NO];
    [_commentView setMinSize:NSMakeSize(0, size.height)];
    [_commentView setMaxSize:NSMakeSize(size.width, 1e7)];
    [[_commentView textContainer] setWidthTracksTextView:YES];
    [_commentView setDelegate:self];
    [_commentScroll setDocumentView:_commentView];
    [body addSubview:_commentScroll];
  }
  _commentOnDisk = [_info.comment copy];
  if (![[_commentView string] isEqualToString:_commentOnDisk]) {
    [_commentView setString:_commentOnDisk];
  }
  /* Only Finder information that can be written is editable (S-INSP-106). */
  [_commentView setEditable:_info.canWriteFinderInfo];
  [self updateCommentScroller];
  return NSMaxY([_commentScroll frame]);
}

/* A plain field until the text outgrows it: no empty scroller beside a
 * short comment (S-INSP-106). */
- (void)updateCommentScroller
{
  NSLayoutManager *layout = [_commentView layoutManager];
  [layout ensureLayoutForTextContainer:[_commentView textContainer]];
  CGFloat used = NSHeight([layout usedRectForTextContainer:[_commentView textContainer]]);
  BOOL needed = used + 4 > [_commentScroll contentSize].height;
  if ([_commentScroll hasVerticalScroller] != needed) {
    [_commentScroll setHasVerticalScroller:needed];
    [_commentScroll tile];
  }
}

- (void)textDidChange:(NSNotification *)note
{
  [self updateCommentScroller];
}

- (void)textDidEndEditing:(NSNotification *)note
{
  [self commitComment];
}

/* Committed when editing ends and only when the text changed (S-INSP-204). */
- (void)commitComment
{
  if (_commentView == nil || _commentOnDisk == nil) {
    return;
  }
  NSString *text = [[_commentView string] copy];
  if ([text isEqualToString:_commentOnDisk]) {
    return;
  }
  _commentOnDisk = text;
  NSString *error = nil;
  if (![GWItemInfo setComment:text ofPath:_path error:&error]) {
    [self reportFailure:error];
  }
  [self reread];
}

- (CGFloat)fillGeneral:(NSView *)body
{
  [body setSubviews:@[]];
  CGFloat y = GWInspectorAddRows(body, [_info generalRowsWithFolderSize:_folderSize], BodyTop);
  y += BelowRows;
  NSPopUpButton *label = GWInspectorLabelPopUp(_info.label);
  [label setEnabled:_info.canWriteFinderInfo];
  [label setTarget:self];
  [label setAction:@selector(chooseLabel:)];
  y = GWInspectorAddControlRow(body, GWLocalizedNoop(@"Label:", @"caption in the Info window"),
                               label, y) +
      BelowControl;
  if (!_info.isFolder) {
    NSButton *stationery = GWInspectorCheckbox(
        GWLocalizedNoop(@"Stationery Pad", @"checkbox in the Info window"), _info.stationery);
    [stationery setEnabled:_info.canWriteFinderInfo];
    [stationery setTarget:self];
    [stationery setAction:@selector(toggleStationery:)];
    y = GWInspectorAddControlRow(body, @"", stationery, y) + BelowCheckbox;
  }
  /* The row stays for a link, dimmed, so the section keeps its shape. */
  if (_info.lockingSupported || _info.isSymbolicLink) {
    NSButton *locked = GWInspectorCheckbox(
        GWLocalizedNoop(@"Locked", @"checkbox in the Info window"), _info.locked);
    [locked setEnabled:_info.lockingSupported];
    [locked setTarget:self];
    [locked setAction:@selector(toggleLocked:)];
    y = GWInspectorAddControlRow(body, @"", locked, y) + BelowCheckbox;
  }
  return y + BodyPad - BelowCheckbox;
}

- (CGFloat)fillName:(NSView *)body
{
  if (_nameField == nil) {
    _nameField = [[GWInspectorField alloc]
        initWithFrame:NSMakeRect(Margin, BodyTop - 1, WindowWidth - 2 * Margin, ControlHeight)];
    [_nameField setFont:[NSFont systemFontOfSize:11]];
    [_nameField setTarget:self];
    [_nameField setAction:@selector(rename:)];
  }
  [body setSubviews:@[ _nameField ]];
  /* The name exactly as on disk, extension included; a disk by its label
   * (S-INSP-105), editable only where that label can be written
   * (S-INSP-202, S-PLAT-611).  An edit in progress is kept (S-INSP-301). */
  BOOL disk = _info.isVolumeRoot && ![_path isEqualToString:@"/"];
  BOOL editable = disk ? GWCanRenameDiskAtPath(_path) : _info.canRename;
  if (![self isEditing:_nameField]) {
    [_nameField setStringValue:_info.isVolumeRoot ? [self shownName] : _info.name];
  }
  [_nameField setReadOnly:!editable];
  CGFloat y = NSMaxY([_nameField frame]);
  if (!_info.isFolder) {
    y += 4;
    NSButton *hide = GWInspectorCheckbox(
        GWLocalizedNoop(@"Hide extension", @"checkbox in the Info window"), _info.extensionHidden);
    [hide setEnabled:_info.hasHideableExtension && _info.canWriteFinderInfo];
    [hide setTarget:self];
    [hide setAction:@selector(toggleHideExtension:)];
    [hide setFrameOrigin:NSMakePoint(Margin, y)];
    [body addSubview:hide];
    y = NSMaxY([hide frame]) - 2;
  }
  else {
    y += 2;
  }
  return y + BodyPad;
}

- (CGFloat)fillPreview:(NSView *)body
{
  /* Rebuilt only when the item or its modification date changed
   * (S-INSP-107). */
  NSString *key =
      [NSString stringWithFormat:@"%@|%f", _path, [_info.modificationDate timeIntervalSince1970]];
  if (_preview != nil && [key isEqualToString:_previewKey]) {
    return NSMaxY([_preview frame]) + 1;
  }
  _previewKey = key;
  _preview = [[GWNativeImageView alloc]
      initWithFrame:NSMakeRect(Margin, BodyTop - 1, WindowWidth - 2 * Margin, 128)];
  [_preview setImage:GWInspectorPreviewImage(_info)];
  [body setSubviews:@[ _preview ]];
  return NSMaxY([_preview frame]) + 1;
}

- (CGFloat)fillPermissions:(NSView *)body
{
  [body setSubviews:@[]];
  BOOL editable = _info.canChangePermissions;
  CGFloat y = GWInspectorAddRows(body, @[ @[
                                   GWLocalizedNoop(@"You can:", @"caption in the Info window"),
                                   GWAccessTitle(_info.currentUserAccess)
                                 ] ],
                                 BodyTop - 1) +
              BelowRows;
  NSArray *captions = @[
    GWLocalizedNoop(@"Owner:", @"caption in the Info window"),
    GWLocalizedNoop(@"Group:", @"caption in the Info window"), @""
  ];
  NSArray *names = @[ _info.ownerName, _info.groupName, @"" ];
  NSArray *access = @[
    GWLocalizedNoop(@"Access:", @"caption in the Info window"),
    GWLocalizedNoop(@"Access:", @"caption in the Info window"),
    GWLocalizedNoop(@"Others:", @"caption in the Info window")
  ];
  for (NSUInteger c = 0; c < 3; c++) {
    if ([[captions objectAtIndex:c] length] > 0) {
      y = GWInspectorAddRows(body, @[ @[ [captions objectAtIndex:c], [names objectAtIndex:c] ] ],
                             y);
    }
    NSPopUpButton *popUp = GWInspectorAccessPopUp(GWAccessFromMode(_info.mode, (GWAccessClass)c));
    [popUp setTag:(NSInteger)c];
    [popUp setEnabled:editable];
    [popUp setTarget:self];
    [popUp setAction:@selector(chooseAccess:)];
    y = GWInspectorAddControlRow(body, [access objectAtIndex:c], popUp, y) + BelowAccess;
  }
  return y - BelowAccess + BodyPad;
}

/* A row of three check boxes on the grid of the values. */
- (CGFloat)addBitBoxes:(NSArray *)titles
                  bits:(NSArray *)bits
               caption:(NSString *)caption
                    to:(NSView *)body
                     y:(CGFloat)y
               enabled:(BOOL)enabled
{
  NSView *row = [[GWInspectorFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 184, 19)];
  for (NSUInteger i = 0; i < [titles count]; i++) {
    unsigned bit = [[bits objectAtIndex:i] unsignedIntValue];
    NSButton *box = GWInspectorCheckbox([titles objectAtIndex:i], (_info.mode & bit) != 0);
    [box setTag:(NSInteger)bit];
    [box setEnabled:enabled];
    [box setTarget:self];
    [box setAction:@selector(toggleModeBit:)];
    [box setFrameOrigin:NSMakePoint(floor(i * BitBoxPitch), 0)];
    [row addSubview:box];
  }
  return GWInspectorAddControlRow(body, caption, row, y) + BelowCheckbox;
}

- (CGFloat)fillUnix:(NSView *)body
{
  [body setSubviews:@[]];
  BOOL editable = _info.canChangePermissions;
  if (_modeField == nil) {
    _modeField = [[GWInspectorField alloc] initWithFrame:NSMakeRect(0, 0, 56, ControlHeight)];
    [_modeField setFont:[NSFont systemFontOfSize:11]];
    /* Still a box when the mode may not be changed. */
    [_modeField setBezeled:YES];
    [_modeField setDrawsBackground:YES];
    [_modeField setTarget:self];
    [_modeField setAction:@selector(enterMode:)];
  }
  [_modeField setStringValue:GWOctalModeText(_info.mode)];
  /* Not disabled outright: a disabled field loses its box, and a mode that
   * may not be changed is still shown in one, only dimmed. */
  [_modeField setReadOnly:!editable];
  CGFloat y =
      GWInspectorAddControlRow(body, GWLocalizedNoop(@"Mode:", @"caption in the Info window"),
                               _modeField, BodyTop - 1) +
      2;
  y = [self addBitBoxes:@[
    GWLocalizedNoop(@"Owner", @"checkbox: execute bit"),
    GWLocalizedNoop(@"Group", @"checkbox: execute bit"),
    GWLocalizedNoop(@"Others", @"checkbox: execute bit")
  ]
                   bits:@[ @0100, @010, @01 ]
                caption:GWLocalizedNoop(@"Execute:", @"caption in the Info window")
                     to:body
                      y:y
                enabled:editable];
  y = [self addBitBoxes:@[ @"setuid", @"setgid", @"sticky" ]
                   bits:@[ @04000, @02000, @01000 ]
                caption:GWLocalizedNoop(@"Special:", @"caption in the Info window")
                     to:body
                      y:y
                enabled:editable];
  return GWInspectorAddRows(body, [_info unixRows], y - BelowCheckbox + 8) + BodyPad;
}

#pragma mark - Editing (S-INSP-201 to S-INSP-210)

- (void)reportFailure:(NSString *)reason
{
  [GWOperationsQuestion
      tellTitle:[[self window] title]
           text:reason ?: GWLocalized(@"The change could not be made.", @"Info window")];
}

/* After every write the window shows what is really on disk. */
- (void)reread
{
  GWItemInfo *info = [GWItemInfo infoForPath:_path];
  if (info == nil) {
    [self close];
    return;
  }
  _info = info;
  [self render];
}

- (void)rename:(id)sender
{
  NSString *name = [_nameField stringValue];
  if (_info.isVolumeRoot && ![_path isEqualToString:@"/"]) {
    [self renameDiskTo:name];
    return;
  }
  if (_info.isVolumeRoot || [name isEqualToString:_info.name]) {
    [self reread];
    return;
  }
  /* The same rename as in a window: its checks, its operation and its
   * undo (S-INSP-202).  The window follows once the change notice of the
   * rename arrives. */
  NSString *error = nil;
  if (![[GWOperations sharedOperations] renamePath:_path toName:name error:&error]) {
    [self reportFailure:error];
  }
  [[self window] makeFirstResponder:[[self window] contentView]];
  [self reread];
}

/* A disk gets its new label through the root helper; the password
 * prompt may take a while, so the answer comes back later. */
- (void)renameDiskTo:(NSString *)name
{
  [[self window] makeFirstResponder:[[self window] contentView]];
  if ([name length] == 0 || [name isEqualToString:GWDiskNameAtPath(_path)]) {
    [self reread];
    return;
  }
  __weak GWInspectorWindowController *weakSelf = self;
  GWRenameDiskAtPath(_path, name, ^(NSString *error) {
    if (error != nil) {
      [weakSelf reportFailure:error];
    }
    [weakSelf reread];
  });
}

- (void)customIconDidChange:(NSNotification *)note
{
  if ([[note object] isEqual:_path]) {
    [self reread];
  }
}

- (void)diskDidRename:(NSNotification *)note
{
  NSString *old = [[note userInfo] objectForKey:@"path"];
  NSString *now = [[note userInfo] objectForKey:@"newPath"];
  NSString *path = [_path stringByStandardizingPath];
  /* The disk may have been mounted again under its new name; the window
   * follows it, as it follows a renamed folder. */
  if (now != nil && ![now isEqual:old] && GWPathIsAtOrInside(path, old)) {
    [self followToPath:[now stringByAppendingString:[path substringFromIndex:[old length]]]];
  }
  else if ([old isEqual:path]) {
    [self reread];
  }
}

- (void)chooseLabel:(NSPopUpButton *)sender
{
  GWLabel label = (GWLabel)[[sender selectedItem] tag];
  NSString *path = _path;
  /* The one labelling writer every window uses (S-INSP-203). */
  if (![GWItemInfo performUnlocked:path
                             block:^BOOL {
                               return [GWOperations setLabel:label ofPath:path];
                             }]) {
    [self reportFailure:nil];
  }
  [self reread];
}

- (void)writeFlag:(unsigned)flag on:(BOOL)on
{
  NSString *error = nil;
  if (![GWItemInfo setFinderFlag:flag on:on ofPath:_path error:&error]) {
    [self reportFailure:error];
  }
  [self reread];
}

- (void)toggleStationery:(NSButton *)sender
{
  [self writeFlag:GWFinderFlagStationery on:[sender state] == NSOnState];
}

- (void)toggleHideExtension:(NSButton *)sender
{
  [self writeFlag:GWFinderFlagExtensionHidden on:[sender state] == NSOnState];
}

- (void)toggleLocked:(NSButton *)sender
{
  BOOL locked = [sender state] == NSOnState;
  BOOL elevate = NO;
  NSString *error = nil;
  if ([GWItemInfo setLocked:locked ofPath:_path needsElevation:&elevate error:&error]) {
    [self reread];
    return;
  }
  if (elevate) {
    [_owner infoWindow:self setLocked:locked ofPath:_path];
    return;
  }
  [self reportFailure:error];
  [self reread];
}

- (void)writeMode:(unsigned)mode
{
  NSString *error = nil;
  if (![GWItemInfo setMode:mode ofPath:_path error:&error]) {
    [self reportFailure:error];
  }
  [self reread];
}

- (void)chooseAccess:(NSPopUpButton *)sender
{
  [self writeMode:GWModeSettingAccess(_info.mode, (GWAccessClass)[sender tag],
                                      (GWAccess)[[sender selectedItem] tag], _info.isFolder)];
}

- (void)toggleModeBit:(NSButton *)sender
{
  unsigned bit = (unsigned)[sender tag];
  [self writeMode:[sender state] == NSOnState ? (_info.mode | bit) : (_info.mode & ~bit)];
}

- (void)enterMode:(id)sender
{
  unsigned mode = 0;
  [[self window] makeFirstResponder:[[self window] contentView]];
  if (!GWParseOctalMode([_modeField stringValue], &mode)) {
    [self reportFailure:GWLocalized(
                            @"The mode must be three or four octal digits, such as 755 or 4755.",
                            @"Info window")];
    [self reread];
    return;
  }
  [self writeMode:mode];
}

#pragma mark - Counting (S-INSP-104)

- (void)startCounting
{
  [_counter cancel];
  _counter = nil;
  _counted = nil;
  _folderSize = nil;
  if (!_info.isFolder || _info.isVolumeRoot) {
    return;
  }
  _counter = [[GWSizeCounter alloc] initWithPaths:@[ _path ]];
  __weak GWInspectorWindowController *weakSelf = self;
  [_counter startWithHandler:^(GWSizeCounter *counter) {
    [weakSelf countDone:counter];
  }];
}

- (void)countDone:(GWSizeCounter *)counter
{
  if (counter != _counter) {
    return;
  }
  _counter = nil;
  _counted = counter;
  _folderSize = GWInspectorFolderSizeText(GWSizeOnDiskText(counter.bytesOnDisk, counter.bytes),
                                          GWGroupedNumber(counter.items));
  [self render];
}

#pragma mark - Live updates (S-INSP-301, S-INSP-302)

- (void)refresh
{
  GWItemInfo *info = [GWItemInfo infoForPath:_path];
  if (info == nil) {
    [self close];
    return;
  }
  if ([info isSameStateAs:_info]) {
    return;
  }
  _info = info;
  [self render];
}

- (void)followToPath:(NSString *)path
{
  _path = [path copy];
  GWItemInfo *info = [GWItemInfo infoForPath:_path];
  if (info == nil) {
    [self close];
    return;
  }
  _info = info;
  _previewKey = nil;
  [self render];
}

- (void)showItemAtPath:(NSString *)path
{
  if ([path isEqualToString:_path]) {
    return;
  }
  /* An edit in progress ends, and a comment is written to the item it was
   * typed for, before the fields show the next item. */
  [[self window] makeFirstResponder:[[self window] contentView]];
  [self commitComment];
  [self followToPath:path];
  [self startCounting];
  [self render];
}

- (void)windowDidBecomeKey:(NSNotification *)note
{
  [self refresh];
}

#pragma mark - Closing (S-INSP-006)

- (BOOL)windowShouldClose:(id)sender
{
  [self commitComment];
  return YES;
}

- (void)windowWillClose:(NSNotification *)note
{
  [self commitComment];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:GWDiskDidRenameNotification
                                                object:nil];
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:GWCustomIconDidChangeNotification
                                                object:nil];
  [_counter cancel];
  _counter = nil;
  [_owner infoWindowWillClose:self];
}

/* File > Close Window closes the Info window when it is in front. */
- (void)closeViewerWindow:(id)sender
{
  [[self window] performClose:sender];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  if (sel_isEqual([item action], @selector(closeViewerWindow:))) {
    return YES;
  }
  return [self respondsToSelector:[item action]];
}

@end
