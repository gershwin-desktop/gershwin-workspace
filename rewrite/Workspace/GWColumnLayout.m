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

/* One column: a folder's rows in the view's order, or the preview of a
 * file.  The rows are an array that is in order, and that is all that is
 * kept of them: a row's place is its index times the row height, its item
 * is found at that index, and the row of an item by halving the rows
 * (S-VIEW-430).  Nothing is made or kept per row. */
@interface GWColumn : NSObject
@property (nonatomic, copy) NSString *path;
/* The folder's model, observed; nil for the window's own folder, whose
 * items the collection holds, and for a preview. */
@property (nonatomic, strong) GWFolderModel *model;
/* The rows, and the array they were put in order from. */
@property (nonatomic, strong) NSArray *rows;
@property (nonatomic, strong) NSArray *source;
@property (nonatomic) NSInteger rowsKey;
@property (nonatomic) BOOL preview;
/* How far the column is scrolled, the item of the row it highlights and
 * its scroller (a preview has none).  Every column scrolls on its own, so
 * the next column starts at its top while the row that opened it sits low
 * in a long column (S-VIEW-202). */
@property (nonatomic) CGFloat offset;
@property (nonatomic, strong) GWItem *mark;
@property (nonatomic, strong) NSScroller *scroller;
@end

@implementation GWColumn
@end

@interface GWColumnLayout () <GWFolderModelObserver>
@end

