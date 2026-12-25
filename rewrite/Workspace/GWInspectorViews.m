/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorViews.h"
#import "GWCustomIcons.h"
#import "GWLayoutHost.h"
#import "GWLocalization.h"
#import "GWNativeImage.h"
#import "GWVolumePictures.h"

/* The measures of the Info window: captions end 10 before the values, which
 * start at 104 and run to the right margin. */
static const CGFloat Margin = 12;
static const CGFloat CaptionWidth = 84;
static const CGFloat CaptionGap = 8;
static const CGFloat RowHeight = 19;
static const CGFloat ListLineHeight = 14;
static const CGFloat ControlHeight = 22;
static const CGFloat ControlWidth = 184;
static const CGFloat CheckboxHeight = 19;
static const CGFloat WindowWidth = 300;

@implementation GWInspectorPanel
/* NSPanel closes on Escape, which an edit in progress does not reach. */
- (void)keyDown:(NSEvent *)event
{
  if (![[event charactersIgnoringModifiers] isEqualToString:@"\e"]) {
    [super keyDown:event];
  }
}
@end

@implementation GWInspectorFlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end

@implementation GWInspectorField
- (void)setReadOnly:(BOOL)readOnly
{
  _readOnly = readOnly;
  [self setTextColor:readOnly ? [NSColor disabledControlTextColor] : [NSColor controlTextColor]];
}
- (BOOL)acceptsFirstResponder
{
  return !_readOnly && [super acceptsFirstResponder];
}
- (void)mouseDown:(NSEvent *)event
{
  if (!_readOnly) {
    [super mouseDown:event];
  }
}
@end

/* The window's own surface: the old window painted it in the theme's window
 * colour, a shade lighter than the frame draws by itself. */
@implementation GWInspectorSurface
- (void)drawRect:(NSRect)rect
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(rect);
}
@end

#pragma mark - Disclosure

/* The cell draws, so the press of a click (which draws the cell directly)
 * looks the same as the plain state. */
@interface GWInspectorDisclosureCell : NSButtonCell
@end

@implementation GWInspectorDisclosureCell

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
  /* The theme draws no disclosure triangle, so the window draws its own:
   * 6 wide and 9 high pointing right when closed, 9 wide and 6 high
   * pointing down when open, centred on the title's capitals. */
  BOOL open = [view isKindOfClass:[GWInspectorDisclosure class]] && [(id)view isOpen];
  /* The first two titles stand a point lower than the rest, as they do in
   * the window this replaces. */
  CGFloat lift = [view tag] < 2 ? 0 : 1;
  CGFloat midY = NSMinY(frame) + floor(NSHeight(frame) / 2) + 1 - lift;
  CGFloat x = NSMinX(frame);
  NSBezierPath *triangle = [NSBezierPath bezierPath];
  /* Views here are flipped: y grows downward. */
  if (open) {
    [triangle moveToPoint:NSMakePoint(x, midY - 3)];
    [triangle lineToPoint:NSMakePoint(x + 9, midY - 3)];
    [triangle lineToPoint:NSMakePoint(x + 4.5, midY + 3)];
  }
  else {
    [triangle moveToPoint:NSMakePoint(x + 2, midY - 4.5)];
    [triangle lineToPoint:NSMakePoint(x + 8, midY)];
    [triangle lineToPoint:NSMakePoint(x + 2, midY + 4.5)];
  }
  [triangle closePath];
  [[NSColor darkGrayColor] set];
  [triangle fill];
  NSDictionary *attributes = @{
    NSFontAttributeName : [self font],
    NSForegroundColorAttributeName : [NSColor controlTextColor]
  };
  NSSize size = [[self title] sizeWithAttributes:attributes];
  [[self title] drawAtPoint:NSMakePoint(x + 13, midY - size.height / 2 - 0.5)
             withAttributes:attributes];
}

@end

@implementation GWInspectorDisclosure

