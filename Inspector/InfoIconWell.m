/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoIconWell.h"
#import "AppearanceMetrics.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "GSFileMetadata.h"
#import "GSIconFamily.h"

NSString *const InfoIconFamilyPboardType = @"io.github.gershwin-desktop.icns";

/* The size icons of plain items are taken at when they become a family;
 * the largest the icon themes draw. */
static const int InfoIconTakenSide = 128;

@implementation InfoIconWell

- (id)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self setImageFrameStyle:NSImageFrameNone];
    [self setImageScaling:NSScaleProportionally];
    [self setEditable:NO];
    [self registerForDraggedTypes:[NSArray arrayWithObjects:InfoIconFamilyPboardType,
                                                            NSFilenamesPboardType, NSTIFFPboardType,
                                                            nil]];
  }
  return self;
}

- (void)dealloc
{
  [_path release];
  [super dealloc];
}

- (void)setPath:(NSString *)path
{
  ASSIGN(_path, path);
}

- (void)setOwner:(id<InfoIconWellOwner>)owner
{
  _owner = owner;
}

#pragma mark - What the pasteboard holds

+ (NSData *)iconFamilyOfFile:(NSString *)path
{
  NSData *icns = [GSFileMetadata customIconDataForPath:path];
  NSImage *picture;

  if (icns != nil) {
    return icns;
  }
  if ([[[path pathExtension] lowercaseString] isEqual:@"icns"]) {
    icns = [NSData dataWithContentsOfFile:path];
    return [GSIconFamily imageWithICNSData:icns] != nil ? icns : nil;
  }
  /* A picture becomes the icon; for anything else it is the icon it shows. */
  picture = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
  if (picture == nil) {
    picture = [[FSNodeRep sharedInstance] iconOfSize:InfoIconTakenSide
                                             forNode:[FSNode nodeWithPath:path]];
  }
  return [GSIconFamily icnsDataWithImage:picture];
}

+ (NSData *)iconFamilyFromPasteboard:(NSPasteboard *)pb
{
  NSString *type =
      [pb availableTypeFromArray:[NSArray arrayWithObjects:InfoIconFamilyPboardType,
                                                           NSFilenamesPboardType, nil]];

  if ([type isEqual:InfoIconFamilyPboardType]) {
    return [pb dataForType:InfoIconFamilyPboardType];
  }
  if ([type isEqual:NSFilenamesPboardType]) {
    NSArray *paths = [pb propertyListForType:NSFilenamesPboardType];

    /* One icon for one item; several have no one icon to give. */
    return [paths count] == 1 ? [self iconFamilyOfFile:[paths objectAtIndex:0]] : nil;
  }
  if ([NSImage canInitWithPasteboard:pb]) {
    return [GSIconFamily icnsDataWithImage:[[[NSImage alloc] initWithPasteboard:pb] autorelease]];
  }
  return nil;
}

/* Whether the pasteboard has something to make an icon of; cheaper than
 * making it, for menu validation and dragging. */
+ (BOOL)pasteboardHasIcon:(NSPasteboard *)pb
{
  NSArray *types = [pb types];

  if ([types containsObject:InfoIconFamilyPboardType]) {
    return YES;
  }
  if ([types containsObject:NSFilenamesPboardType]) {
    return [[pb propertyListForType:NSFilenamesPboardType] count] == 1;
  }
  return [NSImage canInitWithPasteboard:pb];
}

#pragma mark - Edit commands

- (BOOL)canChange
{
  return _owner != nil && [_owner iconWellCanChangeIcon:self];
}

- (BOOL)hasCustomIcon
{
  return _path != nil && [GSFileMetadata customIconDataForPath:_path] != nil;
}

- (void)copyToPasteboard:(NSPasteboard *)pb
{
  NSData *icns = [[self class] iconFamilyOfFile:_path];
  NSImage *image = [GSIconFamily imageWithICNSData:icns];

  if (icns == nil) {
    return;
  }
  /* The family for Info windows, a picture for everything else. */
  [pb declareTypes:[NSArray arrayWithObjects:InfoIconFamilyPboardType, NSTIFFPboardType, nil]
             owner:nil];
  [pb setData:icns forType:InfoIconFamilyPboardType];
  [pb setData:[image TIFFRepresentation] forType:NSTIFFPboardType];
}

- (void)copy:(id)sender
{
  [self copyToPasteboard:[NSPasteboard generalPasteboard]];
}

- (void)delete:(id)sender
{
  if ([self canChange] && [self hasCustomIcon]) {
    [_owner iconWell:self changeIconTo:nil];
  }
}

- (void)cut:(id)sender
{
  if ([self canChange] && [self hasCustomIcon]) {
    [self copyToPasteboard:[NSPasteboard generalPasteboard]];
    [_owner iconWell:self changeIconTo:nil];
  }
}

- (void)pasteFromPasteboard:(NSPasteboard *)pb
{
  NSData *icns;

  if ([self canChange] == NO) {
    return;
  }
  icns = [[self class] iconFamilyFromPasteboard:pb];
  if (icns == nil) {
    NSBeep();
    return;
  }
  [_owner iconWell:self changeIconTo:icns];
}

- (void)paste:(id)sender
{
  [self pasteFromPasteboard:[NSPasteboard generalPasteboard]];
}

- (BOOL)validateMenuItem:(id<NSMenuItem>)item
{
  SEL action = [item action];

  if (sel_isEqual(action, @selector(copy:))) {
    return _path != nil;
  }
  if (sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(delete:))) {
    return [self canChange] && [self hasCustomIcon];
  }
  if (sel_isEqual(action, @selector(paste:))) {
    return [self canChange] && [[self class] pasteboardHasIcon:[NSPasteboard generalPasteboard]];
  }
  return NO;
}

#pragma mark - Selection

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

- (void)keyDown:(NSEvent *)event
{
  NSString *chars = [event charactersIgnoringModifiers];
  unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;

  if (c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) {
    [self delete:self];
    return;
  }
  [super keyDown:event];
}

- (BOOL)isSelected
{
  return [[self window] firstResponder] == self && [[self window] isKeyWindow];
}

- (void)drawRect:(NSRect)rect
{
  NSRect bounds = [self bounds];

  if (_dropTarget || [self isSelected]) {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:4 yRadius:4];

    [[[NSColor selectedControlColor] colorWithAlphaComponent:0.6] set];
    [p fill];
  }
  [[self image]
      drawInRect:NSInsetRect(bounds, METRICS_INFO_ICON_WELL_INSET, METRICS_INFO_ICON_WELL_INSET)
        fromRect:NSZeroRect
       operation:NSCompositeSourceOver
        fraction:1.0];
}

#pragma mark - Dropping

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
  NSArray *paths = [[sender draggingPasteboard] propertyListForType:NSFilenamesPboardType];

  /* The item's own icon dropped on itself changes nothing. */
  if ([self canChange] == NO ||
      [[self class] pasteboardHasIcon:[sender draggingPasteboard]] == NO ||
      [paths containsObject:_path]) {
    return NSDragOperationNone;
  }
  _dropTarget = YES;
  [self setNeedsDisplay:YES];
  return NSDragOperationCopy;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender
{
  _dropTarget = NO;
  [self setNeedsDisplay:YES];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
  NSData *icns = [[self class] iconFamilyFromPasteboard:[sender draggingPasteboard]];

  _dropTarget = NO;
  [self setNeedsDisplay:YES];
  if (icns == nil) {
    return NO;
  }
  [_owner iconWell:self changeIconTo:icns];
  return YES;
}

@end
