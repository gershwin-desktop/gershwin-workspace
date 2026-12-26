/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWColumnLayout.h"
#import "GWExtensionsManager.h"
#import "GWImageDrawing.h"
#import "GWItemCollectionController.h"
#import "GWLocalization.h"
#import "GWLookInsidePreview.h"
#import "GWOperations.h"

/* Whether selecting item opens a column of what it holds.  A package is
 * one item, as a file is: it gets the preview column and no disclosure
 * triangle, as on the old application (S-VIEW-214). */
static BOOL GWColumnLooksInto(GWItem *item)
{
  return item.kind == GWItemKindFolder && !item.isPackage;
}

static const CGFloat ListIconSize = 16;
/* As far as the pointer goes with the button down before a press on an item
 * becomes a drag, as in the icon and list views. */
static const CGFloat DragThreshold = 3;

@interface GWColumnLayout () <GWFolderModelObserver>
@end

@implementation GWColumnLayout {
  /* Per column: path, items (nil for a preview), the previewed item. */
  NSMutableArray *_paths;
  NSMutableArray *_listings;
  /* Per column the row of each item by path (NSNull for a preview), and
   * the collection's column's by identity too, so finding one row does not
   * walk a column. */
  NSMutableArray *_rowsByPath;
  NSDictionary *_currentRowsByIdentity;
  /* The models of the columns other than the window's own folder, which
   * the window observes: observed, so a file that comes or goes there
   * shows as it does in the window's folder.  path -> GWFolderModel */
  NSMutableDictionary *_columnModels;
  /* Per column: how far it is scrolled, the name of the row it highlights
   * (NSNull for none) and its scroller (only shown for a listing; the
   * preview column is always the last).  Every column scrolls on its own,
   * so the next column starts at its top while the row that opened it sits
   * low in a long column (S-VIEW-202). */
  NSMutableArray *_offsets;
  NSMutableArray *_marks;
  NSMutableArray *_scrollers;
  /* The folder row a drag is over (S-CORE-090). */
  GWItem *_dropTarget;
  /* Paths of the selection the columns were built for (S-VIEW-206). */
  NSArray *_shownSelection;
  GWItem *_previewed;
  /* The compact content picture of the previewed item, if it has one (S-LOOK-202). */
  NSView *_previewView;
  NSUInteger _current; /* index of the collection's column */
  NSRect _band;
  NSPoint _pressPoint;
  BOOL _pressOnItem;
  BOOL _dragStarted;
}

@synthesize collection = _collection;

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _columnWidth = 205;
    _textSize = 12;
    _showsIcons = YES;
    _showsPreviewColumn = YES;
    _showsIconPreview = YES;
    _sortKey = GWSortByName;
    _paths = [NSMutableArray array];
    _listings = [NSMutableArray array];
    _rowsByPath = [NSMutableArray array];
    _columnModels = [NSMutableDictionary dictionary];
    _offsets = [NSMutableArray array];
    _marks = [NSMutableArray array];
    _scrollers = [NSMutableArray array];
    /* Drops go onto a folder row of any column, or into a column's folder
     * (S-CORE-090). */
    [self registerForDraggedTypes:[GWItemCollectionController dropTypes]];
    /* An extension's badges come and go with work it does in the
     * background (S-EXT-027). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(extensionBadgesDidChange:)
                                                 name:GWExtensionBadgesDidChangeNotification
                                               object:nil];
  }
  return self;
}

/* Whole points, never below 100 (S-VIEW-202). */
- (void)setColumnWidth:(CGFloat)columnWidth
{
  _columnWidth = MAX(100, round(columnWidth));
  [self placePreviewView];
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)acceptsFirstResponder
{
  return YES;
}

- (NSView *)documentView
{
  return self;
}

- (BOOL)extendsRanges
{
  return YES;
}

- (CGFloat)rowHeight
{
  return _textSize + 7;
}

#pragma mark - Columns

/* No icons leave their room to the names (S-PREF-303). */
- (CGFloat)iconSpace
{
  return _showsIcons ? ListIconSize : 0;
}

- (NSArray *)itemsOfFolder:(NSString *)folder
{
  GWFolderModel *model = [_columnModels objectForKey:folder];
  if (model == nil) {
    model = [GWFolderModel modelForPath:folder];
    [model addObserver:self];
    [_columnModels setObject:model forKey:folder];
  }
  return GWSortedItems(model.items, (GWSortKey)_sortKey, YES);
}

