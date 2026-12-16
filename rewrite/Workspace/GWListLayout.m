/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWListLayout.h"
#import <GWCore/GWCore.h>

static NSString *const NameColumn = @"name";
static NSString *const DateColumn = @"date";
static NSString *const SizeColumn = @"size";
static NSString *const KindColumn = @"kind";

static const CGFloat RowIconSize = 16;

@implementation GWListLayout {
  BOOL _syncing; /* we are setting the table's selection ourselves */
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    NSArray *columns = @[
      @[ NameColumn, @"Name", @240 ], @[ DateColumn, @"Date Modified", @150 ],
      @[ SizeColumn, @"Size", @80 ], @[ KindColumn, @"Kind", @120 ]
    ];
    for (NSArray *spec in columns) {
      NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:[spec objectAtIndex:0]];
      [[column headerCell] setStringValue:[spec objectAtIndex:1]];
      [column setWidth:[[spec objectAtIndex:2] doubleValue]];
      [column setEditable:NO];
      if ([[spec objectAtIndex:0] isEqual:NameColumn]) {
        /* A button cell draws an icon and a title side by side. */
        NSButtonCell *cell = [[NSButtonCell alloc] init];
        [cell setBordered:NO];
        [cell setImagePosition:NSImageLeft];
        [cell setAlignment:NSLeftTextAlignment];
        [cell setHighlightsBy:NSNoCellMask];
        [cell setShowsStateBy:NSNoCellMask];
        [column setDataCell:cell];
      }
      [self addTableColumn:column];
    }
    [self setOutlineTableColumn:[[self tableColumns] objectAtIndex:0]];
    [self setAllowsMultipleSelection:YES];
    [self setRowHeight:20];
    [self setDataSource:self];
    [self setDelegate:self];
  }
  return self;
}

- (NSArray *)items
{
  return [self.host layoutItems];
}

#pragma mark - GWLayoutView

- (void)reloadItems
{
  _syncing = YES;
  [self reloadData];
  _syncing = NO;
  [self refreshSelection];
}

- (void)refreshSelection
{
  NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
  NSArray *items = [self items];
  for (NSUInteger i = 0; i < [items count]; i++) {
    if ([self.host layoutItemIsSelected:[items objectAtIndex:i]]) {
      [rows addIndex:i];
    }
  }
  _syncing = YES;
  [self selectRowIndexes:rows byExtendingSelection:NO];
  _syncing = NO;
  [self setNeedsDisplay:YES];
}

- (NSRect)rectOfPart:(GWItemPart)part forItemAtIndex:(NSUInteger)index
{
  NSRect row = [self rectOfRow:(NSInteger)index];
  NSRect nameColumn = [self rectOfColumn:0];
  NSRect cell = NSMakeRect(NSMinX(nameColumn), NSMinY(row), NSWidth(nameColumn), NSHeight(row));
  switch (part) {
    case GWItemPartIcon:
      return NSMakeRect(NSMinX(cell) + 2, NSMinY(cell) + (NSHeight(cell) - RowIconSize) / 2,
                        RowIconSize, RowIconSize);
    case GWItemPartLabel:
      return NSMakeRect(NSMinX(cell) + RowIconSize + 6, NSMinY(cell),
                        NSWidth(cell) - RowIconSize - 6, NSHeight(cell));
    case GWItemPartWhole:
      break;
  }
  return row;
}

#pragma mark - Data source

- (NSInteger)outlineView:(NSOutlineView *)view numberOfChildrenOfItem:(id)item
{
  return item == nil ? (NSInteger)[[self items] count] : 0;
}

- (id)outlineView:(NSOutlineView *)view child:(NSInteger)index ofItem:(id)item
{
  return [[self items] objectAtIndex:(NSUInteger)index];
}

- (BOOL)outlineView:(NSOutlineView *)view isItemExpandable:(id)item
{
  return NO;
}

static NSString *SizeText(GWItem *item)
{
  if (item.kind == GWItemKindFolder) {
    return @"--";
  }
  double size = (double)item.size;
  if (size < 1024) {
    return [NSString stringWithFormat:@"%.0f bytes", size];
  }
  if (size < 1024 * 1024) {
    return [NSString stringWithFormat:@"%.1f KB", size / 1024];
  }
  return [NSString stringWithFormat:@"%.1f MB", size / (1024 * 1024)];
}

- (id)outlineView:(NSOutlineView *)view
    objectValueForTableColumn:(NSTableColumn *)column
                       byItem:(id)item
{
  GWItem *entry = item;
  NSString *identifier = [column identifier];
  if ([identifier isEqual:NameColumn]) {
    return entry.displayName;
  }
  if ([identifier isEqual:DateColumn]) {
    return [entry.modificationDate descriptionWithCalendarFormat:@"%Y-%m-%d %H:%M"
                                                        timeZone:nil
                                                          locale:nil];
  }
  if ([identifier isEqual:SizeColumn]) {
    return SizeText(entry);
  }
  return entry.kindDescription;
}

#pragma mark - Delegate

- (void)outlineView:(NSOutlineView *)view
    willDisplayCell:(id)cell
     forTableColumn:(NSTableColumn *)column
               item:(id)item
{
  GWItem *entry = item;
  NSColor *color = entry.cut ? [NSColor disabledControlTextColor] : [NSColor controlTextColor];
  if ([[column identifier] isEqual:NameColumn]) {
    NSImage *icon = GWIconForItem(entry, RowIconSize);
    [cell setImage:icon];
    [cell setAttributedTitle:[[NSAttributedString alloc]
                                 initWithString:entry.displayName
                                     attributes:@{NSForegroundColorAttributeName : color}]];
  } else {
    [cell setTextColor:color];
  }
}

- (void)outlineViewSelectionDidChange:(NSNotification *)note
{
  if (_syncing) {
    return;
  }
  NSArray *items = [self items];
  NSMutableArray *picked = [NSMutableArray array];
  NSIndexSet *rows = [self selectedRowIndexes];
  for (NSUInteger row = [rows firstIndex]; row != NSNotFound; row = [rows indexGreaterThanIndex:row]) {
    if (row < [items count]) {
      [picked addObject:[items objectAtIndex:row]];
    }
  }
  [self.host layoutSetSelectedItems:picked];
}

- (BOOL)outlineView:(NSOutlineView *)view shouldEditTableColumn:(NSTableColumn *)column item:(id)item
{
  return NO;
}

#pragma mark - Input

- (void)mouseDown:(NSEvent *)event
{
  [super mouseDown:event];
  if ([event clickCount] == 2) {
    NSInteger row = [self clickedRow];
    NSArray *items = [self items];
    if (row >= 0 && (NSUInteger)row < [items count]) {
      [self.host layoutOpenItem:[items objectAtIndex:(NSUInteger)row]];
    }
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