@implementation GWColumnLayout {
  NSMutableArray *_columns; /* GWColumn, left to right */
  /* The folder row a drag is over (S-CORE-090). */
  GWItem *_dropTarget;
  /* The selection the columns were built for (S-VIEW-206). */
  NSArray *_shownSelection;
  GWItem *_previewed;
  /* The compact content picture of the previewed item, if it has one (S-LOOK-202). */
  NSView *_previewView;
  NSUInteger _current; /* index of the collection's column */
  /* The looks of a row's name, made once per text size. */
  NSDictionary *_plainLook, *_strongLook;
  CGFloat _lookSize;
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
    _columns = [NSMutableArray array];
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

- (GWColumn *)columnAtIndex:(NSUInteger)index
{
  return index < [_columns count] ? [_columns objectAtIndex:index] : nil;
}

/* The rows of a listing column, nil for a preview or no column. */
- (NSArray *)rowsOfColumn:(NSUInteger)index
{
  return [self columnAtIndex:index].rows;
}

/* Puts the rows of column in the view's order from items.  A folder whose
 * model keeps that order already shows the model's own array: nothing is
 * sorted and nothing copied.  Items the column was put in order from
 * before are not sorted again. */
- (void)column:(GWColumn *)column takeItems:(NSArray *)items ofModel:(GWFolderModel *)model
{
  items = items ?: @[];
  if (column.source == items && column.rowsKey == _sortKey && column.rows != nil) {
    return;
  }
  BOOL ordered = model != nil && model.items == items && model.sortKey == (GWSortKey)_sortKey &&
                 model.ascending;
  /* The first screen of a listing still being read is the start of the
   * order by name (S-CORE-141): in another order the rows wait for the
   * whole folder, and are made from it when it comes. */
  BOOL held = !ordered && [GWFolderModel itemsArePartial:items];
  column.rows = ordered ? items : (held ? @[] : GWSortedItems(items, (GWSortKey)_sortKey, YES));
  column.source = held ? nil : items;
  column.rowsKey = _sortKey;
}

/* The model whose order the collection's items are in, if it says. */
- (GWFolderModel *)collectionModel
{
  return [_collection respondsToSelector:@selector(itemsModel)] ? [_collection itemsModel] : nil;
}

/* A column for folder, the one shown before when there is one: it keeps
 * its scroll, its rows and its model. */
- (GWColumn *)listingColumnFor:(NSString *)folder current:(BOOL)current among:(NSArray *)old
{
  GWColumn *column = nil;
  for (GWColumn *candidate in old) {
    if (!candidate.preview && [candidate.path isEqualToString:folder]) {
      column = candidate;
      break;
    }
  }
  if (column == nil) {
    column = [[GWColumn alloc] init];
    column.path = folder;
  }
  if (current) {
    /* The window observes its own folder and tells the layout. */
    [column.model removeObserver:self];
    column.model = nil;
    [self column:column takeItems:_collection.items ofModel:[self collectionModel]];
    return column;
  }
  if (column.model == nil) {
    /* Read off the main thread: a big or slow folder fills its column
     * when it has answered (S-CORE-047). */
    column.model = [GWFolderModel modelShownForPath:folder];
    [column.model addObserver:self];
    column.source = nil;
  }
  [self column:column takeItems:column.model.items ofModel:column.model];
  return column;
}

/* Columns that went stop being observed. */
- (void)retireColumns:(NSArray *)old
{
  for (GWColumn *column in old) {
    if ([_columns indexOfObjectIdenticalTo:column] == NSNotFound) {
      [column.model removeObserver:self];
      column.model = nil;
      [column.scroller removeFromSuperview];
      /* Whoever still refers to the column, it holds no item. */
      column.rows = nil;
      column.source = nil;
      column.mark = nil;
    }
  }
}

- (NSUInteger)indexOfColumnWithModel:(GWFolderModel *)model
{
  for (NSUInteger c = 0; c < [_columns count]; c++) {
    if ([self columnAtIndex:c].model == model) {
      return c;
    }
  }
  return NSNotFound;
}

/* What changed in the folder of a column is applied to its rows: rows that
 * are the model's own follow it as they are; rows in another order take
 * the new items at their places and lose the ones that went, and only a
 * changed item, whose keys may have moved it, sorts them again. */
- (void)applyChange:(GWFolderChange *)change
              items:(NSArray *)items
            ofModel:(GWFolderModel *)model
           toColumn:(NSUInteger)index
{
  GWColumn *column = [self columnAtIndex:index];
  NSArray *before = column.rows;
  GWSortKey key = (GWSortKey)_sortKey;
  BOOL ordered = model != nil && model.items == items && model.sortKey == key && model.ascending;
  NSArray *rows = !ordered && column.source == change.previousItems && column.rowsKey == _sortKey
                      ? GWSortedItemsAfterChange(before, change, key, YES)
                      : nil;
  if (rows != nil) {
    column.rows = rows;
    column.source = items ?: @[];
  }
  else {
    [self column:column takeItems:items ofModel:model];
  }
  if (index != _current && [before count] > 0) {
    /* The highlighted row is the same entry, which may be another object
     * now; it is not scrolled to again. */
    column.mark = [self markOfColumn:index];
  }
  [self setOffset:column.offset ofColumn:index];
  if ([before count] == 0 && [column.rows count] > 0) {
    /* A folder that has answered now: its highlighted row comes into view. */
    column.mark = nil;
    [self placeMarkOfColumn:index];
    [self requestDecoration];
  }
  [self setNeedsDisplayInRect:[self rectOfColumn:index]];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  NSUInteger index = [self indexOfColumnWithModel:model];
  if (index != NSNotFound) {
    [self applyChange:change items:model.items ofModel:model toColumn:index];
  }
}

/* The window's folder changed as change says; nil for any other change of
 * the collection's items. */
- (void)itemsDidChange:(GWFolderChange *)change
{
  if (_current >= [_columns count] || ![[self columnAtIndex:_current].path isEqual:_folderPath]) {
    [self reloadItems];
    return;
  }
  [self applyChange:change
              items:_collection.items
            ofModel:[self collectionModel]
           toColumn:_current];
  /* What went may have been selected: the columns after follow. */
  [self refreshSelection];
}

/* A column's folder that went is gone from its parent too, which the next
 * reload shows; its own folder's window closes on its own. */
- (void)folderModelDidVanish:(GWFolderModel *)model
{
  NSUInteger index = [self indexOfColumnWithModel:model];
  if (index == NSNotFound) {
    return;
  }
  GWColumn *column = [self columnAtIndex:index];
  [model removeObserver:self];
  column.model = nil;
  column.path = @"";
  [self reloadItems];
}

- (void)releaseColumns
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  NSArray *old = [_columns copy];
  [_columns removeAllObjects];
  [self retireColumns:old];
  _shownSelection = nil;
  _previewed = nil;
  _dropTarget = nil;
  _current = 0;
  [self placePreviewView];
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  for (GWColumn *column in _columns) {
    [column.model removeObserver:self];
  }
}