/* Columns that went stop being observed. */
- (void)keepColumnModelsOf:(NSArray *)paths
{
  for (NSString *path in [_columnModels allKeys]) {
    if (![paths containsObject:path]) {
      [[_columnModels objectForKey:path] removeObserver:self];
      [_columnModels removeObjectForKey:path];
    }
  }
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  [self reloadItems];
}

/* A column's folder that went is gone from its parent too, which the next
 * reload shows; its own folder's window closes on its own. */
- (void)folderModelDidVanish:(GWFolderModel *)model
{
  [model removeObserver:self];
  [_columnModels removeObjectsForKeys:[_columnModels allKeysForObject:model]];
  [self reloadItems];
}

- (NSArray *)currentItems
{
  return GWSortedItems(_collection.items ?: @[], (GWSortKey)_sortKey, YES);
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  for (GWFolderModel *model in [_columnModels allValues]) {
    [model removeObserver:self];
  }
}

- (void)extensionBadgesDidChange:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
}

- (void)decorationDidLoad
{
  [self setNeedsDisplay:YES];
}

- (void)reloadItems
{
  NSString *root = _rootPath ?: _folderPath;
  if (![_folderPath isEqualToString:root] &&
      ![_folderPath hasPrefix:[root stringByAppendingString:@"/"]] &&
      ![root isEqualToString:@"/"]) {
    root = _folderPath;
  }
  _rootPath = [root copy];
  NSDictionary *oldOffsets = [NSDictionary dictionaryWithObjects:_offsets forKeys:_paths];
  NSDictionary *oldMarks = [NSDictionary dictionaryWithObjects:_marks forKeys:_paths];
  NSArray *oldPaths = [_paths copy];
  [_paths removeAllObjects];
  [_listings removeAllObjects];
  NSMutableArray *chain = [NSMutableArray array];
  for (NSString *p = _folderPath; p != nil;) {
    [chain insertObject:p atIndex:0];
    if ([p isEqualToString:root] || [p isEqualToString:@"/"]) {
      break;
    }
    p = [p stringByDeletingLastPathComponent];
  }
  for (NSString *p in chain) {
    [_paths addObject:p];
    [_listings
        addObject:[p isEqualToString:_folderPath] ? [self currentItems] : [self itemsOfFolder:p]];
  }
  _current = [_paths count] - 1;
  _previewed = nil;
  NSArray *selected = [_collection selectedItems];
  _shownSelection = [selected valueForKey:@"path"];
  if ([selected count] == 1) {
    GWItem *only = [selected firstObject];
    [_paths addObject:only.path];
    if (GWColumnLooksInto(only)) {
      [_listings addObject:[self itemsOfFolder:only.path]];
    }
    else if (_showsPreviewColumn) {
      /* One selected file gets its preview column; several get none (S-VIEW-201). */
      [_listings addObject:[NSNull null]];
      _previewed = only;
    }
    else {
      [_paths removeLastObject];
    }
  }
  [self indexRows];
  [self keepColumnModelsOf:_paths];
  [self placePreviewView];
  /* The view is as tall as the room; the columns scroll inside it. */
  CGFloat width = [_paths count] * _columnWidth;
  NSSize visible = GWRoomForDocument(self, 0, width, 0);
  [self setFrameSize:NSMakeSize(GWDocumentExtent(width, visible.width), visible.height)];
  [self placeOffsetsFrom:oldOffsets marks:oldMarks];
  [self setNeedsDisplay:YES];
  /* The deepest column is scrolled into view whole (S-VIEW-202) when the
   * columns change, not when a file comes or goes in one of them: that
   * would take the view away from where the user scrolled it. */
  if ([_paths isEqualToArray:oldPaths]) {
    return;
  }
  NSRect last =
      NSMakeRect(([_paths count] - 1) * _columnWidth, NSMinY([self visibleRect]), _columnWidth, 1);
  [self scrollRectToVisible:last];
}