+ (Class)cellClass
{
  return [GWInspectorDisclosureCell class];
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self setBordered:NO];
    [self setFont:[NSFont boldSystemFontOfSize:11]];
  }
  return self;
}

- (void)setOpen:(BOOL)open
{
  _open = open;
  [self setNeedsDisplay:YES];
}

- (BOOL)isFlipped
{
  return YES;
}

@end

#pragma mark - Icon well

@implementation GWInspectorIconWell

- (void)setImage:(NSImage *)image
{
  _image = image;
  [self setNeedsDisplay:YES];
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)becomeFirstResponder
{
  [self setNeedsDisplay:YES];
  return YES;
}

- (BOOL)resignFirstResponder
{
  [self setNeedsDisplay:YES];
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
}

- (void)drawRect:(NSRect)rect
{
  if ([[self window] firstResponder] == self) {
    [[NSColor selectedControlColor] set];
    [[NSBezierPath bezierPathWithRect:NSInsetRect([self bounds], 0, 0)] fill];
  }
  GWDrawImageUpright(_image, NSInsetRect([self bounds], 0, 0), 1.0);
}

- (void)copy:(id)sender
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  if (_path != nil && GWCopyCustomIcon(_path, board)) {
    return;
  }
  NSData *tiff = [_image TIFFRepresentation];
  if (tiff == nil) {
    NSBeep();
    return;
  }
  [board declareTypes:@[ NSTIFFPboardType ] owner:nil];
  [board setData:tiff forType:NSTIFFPboardType];
}

- (void)report:(NSString *)error
{
  if (_changed != nil) {
    _changed(error);
  }
}

/* An unusable paste beeps; a failed write is reported. */
- (BOOL)takeIconFrom:(NSPasteboard *)board
{
  if (!_editable || _path == nil) {
    NSBeep();
    return NO;
  }
  NSString *error = nil;
  if (!GWPasteCustomIcon(_path, board, &error)) {
    if (error != nil) {
      [self report:error];
    }
    else {
      NSBeep();
    }
    return NO;
  }
  [self report:nil];
  return YES;
}

- (void)paste:(id)sender
{
  [self takeIconFrom:[NSPasteboard generalPasteboard]];
}

- (void)delete:(id)sender
{
  if (!_editable || _path == nil || [GWCustomIcon iconFamilyAtPath:_path] == nil) {
    NSBeep();
    return;
  }
  NSString *error = nil;
  [self report:GWRemoveCustomIcon(_path, &error) ? nil : (error ?: @"")];
}

- (void)cut:(id)sender
{
  if (!_editable || _path == nil || !GWCopyCustomIcon(_path, [NSPasteboard generalPasteboard])) {
    NSBeep();
    return;
  }
  [self delete:sender];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *keys = [event charactersIgnoringModifiers];
  unichar key = [keys length] > 0 ? [keys characterAtIndex:0] : 0;
  if (key == NSDeleteCharacter || key == NSBackspaceCharacter || key == NSDeleteFunctionKey) {
    [self delete:self];
    return;
  }
  [super keyDown:event];
}

- (void)setEditable:(BOOL)editable
{
  _editable = editable;
  [self unregisterDraggedTypes];
  if (editable) {
    [self registerForDraggedTypes:@[
      GWIconFamilyPboardType, NSFilenamesPboardType, NSTIFFPboardType
    ]];
  }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  return _editable ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  return [self takeIconFrom:[sender draggingPasteboard]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  SEL action = [item action];
  if (sel_isEqual(action, @selector(copy:))) {
    return _image != nil;
  }
  if (sel_isEqual(action, @selector(paste:))) {
    return _editable;
  }
  if (sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(delete:))) {
    return _editable && _path != nil && [GWCustomIcon iconFamilyAtPath:_path] != nil;
  }
  return NO;
}

@end

#pragma mark - Rows and controls

