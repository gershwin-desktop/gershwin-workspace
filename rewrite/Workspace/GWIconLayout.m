/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWIconLayout.h"
#import <GWCore/GWCore.h>

static const CGFloat CellWidth = 96;
static const CGFloat CellHeight = 88;
static const CGFloat Margin = 8;
static const CGFloat IconSize = 48;
static const CGFloat PlateHeight = 28;

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  static NSMutableDictionary *cache;
  if (cache == nil) {
    cache = [NSMutableDictionary dictionary];
  }
  NSString *extension = [[item.name pathExtension] lowercaseString];
  /* Bundles carry their own picture, so each is its own key. */
  NSString *token = [extension isEqualToString:@"app"] ? item.path : extension;
  NSString *key = [NSString stringWithFormat:@"%d:%@:%d", (int)item.kind, token, (int)size];
  NSImage *image = [cache objectForKey:key];
  if (image == nil) {
    image = [[[NSWorkspace sharedWorkspace] iconForFile:item.path] copy];
    if (image == nil) {
      return nil;
    }
    [image setSize:NSMakeSize(size, size)];
    [cache setObject:image forKey:key];
  }
  return image;
}

@implementation GWIconLayout {
  NSUInteger _columns;
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (BOOL)isOpaque
{
  return YES;
}

#pragma mark - Geometry

- (NSRect)cellRectAtIndex:(NSUInteger)index
{
  NSUInteger columns = MAX(_columns, (NSUInteger)1);
  return NSMakeRect(Margin + (index % columns) * CellWidth, Margin + (index / columns) * CellHeight,
                    CellWidth, CellHeight);
}

- (NSRect)rectOfPart:(GWItemPart)part forItemAtIndex:(NSUInteger)index
{
  NSRect cell = [self cellRectAtIndex:index];
  switch (part) {
    case GWItemPartIcon:
      return NSMakeRect(NSMidX(cell) - IconSize / 2, NSMinY(cell) + 4, IconSize, IconSize);
    case GWItemPartLabel:
      return NSMakeRect(NSMinX(cell) + 4, NSMinY(cell) + IconSize + 8, CellWidth - 8, PlateHeight);
    case GWItemPartWhole:
      break;
  }
  return cell;
}

- (void)tileForWidth:(CGFloat)width minimumHeight:(CGFloat)minHeight
{
  NSUInteger count = [[self.host layoutItems] count];
  _columns = MAX((NSUInteger)1, (NSUInteger)((width - 2 * Margin) / CellWidth));
  NSUInteger rows = (count + _columns - 1) / _columns;
  CGFloat height = MAX(minHeight, 2 * Margin + rows * CellHeight);
  [self setFrameSize:NSMakeSize(width, height)];
  [self setNeedsDisplay:YES];
}

- (NSInteger)indexOfItemAtPoint:(NSPoint)point
{
  NSUInteger count = [[self.host layoutItems] count];
  CGFloat x = point.x - Margin;
  CGFloat y = point.y - Margin;
  if (x < 0 || y < 0) {
    return -1;
  }
  NSUInteger column = (NSUInteger)(x / CellWidth);
  NSUInteger row = (NSUInteger)(y / CellHeight);
  NSUInteger index = row * MAX(_columns, (NSUInteger)1) + column;
  if (column >= _columns || index >= count) {
    return -1;
  }
  return (NSInteger)index;
}

#pragma mark - Updating

- (void)reloadItems
{
  [self tileForWidth:NSWidth([self frame]) minimumHeight:NSHeight([[self superview] bounds])];
}

- (void)refreshSelection
{
  [self setNeedsDisplay:YES];
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirty
{
  [[NSColor controlBackgroundColor] set];
  NSRectFill(dirty);

  NSArray *items = [self.host layoutItems];
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setAlignment:NSCenterTextAlignment];
  [style setLineBreakMode:NSLineBreakByTruncatingMiddle];
  for (NSUInteger i = 0; i < [items count]; i++) {
    if (!NSIntersectsRect([self cellRectAtIndex:i], dirty)) {
      continue;
    }
    GWItem *item = [items objectAtIndex:i];
    BOOL selected = [self.host layoutItemIsSelected:item];
    CGFloat fraction = item.cut ? 0.4 : 1.0;
    NSImage *icon = GWIconForItem(item, IconSize);
    NSRect iconRect = [self rectOfPart:GWItemPartIcon forItemAtIndex:i];
    NSRect plate = [self rectOfPart:GWItemPartLabel forItemAtIndex:i];
    [icon drawInRect:iconRect
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:fraction];
    if (selected) {
      [[NSColor selectedTextBackgroundColor] set];
      NSRectFill(NSInsetRect(plate, 0, 4));
    }
    NSColor *color = selected ? [NSColor selectedTextColor] : [NSColor textColor];
    if (item.cut) {
      color = [color colorWithAlphaComponent:0.4];
    }
    [item.displayName drawInRect:NSInsetRect(plate, 0, 4)
                  withAttributes:@{
                    NSFontAttributeName : [NSFont systemFontOfSize:11],
                    NSForegroundColorAttributeName : color,
                    NSParagraphStyleAttributeName : style
                  }];
  }
}

#pragma mark - Input

- (void)mouseDown:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  NSInteger index = [self indexOfItemAtPoint:point];
  NSArray *items = [self.host layoutItems];
  GWItem *item = index >= 0 ? [items objectAtIndex:(NSUInteger)index] : nil;
  [[self window] makeFirstResponder:self];
  [self.host layoutClickItem:item modifiers:[event modifierFlags]];
  if (item != nil && [event clickCount] == 2) {
    [self.host layoutOpenItem:item];
  }
}

- (void)keyDown:(NSEvent *)event
{
  if ([[event characters] isEqualToString:@"\033"]) {
    [self.host layoutCancelOperation];
    return;
  }
  [super keyDown:event];
}

@end