- (void)indexRows
{
  [_rowsByPath removeAllObjects];
  _currentRowsByIdentity = nil;
  for (NSUInteger c = 0; c < [_listings count]; c++) {
    id listing = [_listings objectAtIndex:c];
    if (![listing isKindOfClass:[NSArray class]]) {
      [_rowsByPath addObject:[NSNull null]];
      continue;
    }
    NSMutableDictionary *byPath = [NSMutableDictionary dictionaryWithCapacity:[listing count]];
    NSMutableDictionary *byIdentity = [NSMutableDictionary dictionaryWithCapacity:[listing count]];
    [listing enumerateObjectsUsingBlock:^(GWItem *item, NSUInteger row, BOOL *stop) {
      /* The first of equal keys, as a search from the top finds it. */
      if ([byPath objectForKey:item.path] == nil) {
        [byPath setObject:@(row) forKey:item.path];
      }
      if ([byIdentity objectForKey:item.identity] == nil) {
        [byIdentity setObject:@(row) forKey:item.identity];
      }
    }];
    [_rowsByPath addObject:byPath];
    if (c == _current) {
      _currentRowsByIdentity = byIdentity;
    }
  }
}

/* The row of the item with path in column, or NSNotFound. */
- (NSUInteger)rowOfPath:(NSString *)path inColumn:(NSUInteger)column
{
  id rows = column < [_rowsByPath count] ? [_rowsByPath objectAtIndex:column] : nil;
  NSNumber *row = [rows isKindOfClass:[NSDictionary class]] ? [rows objectForKey:path] : nil;
  return row != nil ? [row unsignedIntegerValue] : NSNotFound;
}

/* The row a column highlights: the selection in the collection's column,
 * else the folder or file the next column shows. */
- (NSString *)markOfColumn:(NSUInteger)column
{
  if (column == _current) {
    NSSet *selected = [NSSet setWithArray:[[_collection selectedItems] valueForKey:@"path"]];
    for (GWItem *item in [_listings objectAtIndex:column]) {
      if ([selected containsObject:item.path]) {
        return item.name;
      }
    }
    return nil;
  }
  if (column + 1 < [_paths count]) {
    return [[_paths objectAtIndex:column + 1] lastPathComponent];
  }
  return nil;
}

/* A column that shows a folder it showed before keeps its scroll, unless
 * its highlighted row changed: then that row is scrolled into view, as
 * little as needed (S-VIEW-204).  A new column starts at its top. */
- (void)placeOffsetsFrom:(NSDictionary *)oldOffsets marks:(NSDictionary *)oldMarks
{
  [_offsets removeAllObjects];
  [_marks removeAllObjects];
  for (NSUInteger c = 0; c < [_paths count]; c++) {
    NSString *path = [_paths objectAtIndex:c];
    id listing = [_listings objectAtIndex:c];
    NSString *mark = [listing isKindOfClass:[NSArray class]] ? [self markOfColumn:c] : nil;
    [_marks addObject:mark ?: (id)[NSNull null]];
    [_offsets addObject:[oldOffsets objectForKey:path] ?: @0];
    id oldMark = [oldMarks objectForKey:path];
    if (mark != nil && ![oldMark isEqual:mark]) {
      NSUInteger row = [[listing valueForKey:@"name"] indexOfObject:mark];
      if (row != NSNotFound) {
        [self showRow:row ofColumn:c];
      }
    }
  }
  [self placeScrollers];
}

- (CGFloat)offsetOfColumn:(NSUInteger)column
{
  return column < [_offsets count] ? [[_offsets objectAtIndex:column] doubleValue] : 0;
}

/* Everything a column could scroll: its rows below the view's height. */
- (CGFloat)scrollRangeOfColumn:(NSUInteger)column
{
  id listing = [_listings objectAtIndex:column];
  if (![listing isKindOfClass:[NSArray class]]) {
    return 0;
  }
  return MAX(0, [listing count] * [self rowHeight] - NSHeight([self bounds]));
}

- (void)setOffset:(CGFloat)offset ofColumn:(NSUInteger)column
{
  if (column >= [_offsets count]) {
    return;
  }
  offset = round(MAX(0, MIN(offset, [self scrollRangeOfColumn:column])));
  [_offsets replaceObjectAtIndex:column withObject:@(offset)];
  [self updateScrollerOfColumn:column];
  [self setNeedsDisplay:YES];
}

- (void)showRow:(NSUInteger)row ofColumn:(NSUInteger)column
{
  CGFloat top = row * [self rowHeight];
  CGFloat offset = [self offsetOfColumn:column];
  CGFloat height = NSHeight([self bounds]);
  if (top < offset) {
    offset = top;
  }
  else if (top + [self rowHeight] > offset + height) {
    offset = top + [self rowHeight] - height;
  }
  [self setOffset:offset ofColumn:column];
}

/* Each listing column has its own scroller at its right edge, shown also
 * when there is nothing to scroll, as a browser's columns do. */