NSTextField *GWInspectorLabel(NSFont *font, NSTextAlignment alignment)
{
  NSTextField *field = [[NSTextField alloc] initWithFrame:NSZeroRect];
  [field setFont:font];
  [field setBezeled:NO];
  [field setBordered:NO];
  [field setDrawsBackground:NO];
  [field setEditable:NO];
  [field setSelectable:YES];
  [field setAlignment:alignment];
  [[field cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
  return field;
}

/* A caption names a key of this application or of GWCore (the rows of
 * GWItemInfo), shown in the user's language. */
static NSString *CaptionText(NSString *key)
{
  NSString *text = GWLocalizedKey(key);
  return [text isEqualToString:key] ? GWCoreLocalizedString(key) : text;
}

static NSString *FolderSizeFormat(void)
{
  return GWLocalized(@"%@ for %@ items", @"size of a folder in the Info window: size, count");
}

NSString *GWInspectorFolderSizeText(NSString *size, NSString *items)
{
  return [NSString stringWithFormat:FolderSizeFormat(), size, items];
}

static NSTextField *Caption(NSString *text, CGFloat y, CGFloat height)
{
  NSTextField *caption = GWInspectorLabel([NSFont boldSystemFontOfSize:11], NSRightTextAlignment);
  [caption setSelectable:NO];
  [caption setStringValue:CaptionText(text)];
  [caption setFrame:NSMakeRect(Margin, y, CaptionWidth, height)];
  return caption;
}

CGFloat GWInspectorAddRows(NSView *body, NSArray *rows, CGFloat y)
{
  CGFloat valueX = Margin + CaptionWidth + CaptionGap;
  CGFloat width = WindowWidth - valueX - Margin;
  NSFont *font = [NSFont systemFontOfSize:11];
  for (NSArray *row in rows) {
    NSString *text = [row objectAtIndex:1];
    NSTextField *value = GWInspectorLabel(font, NSLeftTextAlignment);
    [value setStringValue:text];
    /* A path keeps its ends, which say most; other long values wrap onto
     * a second line rather than lose their middle.  A folder's size is
     * always given room for two lines, as it grows while it is counted:
     * the window must not change size when the count arrives, right after
     * it was shown. */
    CGFloat height = RowHeight;
    NSUInteger lines = [[text componentsSeparatedByString:@"\n"] count];
    NSString *format = FolderSizeFormat();
    NSRange last = [format rangeOfString:@"%@" options:NSBackwardsSearch];
    NSString *tail = [format substringFromIndex:NSMaxRange(last)];
    BOOL roomy = [[row objectAtIndex:0] isEqualToString:@"Size:"] &&
                 (([tail length] > 0 && [text hasSuffix:tail]) ||
                  [text isEqualToString:GWCoreLocalizedString(GWInfoSizePendingText)]);
    if (roomy || (![text hasPrefix:@"/"] &&
                  [text sizeWithAttributes:@{ NSFontAttributeName : font }].width > width - 4)) {
      [[value cell] setLineBreakMode:NSLineBreakByWordWrapping];
      [[value cell] setWraps:YES];
      height = 2 * RowHeight - 2;
    }
    if (lines > 1) {
      /* A list, such as the kinds of a selection: one item to a line. */
      height = lines * ListLineHeight + ListLineHeight / 3;
    }
    [body addSubview:Caption([row objectAtIndex:0], y, RowHeight)];
    [value setFrame:NSMakeRect(valueX, y, width, height)];
    [body addSubview:value];
    y += height;
  }
  return y;
}

CGFloat GWInspectorAddControlRow(NSView *body, NSString *caption, NSView *control, CGFloat y)
{
  CGFloat height = MAX(RowHeight, NSHeight([control frame]));
  if ([caption length] > 0) {
    /* The caption sits on the control's text line, a point below its centre. */
    CGFloat lower = [control isKindOfClass:[NSPopUpButton class]] ? 2 : 1;
    [body addSubview:Caption(caption, y + floor((height - RowHeight) / 2) + lower, RowHeight)];
  }
  [control setFrameOrigin:NSMakePoint(Margin + CaptionWidth + CaptionGap, y)];
  [body addSubview:control];
  return y + height;
}

NSButton *GWInspectorCheckbox(NSString *title, BOOL on)
{
  NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 18)];
  [box setButtonType:NSSwitchButton];
  [box setFont:[NSFont systemFontOfSize:11]];
  [box setTitle:GWLocalizedKey(title)];
  [box setState:on ? NSOnState : NSOffState];
  [box sizeToFit];
  [box setFrameSize:NSMakeSize(NSWidth([box frame]), CheckboxHeight)];
  return box;
}