- (void)extensionBadgesDidChange:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
}

/* Each item says itself when it is read (below); nothing is left to do
 * for the batch. */
- (void)decorationDidLoad
{
}

/* The one row is drawn again, where it is in sight. */
- (void)decorationDidLoadForItem:(GWItem *)item
{
  NSRect row = NSIntersectionRect([self rectOfPart:GWItemPartWhole forItem:item], [self bounds]);
  if (!NSIsEmptyRect(row)) {
    [self setNeedsDisplayInRect:row];
  }
}

/* The rows in sight and a screen of them each way are read ahead; rows
 * further off are read when they come near (S-CORE-027). */
- (void)requestDecoration
{
  CGFloat height = NSHeight([self bounds]), rowHeight = [self rowHeight];
  NSMutableArray *wanted = [NSMutableArray array];
  for (GWColumn *column in _columns) {
    NSArray *rows = column.rows;
    if ([rows count] == 0) {
      continue;
    }
    NSInteger first = (NSInteger)floor((column.offset - height) / rowHeight);
    NSInteger last = (NSInteger)floor((column.offset + 2 * height) / rowHeight);
    first = MAX(0, first);
    last = MIN((NSInteger)[rows count] - 1, last);
    for (NSInteger row = first; row <= last; row++) {
      GWItem *item = [rows objectAtIndex:(NSUInteger)row];
      if (!item.decorationLoaded) {
        [wanted addObject:item];
      }
    }
  }
  if ([wanted count] > 0) {
    [[GWDecorationQueue sharedQueue] requestItems:wanted forClient:self];
  }
}

/* The folders from the first column's down to the window's. */
- (NSArray *)folderChain
{
  NSString *root = _rootPath ?: _folderPath;
  if (![_folderPath isEqualToString:root] &&
      ![_folderPath hasPrefix:[root stringByAppendingString:@"/"]] &&
      ![root isEqualToString:@"/"]) {
    root = _folderPath;
  }
  _rootPath = [root copy];
  NSMutableArray *chain = [NSMutableArray array];
  for (NSString *p = _folderPath; p != nil;) {
    [chain insertObject:p atIndex:0];
    if ([p isEqualToString:root] || [p isEqualToString:@"/"]) {
      break;
    }
    p = [p stringByDeletingLastPathComponent];
  }
  return chain;
}

/* The column after the window's folder: what the one selected item holds,
 * or its preview (S-VIEW-201); nil for none.  Several selected get none. */
- (GWColumn *)columnAfterSelection:(NSArray *)selected among:(NSArray *)old
{
  _previewed = nil;
  if ([selected count] != 1) {
    return nil;
  }
  GWItem *only = [selected firstObject];
  if (GWColumnLooksInto(only)) {
    return [self listingColumnFor:only.path current:NO among:old];
  }
  if (!_showsPreviewColumn) {
    return nil;
  }
  GWColumn *column = [[GWColumn alloc] init];
  column.path = only.path;
  column.preview = YES;
  _previewed = only;
  return column;
}

- (void)reloadItems
{
  NSArray *old = [_columns copy];
  NSArray *oldPaths = [old valueForKey:@"path"];
  NSArray *chain = [self folderChain];
  [_columns removeAllObjects];
  for (NSString *p in chain) {
    [_columns addObject:[self listingColumnFor:p
                                       current:[p isEqualToString:_folderPath]
                                         among:old]];
  }
  _current = [_columns count] - 1;
  NSArray *selected = [_collection selectedItems];
  _shownSelection = [selected copy];
  GWColumn *after = [self columnAfterSelection:selected among:old];
  if (after != nil) {
    [_columns addObject:after];
  }
  [self retireColumns:old];
  [self columnsDidChangeFrom:oldPaths redrawing:YES];
}