- (void)placeScrollers
{
  CGFloat thickness = [NSScroller scrollerWidth];
  for (NSUInteger c = 0; c < [_paths count]; c++) {
    if (![[_listings objectAtIndex:c] isKindOfClass:[NSArray class]]) {
      continue;
    }
    NSRect frame =
        NSMakeRect((c + 1) * _columnWidth - 1 - thickness, 0, thickness, NSHeight([self bounds]));
    NSScroller *scroller = c < [_scrollers count] ? [_scrollers objectAtIndex:c] : nil;
    if (scroller == nil) {
      scroller = [[NSScroller alloc] initWithFrame:frame];
      [scroller setTarget:self];
      [scroller setAction:@selector(scrollerMoved:)];
      [_scrollers addObject:scroller];
    }
    [scroller setFrame:frame];
    if ([scroller superview] != self) {
      [self addSubview:scroller];
    }
    [self updateScrollerOfColumn:c];
  }
  /* Scrollers of columns that are gone, or that show a preview now. */
  for (NSUInteger c = 0; c < [_scrollers count]; c++) {
    if (c >= [_paths count] || ![[_listings objectAtIndex:c] isKindOfClass:[NSArray class]]) {
      [[_scrollers objectAtIndex:c] removeFromSuperview];
    }
  }
}

- (void)updateScrollerOfColumn:(NSUInteger)column
{
  if (column >= [_scrollers count] || column >= [_listings count] ||
      ![[_listings objectAtIndex:column] isKindOfClass:[NSArray class]]) {
    return;
  }
  NSScroller *scroller = [_scrollers objectAtIndex:column];
  NSArray *listing = [_listings objectAtIndex:column];
  CGFloat range = [self scrollRangeOfColumn:column];
  CGFloat total = [listing count] * [self rowHeight];
  [scroller setEnabled:range > 0];
  [scroller setKnobProportion:range > 0 ? NSHeight([self bounds]) / total : 1];
  [scroller setDoubleValue:range > 0 ? [self offsetOfColumn:column] / range : 0];
}

- (void)scrollerMoved:(NSScroller *)scroller
{
  NSUInteger column = [_scrollers indexOfObjectIdenticalTo:scroller];
  if (column == NSNotFound) {
    return;
  }
  CGFloat offset = [self offsetOfColumn:column];
  CGFloat page = NSHeight([self bounds]) - [self rowHeight];
  switch ([scroller hitPart]) {
    case NSScrollerDecrementLine:
      offset -= [self rowHeight];
      break;
    case NSScrollerIncrementLine:
      offset += [self rowHeight];
      break;
    case NSScrollerDecrementPage:
      offset -= page;
      break;
    case NSScrollerIncrementPage:
      offset += page;
      break;
    default:
      offset = [scroller doubleValue] * [self scrollRangeOfColumn:column];
      break;
  }
  [self setOffset:offset ofColumn:column];
}

- (void)scrollWheel:(NSEvent *)event
{
  /* The wheel scrolls the column under the pointer; sideways, and over a
   * column with nothing to scroll, the view itself (S-VIEW-202). */
  NSUInteger column = [self columnAtX:[self localPoint:event].x];
  BOOL sideways = ([event modifierFlags] & NSShiftKeyMask) != 0 || [event deltaY] == 0;
  if (sideways || column >= [_listings count] || [self scrollRangeOfColumn:column] <= 0) {
    [super scrollWheel:event];
    return;
  }
  /* As far per notch as the view scrolls, a page with Option. */
  CGFloat step = [[self enclosingScrollView] verticalLineScroll];
  if (step <= 0) {
    step = [self rowHeight];
  }
  if ([event modifierFlags] & NSAlternateKeyMask) {
    step = NSHeight([self bounds]) - [self rowHeight];
  }
  [self setOffset:[self offsetOfColumn:column] - step * [event deltaY] ofColumn:column];
}

- (void)refreshSelection
{
  /* The column after the current one follows the selection, but only a
   * selection that differs from the one shown rebuilds the columns
   * (S-VIEW-206); the rest only redraws, as for a change of key window. */
  NSArray *selected = [[_collection selectedItems] valueForKey:@"path"];
  if ([selected isEqual:_shownSelection]) {
    [self setNeedsDisplay:YES];
    return;
  }
  [self reloadItems];
}