/* The pop-ups of the window: as wide as the values, with the arrows. */
static NSPopUpButton *StylePopUp(NSRect frame)
{
  NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:frame pullsDown:NO];
  [popUp setFont:[NSFont systemFontOfSize:13]];
  [[popUp cell] setArrowPosition:NSPopUpArrowAtCenter];
  return popUp;
}

static NSImage *Swatch(NSColor *color)
{
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(12, 12)];
  [image lockFocus];
  if (color != nil) {
    [color set];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(1, 1, 10, 10)] fill];
    [[color shadowWithLevel:0.3] set];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(1, 1, 10, 10)] stroke];
  }
  [image unlockFocus];
  return image;
}

NSPopUpButton *GWInspectorLabelPopUp(NSInteger label)
{
  NSPopUpButton *popUp = StylePopUp(NSMakeRect(0, 0, ControlWidth, ControlHeight));
  if (label < 0) {
    [popUp addItemWithTitle:GWLocalized(@"Mixed", @"label of several items that differ")];
    [[popUp lastItem] setTag:-1];
  }
  /* The order and names of the Label menu (S-CORE-028). */
  NSArray *names = @[
    GWLocalizedNoop(@"None", @"label color"), GWLocalizedNoop(@"Gray", @"label color"),
    GWLocalizedNoop(@"Green", @"label color"), GWLocalizedNoop(@"Purple", @"label color"),
    GWLocalizedNoop(@"Blue", @"label color"), GWLocalizedNoop(@"Yellow", @"label color"),
    GWLocalizedNoop(@"Red", @"label color"), GWLocalizedNoop(@"Orange", @"label color")
  ];
  NSArray *colors = @[
    [NSNull null], [NSColor colorWithCalibratedRed:0.66 green:0.66 blue:0.66 alpha:1],
    [NSColor colorWithCalibratedRed:0.70 green:0.86 blue:0.30 alpha:1],
    [NSColor colorWithCalibratedRed:0.76 green:0.56 blue:0.85 alpha:1],
    [NSColor colorWithCalibratedRed:0.37 green:0.66 blue:1.00 alpha:1],
    [NSColor colorWithCalibratedRed:0.99 green:0.89 blue:0.30 alpha:1],
    [NSColor colorWithCalibratedRed:0.99 green:0.40 blue:0.38 alpha:1],
    [NSColor colorWithCalibratedRed:0.99 green:0.69 blue:0.27 alpha:1]
  ];
  for (NSUInteger i = 0; i < [names count]; i++) {
    [popUp addItemWithTitle:GWLocalizedKey([names objectAtIndex:i])];
    id color = [colors objectAtIndex:i];
    [[popUp lastItem] setTag:(NSInteger)i];
    /* None has no swatch: an image would also take the arrows off the pop-up. */
    if ([color isKindOfClass:[NSColor class]]) {
      [[popUp lastItem] setImage:Swatch(color)];
    }
  }
  [popUp selectItemWithTag:label < 0 ? -1 : MIN(label, 7)];
  return popUp;
}