/* The view's size, the scrollers and the highlighted rows after the
 * columns were put together; all of the view is drawn again when asked,
 * else the caller says what. */
- (void)columnsDidChangeFrom:(NSArray *)oldPaths redrawing:(BOOL)redraw
{
  [self placePreviewView];
  /* The view is as tall as the room; the columns scroll inside it. */
  CGFloat width = [_columns count] * _columnWidth;
  NSSize visible = GWRoomForDocument(self, 0, width, 0);
  [self setFrameSize:NSMakeSize(GWDocumentExtent(width, visible.width), visible.height)];
  for (NSUInteger c = 0; c < [_columns count]; c++) {
    [self placeMarkOfColumn:c];
  }
  [self placeScrollers];
  [self requestDecoration];
  if (redraw) {
    [self setNeedsDisplay:YES];
  }
  /* The deepest column is scrolled into view whole (S-VIEW-202) when the
   * columns change, not when a file comes or goes in one of them: that
   * would take the view away from where the user scrolled it. */
  if ([[_columns valueForKey:@"path"] isEqualToArray:oldPaths]) {
    return;
  }
  NSRect last = NSMakeRect(([_columns count] - 1) * _columnWidth, NSMinY([self visibleRect]),
                           _columnWidth, 1);
  [self scrollRectToVisible:last];
}

/* The row of item in a column, NSNotFound when it is not there: found by
 * halving the rows, which are in order.  An item object from elsewhere
 * that names the same entry is found too. */
- (NSUInteger)rowOfItem:(GWItem *)item inColumn:(NSUInteger)index
{
  NSArray *rows = [self rowsOfColumn:index];
  if (item == nil || [rows count] == 0) {
    return NSNotFound;
  }
  return GWIndexOfItemInSortedItems(rows, item, (GWSortKey)_sortKey, YES);
}

/* The item of the row a column highlights: the first selected one in the
 * collection's column, else the folder the next column shows. */
- (GWItem *)markOfColumn:(NSUInteger)index
{
  GWColumn *column = [self columnAtIndex:index];
  NSArray *rows = column.rows;
  if ([rows count] == 0) {
    return nil;
  }
  if (index == _current) {
    NSArray *selected = _shownSelection;
    if ([selected count] == 0) {
      return nil;
    }
    if (rows == column.source || [selected count] == 1) {
      /* The selection is in the order of the rows. */
      return [selected firstObject];
    }
    if ([selected count] == [rows count]) {
      return [rows firstObject];
    }
    NSUInteger first = NSNotFound;
    for (GWItem *item in selected) {
      first = MIN(first, [self rowOfItem:item inColumn:index]);
    }
    return first != NSNotFound ? [rows objectAtIndex:first] : nil;
  }
  GWColumn *next = [self columnAtIndex:index + 1];
  if (next == nil) {
    return nil;
  }
  if (next.preview) {
    return _previewed;
  }
  return [column.model itemNamed:[next.path lastPathComponent]];
}

/* A column that shows a folder it showed before keeps its scroll, unless
 * its highlighted row changed: then that row is scrolled into view, as
 * little as needed (S-VIEW-204).  A new column starts at its top. */
- (void)placeMarkOfColumn:(NSUInteger)index
{
  GWColumn *column = [self columnAtIndex:index];
  if (column.preview) {
    return;
  }
  GWItem *mark = [self markOfColumn:index];
  BOOL moved =
      mark != nil && (column.mark == nil ||
                      (mark != column.mark && ![mark.name isEqualToString:column.mark.name]));
  column.mark = mark;
  if (moved) {
    NSUInteger row = [self rowOfItem:mark inColumn:index];
    if (row != NSNotFound) {
      [self showRow:row ofColumn:index];
    }
  }
}