- (NSArray *)columnDescriptions
{
  NSMutableArray *columns = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_paths count]; i++) {
    [columns addObject:@{
      @"path" : [_paths objectAtIndex:i],
      @"preview" : @(![[_listings objectAtIndex:i] isKindOfClass:[NSArray class]]),
      @"scrollOffset" : NSStringFromPoint(NSMakePoint(0, [self offsetOfColumn:i])),
      @"frame" : [NSValue
          valueWithRect:NSMakeRect(i * _columnWidth, 0, _columnWidth, NSHeight([self bounds]))]
    }];
  }
  return columns;
}

/* A row ends where its column's scroller starts. */
- (NSRect)rectOfRow:(NSUInteger)row column:(NSUInteger)column
{
  return NSMakeRect(column * _columnWidth, row * [self rowHeight] - [self offsetOfColumn:column],
                    _columnWidth - 1 - [NSScroller scrollerWidth], [self rowHeight]);
}

/* The row of a column at a height of the view, NSNotFound below the last. */
- (NSUInteger)rowAtY:(CGFloat)y column:(NSUInteger)column
{
  NSInteger row = (NSInteger)floor((y + [self offsetOfColumn:column]) / [self rowHeight]);
  id listing = column < [_listings count] ? [_listings objectAtIndex:column] : nil;
  if (![listing isKindOfClass:[NSArray class]] || row < 0 || row >= (NSInteger)[listing count]) {
    return NSNotFound;
  }
  return (NSUInteger)row;
}

#pragma mark - GWLayoutView

- (NSArray *)displayedItems
{
  return _current < [_listings count] ? [_listings objectAtIndex:_current] : @[];
}

- (NSArray *)lastListingItems
{
  for (id listing in [_listings reverseObjectEnumerator]) {
    if ([listing isKindOfClass:[NSArray class]]) {
      return listing;
    }
  }
  return @[];
}

- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  /* The collection's column first, then any other by path. */
  NSUInteger column = _current;
  NSNumber *own = [_currentRowsByIdentity objectForKey:item.identity];
  NSUInteger row = own != nil ? [own unsignedIntegerValue] : NSNotFound;
  for (NSUInteger c = 0; row == NSNotFound && c < [_listings count]; c++) {
    row = [self rowOfPath:item.path inColumn:c];
    column = c;
  }
  if (row == NSNotFound) {
    return NSZeroRect;
  }
  NSRect whole = [self rectOfRow:row column:column];
  NSRect icon =
      NSMakeRect(NSMinX(whole) + 3, NSMinY(whole) + 1, [self iconSpace], [self iconSpace]);
  if (part == GWItemPartIcon) {
    return icon;
  }
  if (part == GWItemPartLabel) {
    return NSMakeRect(NSMaxX(icon) + 4, NSMinY(whole), NSMaxX(whole) - NSMaxX(icon) - 20,
                      NSHeight(whole));
  }
  return whole;
}

- (NSUInteger)columnAtX:(CGFloat)x
{
  return x < 0 ? NSNotFound : (NSUInteger)floor(x / _columnWidth);
}

- (GWItem *)itemAtPoint:(NSPoint)point
{
  if ([self columnAtX:point.x] != _current) {
    return nil;
  }
  NSUInteger row = [self rowAtY:point.y column:_current];
  return row != NSNotFound ? [[self displayedItems] objectAtIndex:row] : nil;
}

- (NSArray *)itemsInRect:(NSRect)rect
{
  NSMutableArray *found = [NSMutableArray array];
  for (GWItem *item in [self displayedItems]) {
    if (NSIntersectsRect(rect, [self rectOfPart:GWItemPartWhole forItem:item])) {
      [found addObject:item];
    }
  }
  return found;
}

- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  NSArray *items = [self displayedItems];
  if (item == nil) {
    /* With nothing selected Up starts at the end, Right and Down at the
     * top and Left does nothing (S-CORE-066). */
    if (direction == GWDirectionLeft) {
      return nil;
    }
    return direction == GWDirectionUp ? [items lastObject] : [items firstObject];
  }
  if (direction == GWDirectionLeft || direction == GWDirectionRight) {
    return nil;
  }
  NSInteger row = (NSInteger)[items indexOfObject:item] + (direction == GWDirectionDown ? 1 : -1);
  return row >= 0 && row < (NSInteger)[items count] ? [items objectAtIndex:(NSUInteger)row] : nil;
}

- (BOOL)escapeKeepsSelection
{
  return YES;
}

