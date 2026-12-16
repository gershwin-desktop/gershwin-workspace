/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWInspectorViews.h"
#import "GWCustomIcons.h"
#import "GWLayoutHost.h"

static const CGFloat Margin = 12;
static const CGFloat CaptionWidth = 96;
static const CGFloat RowHeight = 17;
static const CGFloat WindowWidth = 300;

@implementation GWInspectorFlippedView
- (BOOL)isFlipped
{
  return YES;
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
   * pointing right when closed, down when open. */
  BOOL open = [view isKindOfClass:[GWInspectorDisclosure class]] && [(id)view isOpen];
  CGFloat side = 9;
  CGFloat midY = NSMinY(frame) + floor(NSHeight(frame) / 2);
  CGFloat x = NSMinX(frame);
  NSBezierPath *triangle = [NSBezierPath bezierPath];
  /* Views here are flipped: y grows downward. */
  if (open) {
    [triangle moveToPoint:NSMakePoint(x + 4, midY - side / 3)];
    [triangle lineToPoint:NSMakePoint(x + 4 + side, midY - side / 3)];
    [triangle lineToPoint:NSMakePoint(x + 4 + side / 2, midY + side * 2 / 3)];
  }
  else {
    [triangle moveToPoint:NSMakePoint(x + 6, midY - side / 2)];
    [triangle lineToPoint:NSMakePoint(x + 6 + side * 5 / 6, midY)];
    [triangle lineToPoint:NSMakePoint(x + 6, midY + side / 2)];
  }
  [triangle closePath];
  [[NSColor darkGrayColor] set];
  [triangle fill];
  NSDictionary *attributes = @{
    NSFontAttributeName : [self font],
    NSForegroundColorAttributeName : [NSColor controlTextColor]
  };
  NSSize size = [[self title] sizeWithAttributes:attributes];
  [[self title] drawAtPoint:NSMakePoint(x + 20, floor(midY - size.height / 2))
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
  [_image drawInRect:NSInsetRect([self bounds], 0, 0)
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:1.0];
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

static NSTextField *Caption(NSString *text, CGFloat y, CGFloat height)
{
  NSTextField *caption = GWInspectorLabel([NSFont boldSystemFontOfSize:11], NSRightTextAlignment);
  [caption setSelectable:NO];
  [caption setStringValue:text];
  [caption setFrame:NSMakeRect(Margin, y, CaptionWidth, height)];
  return caption;
}

CGFloat GWInspectorAddRows(NSView *body, NSArray *rows, CGFloat y)
{
  CGFloat valueX = Margin + CaptionWidth + 6;
  CGFloat width = WindowWidth - valueX - Margin;
  NSFont *font = [NSFont systemFontOfSize:11];
  for (NSArray *row in rows) {
    NSString *text = [row objectAtIndex:1];
    NSTextField *value = GWInspectorLabel(font, NSLeftTextAlignment);
    [value setStringValue:text];
    /* A path keeps its ends, which say most; other long values wrap onto
     * a second line rather than lose their middle. */
    CGFloat height = RowHeight;
    if (![text hasPrefix:@"/"] &&
        [text sizeWithAttributes:@{ NSFontAttributeName : font }].width > width - 4) {
      [[value cell] setLineBreakMode:NSLineBreakByWordWrapping];
      [[value cell] setWraps:YES];
      height = 2 * RowHeight - 3;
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
    [body addSubview:Caption(caption, y + floor((height - RowHeight) / 2), RowHeight)];
  }
  [control setFrameOrigin:NSMakePoint(Margin + CaptionWidth + 6, y)];
  [body addSubview:control];
  return y + height + 2;
}

NSButton *GWInspectorCheckbox(NSString *title, BOOL on)
{
  NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 18)];
  [box setButtonType:NSSwitchButton];
  [box setFont:[NSFont systemFontOfSize:11]];
  [box setTitle:title];
  [box setState:on ? NSOnState : NSOffState];
  [box sizeToFit];
  return box;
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
  NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 22)
                                                    pullsDown:NO];
  [popUp setFont:[NSFont systemFontOfSize:11]];
  if (label < 0) {
    [popUp addItemWithTitle:@"Mixed"];
    [[popUp lastItem] setTag:-1];
  }
  /* The order and names of the Label menu (S-CORE-028). */
  NSArray *names =
      @[ @"None", @"Gray", @"Green", @"Purple", @"Blue", @"Yellow", @"Red", @"Orange" ];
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
    [popUp addItemWithTitle:[names objectAtIndex:i]];
    id color = [colors objectAtIndex:i];
    [[popUp lastItem] setTag:(NSInteger)i];
    [[popUp lastItem] setImage:Swatch([color isKindOfClass:[NSColor class]] ? color : nil)];
  }
  [popUp selectItemWithTag:label < 0 ? -1 : MIN(label, 7)];
  return popUp;
}

NSPopUpButton *GWInspectorAccessPopUp(GWAccess access)
{
  NSPopUpButton *popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 160, 22)
                                                    pullsDown:NO];
  [popUp setFont:[NSFont systemFontOfSize:11]];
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

NSImage *GWInspectorPreviewImage(GWItemInfo *info)
{
  /* The provider of the column view's preview column (S-INSP-107). */
  GWItem *item = [GWItem itemAtPath:info.path];
  NSImage *image = item != nil ? GWIconForItem(item, 128) : nil;
  return image ?: [[NSWorkspace sharedWorkspace] iconForFile:info.path];
}