NSPopUpButton *GWInspectorAccessPopUp(GWAccess access)
{
  NSPopUpButton *popUp = StylePopUp(NSMakeRect(0, 0, ControlWidth, ControlHeight));
  const GWAccess order[] = { GWAccessReadWrite, GWAccessReadOnly, GWAccessWriteOnly, GWAccessNone };
  for (size_t i = 0; i < sizeof(order) / sizeof(order[0]); i++) {
    [popUp addItemWithTitle:GWAccessTitle(order[i])];
    [[popUp lastItem] setTag:order[i]];
  }
  [popUp selectItemWithTag:access];
  return popUp;
}

NSString *GWInspectorDate(NSDate *date)
{
  if (date == nil) {
    return @"";
  }
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setFormatterBehavior:NSDateFormatterBehavior10_4];
  [formatter setDateStyle:NSDateFormatterLongStyle];
  [formatter setTimeStyle:NSDateFormatterShortStyle];
  return [formatter stringFromDate:date];
}

/* A text file as a small page, as the page of a document: white with a thin
 * edge and a shadow, the text of its first lines set in a size that stays
 * legible as a texture. */
static NSImage *TextPagePreview(NSString *path)
{
  NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
  if (data == nil || [data length] == 0 || [data length] > 1000000) {
    return nil;
  }
  NSString *text = [[NSString alloc]
      initWithData:[data subdataWithRange:NSMakeRange(0, MIN([data length], 4000))]
          encoding:NSUTF8StringEncoding];
  if (text == nil) {
    return nil;
  }
  const CGFloat pageWidth = 88, pageHeight = 115;
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(pageWidth + 2, pageHeight + 2)];
  [image lockFocus];
  [[NSColor colorWithCalibratedWhite:0.88 alpha:1] set];
  NSRectFill(NSMakeRect(1, 0, pageWidth + 1, pageHeight + 1));
  [[NSColor colorWithCalibratedWhite:0.73 alpha:1] set];
  NSRectFill(NSMakeRect(0, 1, pageWidth, pageHeight));
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(1, 2, pageWidth - 2, pageHeight - 2));
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:5],
    NSForegroundColorAttributeName : [NSColor blackColor]
  };
  [text drawInRect:NSMakeRect(9, 8, pageWidth - 18, pageHeight - 16) withAttributes:attributes];
  [image unlockFocus];
  return image;
}

/* The pixels per point the application draws in (S-VIEW-329). */
static CGFloat PreviewScale(void)
{
  double scale = [[GWSettings sharedSettings] scaleFactor];
  return scale > 0 ? scale : 1.0;
}

NSImage *GWInspectorPreviewImage(GWItemInfo *info)
{
  /* The provider of the column view's preview column (S-INSP-107).  A link
   * shows what it leads to. */
  NSString *path = info.isSymbolicLink ? [info.path stringByResolvingSymlinksInPath] : info.path;
  GWItem *item = [GWItem itemAtPath:path];
  if (info.isVolumeRoot) {
    /* A disk is the hard disk of the theme, as on the desktop, unless it
     * wears a picture of its own (S-DESK-016, S-DESK-050). */
    NSImage *disk = GWVolumePictureForPath(path) ?: GWThemeHardDiskPicture();
    if (disk != nil) {
      return GWImageAtNativeSize(disk, 128, PreviewScale());
    }
  }
  NSString *kind = item.kindDescription;
  BOOL media = [kind hasSuffix:@"Image"] || [kind hasSuffix:@"Movie"] || [kind hasSuffix:@"Audio"];
  if (item != nil && item.kind == GWItemKindFile && !media) {
    NSImage *page = TextPagePreview(path);
    if (page != nil) {
      return page;
    }
  }
  NSImage *image = item != nil && item.kind != GWItemKindFolder
                       ? GWIconForItemShowingPreview(item, 128, YES)
                       : nil;
  /* The picture that fits 128 points best, so a folder or an application is
   * drawn from its large picture, not a small one stretched. */
  return GWImageAtNativeSize(image ?: [[NSWorkspace sharedWorkspace] iconForFile:path], 128,
                             PreviewScale());
}