- (void)scrollItemToVisible:(GWItem *)item
{
  NSRect whole = [self rectOfPart:GWItemPartWhole forItem:item];
  if (NSIsEmptyRect(whole)) {
    return;
  }
  NSUInteger column = [self columnAtX:NSMidX(whole)];
  NSUInteger row =
      (NSUInteger)round((NSMinY(whole) + [self offsetOfColumn:column]) / [self rowHeight]);
  [self showRow:row ofColumn:column];
  [self scrollRectToVisible:[self rectOfPart:GWItemPartWhole forItem:item]];
}

- (void)setBandRect:(NSRect)band
{
  _band = band;
  [self setNeedsDisplay:YES];
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirty
{
  [[NSColor whiteColor] set];
  NSRectFill(dirty);
  NSDictionary *plain = @{ NSFontAttributeName : [NSFont systemFontOfSize:_textSize] };
  CGFloat iconSpace = [self iconSpace];
  BOOL active = [[self window] isKeyWindow];
  for (NSUInteger c = 0; c < [_paths count]; c++) {
    CGFloat x = c * _columnWidth;
    [[NSColor lightGrayColor] set];
    NSRectFill(NSMakeRect(x + _columnWidth - 1, NSMinY(dirty), 1, NSHeight(dirty)));
    id listing = [_listings objectAtIndex:c];
    if (![listing isKindOfClass:[NSArray class]]) {
      [self drawPreviewInColumn:c];
      continue;
    }
    /* Earlier columns highlight the folder the next column shows. */
    NSString *next = c + 1 < [_paths count] ? [_paths objectAtIndex:c + 1] : nil;
    /* Rows are all one height, so only those the dirty rect reaches are
     * looked at, not all of a big folder. */
    CGFloat rowHeight = [self rowHeight], offset = [self offsetOfColumn:c];
    NSInteger first = MAX(0, (NSInteger)floor((NSMinY(dirty) + offset) / rowHeight));
    NSInteger last =
        MIN((NSInteger)[listing count] - 1, (NSInteger)floor((NSMaxY(dirty) + offset) / rowHeight));
    for (NSInteger row = first; row <= last; row++) {
      GWItem *item = [listing objectAtIndex:(NSUInteger)row];
      NSRect r = [self rectOfRow:(NSUInteger)row column:c];
      if (!NSIntersectsRect(r, dirty)) {
        continue;
      }
      BOOL target = _dropTarget != nil && [item.path isEqualToString:_dropTarget.path];
      BOOL chosen = c == _current ? [_collection isSelected:item]
                                  : (c < _current && [item.path isEqualToString:next]);
      BOOL highlighted = target || chosen;
      BOOL strong = target || (active && c == _current);
      NSDictionary *attributes = plain;
      if (highlighted) {
        [GWSelectionColor(strong) set];
        NSRectFill(r);
        if (strong) {
          attributes = @{
            NSFontAttributeName : [NSFont systemFontOfSize:_textSize],
            NSForegroundColorAttributeName : GWSelectionTextColor(YES)
          };
        }
      }
      if (item.dimmed) {
        /* Also without icons a cut or busy item looks dimmed (S-OPS-007a). */
        NSMutableDictionary *faded = [attributes mutableCopy];
        NSColor *text =
            [attributes objectForKey:NSForegroundColorAttributeName] ?: [NSColor textColor];
        [faded setObject:GWDimmedTextColor(text) forKey:NSForegroundColorAttributeName];
        attributes = faded;
      }
      if (_showsIcons) {
        NSRect icon = NSMakeRect(NSMinX(r) + 3, NSMinY(r) + 1, iconSpace, iconSpace);
        GWDrawImageUpright(GWIconForItemInLayout(self, item, iconSpace, _showsIconPreview), icon,
                           item.dimmed ? GWDimmedFraction : 1.0);
        [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                    inIconRect:icon
                                                       flipped:[self isFlipped]];
      }
      [item.displayName drawInRect:NSMakeRect(NSMinX(r) + iconSpace + 7, NSMinY(r) + 2,
                                              NSWidth(r) - iconSpace - 27, NSHeight(r))
                    withAttributes:attributes];
      if (GWColumnLooksInto(item)) {
        GWDrawDisclosureTriangle(NO, NSMakeRect(NSMaxX(r) - 18, NSMinY(r), 12, NSHeight(r)),
                                 highlighted && strong ? [NSColor selectedTextColor]
                                                       : [NSColor darkGrayColor]);
      }
    }
  }
  GWDrawBand(_band);
}

/* Images, text, rich text and PDF show their content in the preview column;
 * everything else shows its large icon (S-LOOK-202).  A preview view is
 * built for one frame and never resized, so a new frame builds a new one. */
- (NSRect)pictureRect
{
  return NSMakeRect(([_paths count] - 1) * _columnWidth, 8, _columnWidth - 1, _columnWidth - 16);
}

- (void)placePreviewView
{
  [_previewView removeFromSuperview];
  _previewView = nil;
  if (_previewed == nil) {
    return;
  }
  switch (GWPreviewKindOfPath(_previewed.path, [GWLookInsidePreview imageExtensions])) {
    case GWPreviewKindImage:
    case GWPreviewKindText:
    case GWPreviewKindRichText:
    case GWPreviewKindPDF:
      _previewView = [GWLookInsidePreview viewForPath:_previewed.path
                                                frame:[self pictureRect]
                                                style:GWPreviewStyleCompact];
      if (_previewView != nil) {
        [self addSubview:_previewView];
      }
      break;
    default:
      break;
  }
}

/* Title and value of each fact under the preview: the whole file name and
 * absolute dates, the short date and time (S-VIEW-214). */
- (NSArray *)previewFacts
{
  GWItem *item = _previewed;
  if (item == nil) {
    return @[];
  }
  return @[
    @[ GWLocalized(@"Name", @"list column title"), item.name ?: @"" ],
    @[ GWLocalized(@"Kind", @"list column title"), item.kindDescription ?: @"" ],
    @[ GWLocalized(@"Size", @"list column title"), GWSizeText(item.spaceTaken) ],
    @[ GWLocalized(@"Created", @"fact in the preview column"), GWDateText(item.creationDate, NO) ],
    @[
      GWLocalized(@"Modified", @"fact in the preview column"), GWDateText(item.modificationDate, NO)
    ]
  ];
}

- (NSArray *)previewLines
{
  NSMutableArray *lines = [NSMutableArray array];
  for (NSArray *fact in [self previewFacts]) {
    [lines addObject:[NSString stringWithFormat:GWLocalized(@"%@: %@", @"a fact: title and value"),
                                                [fact firstObject], [fact lastObject]]];
  }
  return lines;
}

/* The picture or large icon, then the facts: each title in gray ending
 * at a third of the column, its value after it (S-VIEW-214). */
- (void)drawPreviewInColumn:(NSUInteger)column
{
  GWItem *item = _previewed;
  CGFloat x = column * _columnWidth;
  CGFloat size = 128;
  CGFloat y = NSMaxY([self pictureRect]) + 4;
  if (_previewView == nil) {
    GWDrawImageUpright(GWIconForItem(item, size),
                       NSMakeRect(x + (_columnWidth - size) / 2, 16, size, size), 1.0);
  }
  NSFont *font = [NSFont systemFontOfSize:11];
  NSMutableParagraphStyle *right = [[NSMutableParagraphStyle alloc] init];
  [right setAlignment:NSRightTextAlignment];
  [right setLineBreakMode:NSLineBreakByClipping];
  NSMutableParagraphStyle *left = [[NSMutableParagraphStyle alloc] init];
  [left setLineBreakMode:NSLineBreakByTruncatingTail];
  NSDictionary *titleLook = @{
    NSFontAttributeName : font,
    NSForegroundColorAttributeName : [NSColor grayColor],
    NSParagraphStyleAttributeName : right
  };
  NSDictionary *valueLook = @{
    NSFontAttributeName : font,
    NSForegroundColorAttributeName : [NSColor blackColor],
    NSParagraphStyleAttributeName : left
  };
  CGFloat split = round(_columnWidth / 3);
  for (NSArray *fact in [self previewFacts]) {
    [[[fact firstObject] stringByAppendingString:@":"] drawInRect:NSMakeRect(x, y, split - 4, 15)
                                                   withAttributes:titleLook];
    [[fact lastObject] drawInRect:NSMakeRect(x + split, y, _columnWidth - split - 8, 15)
                   withAttributes:valueLook];
    y += 15;
  }
}

#pragma mark - Pointer and keys

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  [_collection noteActivatingEvent:event];
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
  NSPoint point = [self localPoint:event];
  NSUInteger column = [self columnAtX:point.x];
  if (column == _current) {
    if ([event modifierFlags] & NSControlKeyMask) {
      [NSMenu popUpContextMenu:[self menuForEvent:event] withEvent:event forView:self];
      return;
    }
    _pressPoint = point;
    _pressOnItem = [self itemAtPoint:point] != nil;
    _dragStarted = NO;
    [_collection pressAt:point clickCount:[event clickCount] modifiers:[event modifierFlags]];
    return;
  }
  if (column >= [_listings count] ||
      ![[_listings objectAtIndex:column] isKindOfClass:[NSArray class]]) {
    return;
  }
  NSArray *listing = [_listings objectAtIndex:column];
  NSUInteger row = [self rowAtY:point.y column:column];
  GWItem *item = row != NSNotFound ? [listing objectAtIndex:row] : nil;
  NSString *folder = [_paths objectAtIndex:column];
  /* A click in another column moves the window to that column's folder
   * with the item selected. */
  [_delegate columnLayout:self showFolder:folder selecting:item.name];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint point = [self localPoint:event];
  /* A press on an item drags the selection out, as in the icon and list
   * views (S-CORE-084); elsewhere the press draws a band. */
  if (_pressOnItem) {
    if (!_dragStarted && hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
      _dragStarted = YES;
      [_collection beginDragFromView:self event:event imageAt:_pressPoint];
    }
    return;
  }
  [_collection dragTo:point];
}