- (CGFloat)offsetOfColumn:(NSUInteger)column
{
  return [self columnAtIndex:column].offset;
}

/* Everything a column could scroll: its rows below the view's height. */
- (CGFloat)scrollRangeOfColumn:(NSUInteger)column
{
  return MAX(0, [[self rowsOfColumn:column] count] * [self rowHeight] - NSHeight([self bounds]));
}

- (NSRect)rectOfColumn:(NSUInteger)column
{
  return NSMakeRect(column * _columnWidth, 0, _columnWidth, NSHeight([self bounds]));
}

- (void)setOffset:(CGFloat)offset ofColumn:(NSUInteger)index
{
  GWColumn *column = [self columnAtIndex:index];
  if (column == nil) {
    return;
  }
  offset = round(MAX(0, MIN(offset, [self scrollRangeOfColumn:index])));
  BOOL moved = offset != column.offset;
  column.offset = offset;
  [self updateScrollerOfColumn:index];
  if (moved) {
    [self requestDecoration];
    [self setNeedsDisplayInRect:[self rectOfColumn:index]];
  }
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
  for (NSUInteger c = 0; c < [_columns count]; c++) {
    GWColumn *column = [self columnAtIndex:c];
    if (column.preview) {
      continue;
    }
    NSRect frame =
        NSMakeRect((c + 1) * _columnWidth - 1 - thickness, 0, thickness, NSHeight([self bounds]));
    if (column.scroller == nil) {
      column.scroller = [[NSScroller alloc] initWithFrame:frame];
      [column.scroller setTarget:self];
      [column.scroller setAction:@selector(scrollerMoved:)];
    }
    if (!NSEqualRects([column.scroller frame], frame)) {
      [column.scroller setFrame:frame];
    }
    if ([column.scroller superview] != self) {
      [self addSubview:column.scroller];
    }
    [self updateScrollerOfColumn:c];
  }
}

- (void)updateScrollerOfColumn:(NSUInteger)index
{
  GWColumn *column = [self columnAtIndex:index];
  NSScroller *scroller = column.scroller;
  if (scroller == nil) {
    return;
  }
  CGFloat range = [self scrollRangeOfColumn:index];
  CGFloat total = [column.rows count] * [self rowHeight];
  [scroller setEnabled:range > 0];
  [scroller setKnobProportion:range > 0 ? NSHeight([self bounds]) / total : 1];
  [scroller setDoubleValue:range > 0 ? column.offset / range : 0];
}