- (void)mouseUp:(NSEvent *)event
{
  if (!_dragStarted) {
    [_collection releaseAt:[self localPoint:event]];
  }
  _pressOnItem = NO;
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  /* Generic is what the toolkit leaves of the offer while Command is held. */
  return NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  return [_collection contextMenuAt:[self localPoint:event]];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *characters = [event characters];
  unichar key = [characters length] > 0 ? [characters characterAtIndex:0] : 0;
  if (key == NSLeftArrowFunctionKey && _current > 0) {
    /* Left goes up a column (S-VIEW-216). */
    [_delegate columnLayout:self
                 showFolder:[_paths objectAtIndex:_current - 1]
                  selecting:[_folderPath lastPathComponent]];
    return;
  }
  if (key == NSRightArrowFunctionKey && [[_collection selectedItems] count] > 0) {
    NSArray *selected = [_collection selectedItems];
    GWItem *only = [selected count] == 1 ? [selected firstObject] : nil;
    if (only != nil && GWColumnLooksInto(only)) {
      NSArray *inside = [self itemsOfFolder:only.path];
      [_delegate columnLayout:self showFolder:only.path selecting:[[inside firstObject] name]];
    }
    return;
  }
  if (![_collection handleKeyDown:event]) {
    [super keyDown:event];
  }
}

#pragma mark - Drops

/* The folder a drop at point goes into: a folder row of any column, else
 * the folder the column under the point lists.  The preview column and the
 * empty columns past the last take nothing (S-CORE-090). */
- (NSString *)dropFolderAtPoint:(NSPoint)point item:(GWItem **)item
{
  *item = nil;
  NSUInteger column = [self columnAtX:point.x];
  if (column >= [_listings count] ||
      ![[_listings objectAtIndex:column] isKindOfClass:[NSArray class]]) {
    return nil;
  }
  NSUInteger row = [self rowAtY:point.y column:column];
  GWItem *found = row != NSNotFound ? [[_listings objectAtIndex:column] objectAtIndex:row] : nil;
  if (found.kind == GWItemKindFolder && ![GWOperations isPackage:found.path]) {
    *item = found;
    return found.path;
  }
  return [_paths objectAtIndex:column];
}

- (void)setDropTargetItem:(GWItem *)item
{
  if (item != _dropTarget) {
    _dropTarget = item;
    [self setNeedsDisplay:YES];
  }
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  GWItem *folder = nil;
  NSString *destination = [self dropFolderAtPoint:point item:&folder];
  /* Spring-loading hears every update, also those over no folder of the
   * collection's own column, which end a wait on a folder (T-034). */
  [_collection noteDragOver:info atPoint:point];
  NSDragOperation operation = destination != nil
                                  ? [_collection operationForDrag:info ontoFolder:destination]
                                  : NSDragOperationNone;
  [self setDropTargetItem:operation != NSDragOperationNone ? folder : nil];
  return operation;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [self draggingUpdated:info];
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
  [self setDropTargetItem:nil];
  [_collection dragLeft];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  GWItem *folder = nil;
  NSString *destination = [self dropFolderAtPoint:point item:&folder];
  [self setDropTargetItem:nil];
  return destination != nil && [_collection performDrag:info ontoFolder:destination];
}

@end