- (void)scrollerMoved:(NSScroller *)scroller
{
  NSUInteger column = NSNotFound;
  for (NSUInteger c = 0; c < [_columns count]; c++) {
    if ([self columnAtIndex:c].scroller == scroller) {
      column = c;
    }
  }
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
  if (sideways || column >= [_columns count] || [self scrollRangeOfColumn:column] <= 0) {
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
   * selection that differs from the one shown changes the columns
   * (S-VIEW-206); the rest only redraws, as for a change of key window.
   * The columns up to the window's folder stay as they are: nothing of
   * them is read, put in order or measured again for a key. */
  NSArray *selected = [_collection selectedItems];
  if (_current >= [_columns count] || [selected isEqualToArray:_shownSelection]) {
    [self setNeedsDisplay:YES];
    return;
  }
  NSArray *before = _shownSelection;
  _shownSelection = [selected copy];
  NSArray *old = [_columns copy];
  NSArray *oldPaths = [old valueForKey:@"path"];
  /* The window's folder shows the collection's items as they are now;
   * items it was put in order from before are not sorted again. */
  [self column:[self columnAtIndex:_current]
      takeItems:_collection.items
        ofModel:[self collectionModel]];
  [_columns removeObjectsInRange:NSMakeRange(_current + 1, [_columns count] - _current - 1)];
  GWColumn *after = [self columnAfterSelection:selected among:old];
  if (after != nil) {
    [_columns addObject:after];
  }
  [self retireColumns:old];
  [self columnsDidChangeFrom:oldPaths redrawing:NO];
  /* Drawn again: the rows that were and that are selected, and what
   * follows the window's folder. */
  [self redrawRowsOf:before];
  [self redrawRowsOf:selected];
  CGFloat rest = (_current + 1) * _columnWidth;
  [self setNeedsDisplayInRect:NSMakeRect(rest, 0, MAX(0, NSWidth([self bounds]) - rest),
                                         NSHeight([self bounds]))];
}

/* The rows of a few items of the window's folder need drawing; of many,
 * all of its column. */
- (void)redrawRowsOf:(NSArray *)items
{
  if ([items count] > 32) {
    [self setNeedsDisplayInRect:[self rectOfColumn:_current]];
    return;
  }
  for (GWItem *item in items) {
    NSUInteger row = [self rowOfItem:item inColumn:_current];
    if (row != NSNotFound) {
      NSRect rect = NSIntersectionRect([self rectOfRow:row column:_current], [self bounds]);
      if (!NSIsEmptyRect(rect)) {
        [self setNeedsDisplayInRect:rect];
      }
    }
  }
}

- (NSArray *)columnDescriptions
{
  NSMutableArray *columns = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_columns count]; i++) {
    GWColumn *column = [self columnAtIndex:i];
    [columns addObject:@{
      @"path" : column.path,
      @"preview" : @(column.preview),
      @"scrollOffset" : NSStringFromPoint(NSMakePoint(0, column.offset)),
      @"frame" : [NSValue valueWithRect:[self rectOfColumn:i]]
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
  if (row < 0 || row >= (NSInteger)[[self rowsOfColumn:column] count]) {
    return NSNotFound;
  }
  return (NSUInteger)row;
}

#pragma mark - GWLayoutView

- (NSArray *)displayedItems
{
  return [self rowsOfColumn:_current] ?: @[];
}

- (NSArray *)lastListingItems
{
  for (GWColumn *column in [_columns reverseObjectEnumerator]) {
    if (!column.preview) {
      return column.rows ?: @[];
    }
  }
  return @[];
}

- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  /* The collection's column first, then any other. */
  NSUInteger column = _current;
  NSUInteger row = [self rowOfItem:item inColumn:_current];
  for (NSUInteger c = 0; row == NSNotFound && c < [_columns count]; c++) {
    if (c != _current) {
      row = [self rowOfItem:item inColumn:c];
      column = c;
    }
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
  /* Rows are all one height: the ones a rectangle reaches are counted
   * off, not looked for. */
  NSArray *rows = [self displayedItems];
  NSRect column = NSMakeRect(_current * _columnWidth, NSMinY(rect),
                             _columnWidth - 1 - [NSScroller scrollerWidth], NSHeight(rect));
  if ([rows count] == 0 || !NSIntersectsRect(rect, column)) {
    return @[];
  }
  CGFloat rowHeight = [self rowHeight], offset = [self offsetOfColumn:_current];
  NSInteger first = MAX(0, (NSInteger)floor((NSMinY(rect) + offset) / rowHeight));
  NSInteger last =
      MIN((NSInteger)[rows count] - 1, (NSInteger)ceil((NSMaxY(rect) + offset) / rowHeight) - 1);
  if (last < first) {
    return @[];
  }
  return [rows subarrayWithRange:NSMakeRange((NSUInteger)first, (NSUInteger)(last - first + 1))];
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
  NSUInteger place = [self rowOfItem:item inColumn:_current];
  if (place == NSNotFound) {
    return nil;
  }
  NSInteger row = (NSInteger)place + (direction == GWDirectionDown ? 1 : -1);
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
  [self scrollRectToVisible:[self rectOfRow:row column:column]];
}

- (void)setBandRect:(NSRect)band
{
  _band = band;
  [self setNeedsDisplay:YES];
}

#pragma mark - Drawing

/* The looks of a name: plain, and on a selected row of the window with the
 * key.  Made once per text size, not per row drawn. */
- (NSDictionary *)lookOfStrongRow:(BOOL)strong
{
  if (_plainLook == nil || _lookSize != _textSize) {
    NSFont *font = [NSFont systemFontOfSize:_textSize];
    _lookSize = _textSize;
    _plainLook = @{ NSFontAttributeName : font };
    _strongLook =
        @{ NSFontAttributeName : font, NSForegroundColorAttributeName : GWSelectionTextColor(YES) };
  }
  return strong ? _strongLook : _plainLook;
}

/* Whether the row of item ends in a triangle.  Asked of an item that was
 * read; one that was not is taken by its name and kind, which the listing
 * told, so drawing reads nothing (S-CORE-027). */
static BOOL GWColumnRowLooksInto(GWItem *item)
{
  if (item.decorationLoaded) {
    return GWColumnLooksInto(item);
  }
  return item.kind == GWItemKindFolder && ![[item.name pathExtension] isEqualToString:@"app"];
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor whiteColor] set];
  NSRectFill(dirty);
  CGFloat iconSpace = [self iconSpace];
  BOOL active = [[self window] isKeyWindow];
  for (NSUInteger c = 0; c < [_columns count]; c++) {
    CGFloat x = c * _columnWidth;
    if (x > NSMaxX(dirty) || x + _columnWidth < NSMinX(dirty)) {
      continue;
    }
    [[NSColor lightGrayColor] set];
    NSRectFill(NSMakeRect(x + _columnWidth - 1, NSMinY(dirty), 1, NSHeight(dirty)));
    GWColumn *column = [self columnAtIndex:c];
    if (column.preview) {
      [self drawPreviewInColumn:c];
      continue;
    }
    NSArray *listing = column.rows;
    /* Earlier columns highlight the folder the next column shows. */
    GWItem *next = c < _current ? column.mark : nil;
    /* Rows are all one height, so only those the dirty rect reaches are
     * looked at, not all of a big folder. */
    CGFloat rowHeight = [self rowHeight], offset = column.offset;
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
      BOOL chosen = c == _current ? [_collection isSelected:item] : item == next;
      BOOL highlighted = target || chosen;
      BOOL strong = target || (active && c == _current);
      NSDictionary *attributes = [self lookOfStrongRow:highlighted && strong];
      if (highlighted) {
        [GWSelectionColor(strong) set];
        NSRectFill(r);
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
      if (GWColumnRowLooksInto(item)) {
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
  return NSMakeRect(([_columns count] - 1) * _columnWidth, 8, _columnWidth - 1, _columnWidth - 16);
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
  NSArray *listing = [self rowsOfColumn:column];
  if (listing == nil) {
    return;
  }
  NSUInteger row = [self rowAtY:point.y column:column];
  GWItem *item = row != NSNotFound ? [listing objectAtIndex:row] : nil;
  NSString *folder = [self columnAtIndex:column].path;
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
                 showFolder:[self columnAtIndex:_current - 1].path
                  selecting:[_folderPath lastPathComponent]];
    return;
  }
  if (key == NSRightArrowFunctionKey && [_shownSelection count] > 0) {
    GWItem *only = [_shownSelection count] == 1 ? [_shownSelection firstObject] : nil;
    if (only != nil && GWColumnLooksInto(only)) {
      /* The folder's rows are in the column after this one. */
      GWColumn *inside = [self columnAtIndex:_current + 1];
      NSArray *rows = [inside.path isEqualToString:only.path] ? inside.rows : nil;
      [_delegate columnLayout:self showFolder:only.path selecting:[[rows firstObject] name]];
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
  NSArray *rows = [self rowsOfColumn:column];
  if (rows == nil) {
    return nil;
  }
  NSUInteger row = [self rowAtY:point.y column:column];
  GWItem *found = row != NSNotFound ? [rows objectAtIndex:row] : nil;
  if (found.kind == GWItemKindFolder && ![GWOperations isPackage:found.path]) {
    *item = found;
    return found.path;
  }
  return [self columnAtIndex:column].path;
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
