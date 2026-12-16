/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWListLayout.h"
#import "GWItemCollectionController.h"
#import "GWOperations.h"

static const CGFloat DragThreshold = 3;
static const CGFloat CellPad = 4;
/* Each level of an expanded folder moves the name column's content right
 * by one indent; the triangle sits left of the icon (S-VIEW-124). */
static const CGFloat Indent = 16;
static const CGFloat TriangleWidth = 12;

/* Store name, title, default width, default ascending (S-VIEW-101, S-VIEW-109). */
static NSArray *ColumnTable(void)
{
  static NSArray *table;
  if (table == nil) {
    table = @[
      @[ @"name", @"Name", @240, @YES ], @[ @"dateModified", @"Date Modified", @150, @NO ],
      @[ @"dateCreated", @"Date Created", @150, @NO ], @[ @"size", @"Size", @80, @NO ],
      @[ @"kind", @"Kind", @120, @YES ], @[ @"label", @"Label", @80, @YES ],
      @[ @"version", @"Version", @80, @YES ], @[ @"comments", @"Comments", @200, @YES ],
      @[ @"dateLastOpened", @"Date Last Opened", @150, @NO ],
      /* Search results only: the folder that holds the item (S-SRCH-400). */
      @[ @"where", @"Where", @200, @YES ]
    ];
  }
  return table;
}

static NSArray *ColumnRow(NSString *name)
{
  for (NSArray *row in ColumnTable()) {
    if ([[row objectAtIndex:0] isEqualToString:name]) {
      return row;
    }
  }
  return nil;
}

static NSInteger SortKeyOfColumn(NSString *name)
{
  NSDictionary *keys = @{
    @"name" : @(GWSortByName),
    @"dateModified" : @(GWSortByDateModified),
    @"dateCreated" : @(GWSortByDateCreated),
    @"size" : @(GWSortBySize),
    @"kind" : @(GWSortByKind),
    @"label" : @(GWSortByLabel)
  };
  NSNumber *key = [keys objectForKey:name];
  return key != nil ? [key integerValue] : GWSortByName;
}

/* GWSort takes the key's natural direction (A to Z, newest or largest
 * first); the stored flag is literal, so for dates and size descending is
 * the natural one (S-VIEW-109, E20). */
static BOOL NaturalDirection(NSString *column, BOOL ascending)
{
  if ([@[ @"dateModified", @"dateCreated", @"dateLastOpened", @"size" ] containsObject:column]) {
    return !ascending;
  }
  return ascending;
}

static NSString *LabelName(GWLabel label)
{
  NSArray *names = @[ @"--", @"Gray", @"Green", @"Purple", @"Blue", @"Yellow", @"Red", @"Orange" ];
  return [names objectAtIndex:label & 7];
}

@implementation GWListLayout {
  NSArray *_rows;
  NSArray *_levels;                  /* NSNumber per row */
  NSDictionary *_rowIndex;           /* GWItemIdentity -> NSNumber */
  NSMutableSet *_expanded;           /* paths of expanded folders */
  NSMutableDictionary *_childModels; /* path -> GWFolderModel, observed */
  NSArray *_shownColumns; /* of names */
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
    _textSize = 12;
    _iconSize = 16;
    _rows = @[];
    _levels = @[];
    _rowIndex = @{};
    _expanded = [NSMutableSet set];
    _childModels = [NSMutableDictionary dictionary];
    _sortColumn = @"name";
    _columns = @{};
    [self registerForDraggedTypes:[GWItemCollectionController dropTypes]];
  }
  return self;
}

- (void)dealloc
{
  for (GWFolderModel *model in [_childModels allValues]) {
    [model removeObserver:self];
  }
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

- (NSView *)documentView
{
  return self;
}

- (BOOL)extendsRanges
{
  return YES;
}

#pragma mark - Columns

- (NSDictionary *)settingsOf:(NSString *)name
{
  return [_columns objectForKey:name];
}

- (BOOL)isVisible:(NSString *)name
{
  if ([name isEqualToString:@"name"]) {
    return YES;
  }
  NSDictionary *settings = [self settingsOf:name];
  if (settings != nil) {
    return [[settings objectForKey:@"visible"] boolValue];
  }
  /* Finder's default set (S-VIEW-105). */
  return [@[ @"dateModified", @"size", @"kind" ] containsObject:name];
}

- (CGFloat)widthOf:(NSString *)name
{
  NSNumber *width = [[self settingsOf:name] objectForKey:@"width"];
  return width != nil ? MAX(40, [width doubleValue])
                      : [[ColumnRow(name) objectAtIndex:2] doubleValue];
}

- (BOOL)ascendingOf:(NSString *)name
{
  NSNumber *ascending = [[self settingsOf:name] objectForKey:@"ascending"];
  return ascending != nil ? [ascending boolValue] : [[ColumnRow(name) objectAtIndex:3] boolValue];
}

- (NSArray *)visibleColumnNames
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSArray *row in ColumnTable()) {
    if ([self isVisible:[row objectAtIndex:0]]) {
      [names addObject:[row objectAtIndex:0]];
    }
  }
  /* Name stays first; the others follow their stored index (S-VIEW-102). */
  [names sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    if ([a isEqualToString:@"name"] || [b isEqualToString:@"name"]) {
      return [a isEqualToString:@"name"] ? NSOrderedAscending : NSOrderedDescending;
    }
    NSInteger ia = [[[self settingsOf:a] objectForKey:@"index"] integerValue];
    NSInteger ib = [[[self settingsOf:b] objectForKey:@"index"] integerValue];
    return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
  }];
  return names;
}

- (void)sortByColumn:(NSString *)name
{
  if (ColumnRow(name) == nil) {
    return;
  }
  NSMutableDictionary *columns = [_columns mutableCopy];
  NSMutableDictionary *settings =
      [[self settingsOf:name] mutableCopy] ?: [NSMutableDictionary dictionary];
  /* A further click turns the direction; the first keeps the column's own
   * (S-VIEW-109). */
  BOOL ascending = [self ascendingOf:name];
  if ([_sortColumn isEqualToString:name]) {
    ascending = !ascending;
  }
  [settings setObject:@(ascending) forKey:@"ascending"];
  [columns setObject:settings forKey:name];
  _columns = [columns copy];
  _sortColumn = [name copy];
  [self reloadItems];
  [_delegate listLayoutDidChangeSort:self];
}

#pragma mark - Metrics

- (CGFloat)rowHeight
{
  /* S-VIEW-114. */
  return _iconSize >= 32 ? MAX(39, _textSize + 7) : _textSize + 7;
}

- (CGFloat)headerHeight
{
  return ceil(_textSize + 8);
}

- (CGFloat)xOfColumn:(NSString *)name
{
  CGFloat x = 0;
  for (NSString *shown in _shownColumns) {
    if ([shown isEqualToString:name]) {
      return x;
    }
    x += [self widthOf:shown];
  }
  return x;
}

- (NSString *)textOf:(NSString *)column item:(GWItem *)item
{
  if ([column isEqualToString:@"name"]) {
    return item.displayName;
  }
  if ([column isEqualToString:@"dateModified"]) {
    return GWDateText(item.modificationDate, _useRelativeDates);
  }
  if ([column isEqualToString:@"dateCreated"]) {
    return GWDateText(item.creationDate, _useRelativeDates);
  }
  if ([column isEqualToString:@"size"]) {
    if (item.kind != GWItemKindFolder) {
      return GWSizeText(item.size);
    }
    /* "--" until calculated; packages are sized as one thing (S-VIEW-122). */
    NSNumber *size = [_folderSizes objectForKey:item.path];
    return size != nil ? GWSizeText([size unsignedLongLongValue]) : @"--";
  }
  if ([column isEqualToString:@"dateLastOpened"]) {
    NSDate *date = GWLastOpenedDate(item.path);
    return date != nil ? GWDateText(date, _useRelativeDates) : @"--";
  }
  if ([column isEqualToString:@"kind"]) {
    return item.kindDescription ?: @"";
  }
  if ([column isEqualToString:@"label"]) {
    return LabelName(item.label);
  }
  if ([column isEqualToString:@"where"]) {
    return [[item.path stringByDeletingLastPathComponent] stringByAbbreviatingWithTildeInPath];
  }
  return @"--";
}

- (NSDictionary *)cellsOfItem:(GWItem *)item
{
  NSMutableDictionary *cells = [NSMutableDictionary dictionary];
  for (NSString *column in _shownColumns) {
    [cells setObject:[self textOf:column item:item] forKey:column];
  }
  return cells;
}

#pragma mark - Disclosure

- (BOOL)canExpand:(GWItem *)item
{
  return item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path];
}

- (NSArray *)sorted:(NSArray *)items
{
  BOOL natural = NaturalDirection(_sortColumn, [self ascendingOf:_sortColumn]);
  if ([_sortColumn isEqualToString:@"dateLastOpened"]) {
    return [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
      NSComparisonResult order = [GWLastOpenedDate(b.path) compare:GWLastOpenedDate(a.path)];
      if (order == NSOrderedSame) {
        return GWCompareItems(a, b, GWSortByName, YES);
      }
      return natural ? order : (NSComparisonResult)-order;
    }];
  }
  return GWSortedItemsWithFolderSizes(items, (GWSortKey)SortKeyOfColumn(_sortColumn), natural,
                                      _folderSizes);
}

/* The model of an expanded folder; observed so the rows follow it and
 * read again when something below changes (Q-A-0254). */
- (GWFolderModel *)modelOfFolder:(NSString *)path
{
  GWFolderModel *model = [_childModels objectForKey:path];
  if (model == nil) {
    model = [GWFolderModel modelForPath:path];
    [model addObserver:self];
    [_childModels setObject:model forKey:path];
  }
  return model;
}

- (void)forgetFolder:(NSString *)path
{
  [_expanded removeObject:path];
  [[_childModels objectForKey:path] removeObserver:self];
  [_childModels removeObjectForKey:path];
}

- (void)toggleFolder:(NSString *)path recursive:(BOOL)recursive
{
  if ([_expanded containsObject:path]) {
    NSString *prefix = [path stringByAppendingString:@"/"];
    for (NSString *open in [_expanded allObjects]) {
      if ([open isEqualToString:path] || (recursive && [open hasPrefix:prefix])) {
        [self forgetFolder:open];
      }
    }
  }
  else if (recursive) {
    NSMutableSet *expandable = [NSMutableSet set];
    __weak GWListLayout *weakSelf = self;
    NSArray *folders = GWRecursiveExpansion(
        path,
        ^NSArray *(NSString *folder) {
          NSMutableArray *paths = [NSMutableArray array];
          NSArray *items = [weakSelf sorted:[GWFolderModel modelForPath:folder].items ?: @[]];
          for (GWItem *item in items) {
            [paths addObject:item.path];
            if ([weakSelf canExpand:item]) {
              [expandable addObject:item.path];
            }
          }
          return paths;
        },
        ^BOOL(NSString *candidate) {
          return [expandable containsObject:candidate];
        },
        GWExpansionRowLimit, NULL);
    for (NSString *folder in folders) {
      [_expanded addObject:folder];
      [self modelOfFolder:folder];
    }
  }
  else {
    [_expanded addObject:path];
    [self modelOfFolder:path];
  }
  [self reloadItems];
}

- (void)collapseAll
{
  for (NSString *path in [_expanded allObjects]) {
    [self forgetFolder:path];
  }
}

- (NSInteger)levelOfItem:(GWItem *)item
{
  NSNumber *row = [_rowIndex objectForKey:item.identity];
  return row != nil ? [[_levels objectAtIndex:[row unsignedIntegerValue]] integerValue] : 0;
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  [self reloadItems];
}

- (void)folderModelDidVanish:(GWFolderModel *)model
{
  [self forgetFolder:model.path];
  [self reloadItems];
}

- (void)setFolderSizes:(NSDictionary *)folderSizes
{
  _folderSizes = [folderSizes copy];
  [self setNeedsDisplay:YES];
}

- (void)sortWhenSettled
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(sortWhenSettled)
                                             object:nil];
  if ([NSEvent pressedMouseButtons] != 0) {
    [self performSelector:@selector(sortWhenSettled) withObject:nil afterDelay:0.2];
    return;
  }
  [self reloadItems];
}

#pragma mark - GWLayoutView

- (void)addRows:(NSArray *)items
          level:(NSInteger)level
             to:(NSMutableArray *)rows
         levels:(NSMutableArray *)levels
{
  for (GWItem *item in [self sorted:items]) {
    [rows addObject:item];
    [levels addObject:@(level)];
    if ([_expanded containsObject:item.path] && [self canExpand:item]) {
      [self addRows:[self modelOfFolder:item.path].items ?: @[]
              level:level + 1
                 to:rows
             levels:levels];
    }
  }
}

- (void)reloadItems
{
  _shownColumns = [self visibleColumnNames];
  if (![_shownColumns containsObject:_sortColumn]) {
    /* A hidden sort column sorts by name (S-VIEW-110). */
    _sortColumn = @"name";
  }
  NSMutableArray *rows = [NSMutableArray array];
  NSMutableArray *levels = [NSMutableArray array];
  [self addRows:_collection.items ?: @[] level:0 to:rows levels:levels];
  _rows = rows;
  _levels = levels;
  NSMutableDictionary *index = [NSMutableDictionary dictionaryWithCapacity:[rows count]];
  [rows enumerateObjectsUsingBlock:^(GWItem *item, NSUInteger i, BOOL *stop) {
    [index setObject:@(i) forKey:item.identity];
  }];
  _rowIndex = index;
  if (_collection != nil && _collection.layout == self) {
    _collection.shownItems = [rows count] > [_collection.items count] ? rows : nil;
  }
  NSScrollView *scroll = [self enclosingScrollView];
  NSSize visible = scroll != nil ? [scroll contentSize] : [self frame].size;
  CGFloat width = 0;
  for (NSString *name in _shownColumns) {
    width += [self widthOf:name];
  }
  [self setFrameSize:NSMakeSize(MAX(width, visible.width),
                                MAX([self headerHeight] + [_rows count] * [self rowHeight],
                                    visible.height))];
  [self setNeedsDisplay:YES];
}

- (void)refreshSelection
{
  [self setNeedsDisplay:YES];
}

- (NSArray *)displayedItems
{
  return _rows;
}

- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSNumber *index = [_rowIndex objectForKey:item.identity];
  if (index == nil) {
    return NSZeroRect;
  }
  NSUInteger row = [index unsignedIntegerValue];
  CGFloat y = [self headerHeight] + row * [self rowHeight];
  CGFloat nameWidth = [self widthOf:@"name"];
  NSRect whole = NSMakeRect(0, y, NSWidth([self bounds]), [self rowHeight]);
  NSRect icon = NSMakeRect([self iconXOfRow:row], y + floor(([self rowHeight] - _iconSize) / 2),
                           _iconSize, _iconSize);
  if (part == GWItemPartIcon) {
    return icon;
  }
  if (part == GWItemPartLabel) {
    CGFloat textWidth =
        [item.displayName
            sizeWithAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:_textSize] }]
            .width;
    CGFloat x = NSMaxX(icon) + CellPad;
    return NSMakeRect(x, y, MIN(ceil(textWidth) + 4, nameWidth - x), [self rowHeight]);
  }
  return whole;
}

- (CGFloat)iconXOfRow:(NSUInteger)row
{
  return [[_levels objectAtIndex:row] doubleValue] * Indent + TriangleWidth + CellPad;
}

/* The triangle of a folder row, in this view's coordinates. */
- (NSRect)triangleRectOfRow:(NSUInteger)row
{
  CGFloat y = [self headerHeight] + row * [self rowHeight];
  CGFloat x = [[_levels objectAtIndex:row] doubleValue] * Indent + 2;
  return NSMakeRect(x, y, TriangleWidth, [self rowHeight]);
}

- (GWItem *)itemAtPoint:(NSPoint)point
{
  if (point.y < NSMinY([self visibleRect]) + [self headerHeight]) {
    return nil;
  }
  NSInteger row = (NSInteger)floor((point.y - [self headerHeight]) / [self rowHeight]);
  if (row < 0 || row >= (NSInteger)[_rows count]) {
    return nil;
  }
  return [_rows objectAtIndex:(NSUInteger)row];
}

- (NSArray *)itemsInRect:(NSRect)rect
{
  NSMutableArray *found = [NSMutableArray array];
  for (GWItem *item in _rows) {
    if (NSIntersectsRect(rect, [self rectOfPart:GWItemPartWhole forItem:item])) {
      [found addObject:item];
    }
  }
  return found;
}

- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  if (direction == GWDirectionLeft || direction == GWDirectionRight) {
    return nil;
  }
  if (item == nil) {
    return direction == GWDirectionDown ? [_rows firstObject] : [_rows lastObject];
  }
  NSNumber *index = [_rowIndex objectForKey:item.identity];
  if (index == nil) {
    return nil;
  }
  NSInteger row = [index integerValue] + (direction == GWDirectionDown ? 1 : -1);
  if (row < 0 || row >= (NSInteger)[_rows count]) {
    return nil;
  }
  return [_rows objectAtIndex:(NSUInteger)row];
}

- (void)scrollItemToVisible:(GWItem *)item
{
  NSRect row = [self rectOfPart:GWItemPartWhole forItem:item];
  row.origin.y -= [self headerHeight];
  row.size.height += [self headerHeight];
  [self scrollRectToVisible:row];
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
  BOOL active = [[self window] isKeyWindow];
  NSFont *font = [NSFont systemFontOfSize:_textSize];
  CGFloat rowHeight = [self rowHeight];
  for (GWItem *item in _rows) {
    NSRect whole = [self rectOfPart:GWItemPartWhole forItem:item];
    if (!NSIntersectsRect(whole, dirty)) {
      continue;
    }
    BOOL selected = [_collection isSelected:item];
    NSColor *text = [NSColor textColor];
    if (selected) {
      [(active ? [NSColor selectedTextBackgroundColor] : [NSColor lightGrayColor]) set];
      NSRectFill(whole);
      text = active ? [NSColor selectedTextColor] : [NSColor textColor];
    }
    if (item.cut) {
      text = [text colorWithAlphaComponent:0.4];
    }
    NSDictionary *attributes =
        @{ NSFontAttributeName : font, NSForegroundColorAttributeName : text };
    NSRect icon = [self rectOfPart:GWItemPartIcon forItem:item];
    if ([self canExpand:item]) {
      [self drawTriangleOpen:[_expanded containsObject:item.path]
                      inRect:[self triangleRectOfRow:[[_rowIndex objectForKey:item.identity]
                                                         unsignedIntegerValue]]
                    selected:selected && active];
    }
    [GWIconForItem(item, _iconSize) drawInRect:icon
                                      fromRect:NSZeroRect
                                     operation:NSCompositeSourceOver
                                      fraction:item.cut ? 0.4 : 1.0];
    CGFloat textY = NSMinY(whole) + floor((rowHeight - [font defaultLineHeightForFont]) / 2);
    for (NSString *column in _shownColumns) {
      CGFloat x = [self xOfColumn:column];
      CGFloat width = [self widthOf:column];
      if ([column isEqualToString:@"name"]) {
        CGFloat used = NSMaxX(icon) + CellPad - x;
        x += used - CellPad;
        width -= used - CellPad;
      }
      [[self textOf:column
               item:item] drawInRect:NSMakeRect(x + CellPad, textY, width - 2 * CellPad, rowHeight)
                      withAttributes:attributes];
    }
  }
  [self drawHeader];
  if (!NSIsEmptyRect(_band)) {
    [[NSColor colorWithCalibratedRed:0.3 green:0.5 blue:0.9 alpha:0.2] set];
    NSRectFillUsingOperation(_band, NSCompositeSourceOver);
  }
}

/* A classic filled triangle: pointing right when folded, down when open. */
- (void)drawTriangleOpen:(BOOL)open inRect:(NSRect)rect selected:(BOOL)selected
{
  CGFloat cx = NSMidX(rect), cy = NSMidY(rect);
  NSBezierPath *triangle = [NSBezierPath bezierPath];
  if (open) {
    [triangle moveToPoint:NSMakePoint(cx - 4, cy - 2)];
    [triangle lineToPoint:NSMakePoint(cx + 4, cy - 2)];
    [triangle lineToPoint:NSMakePoint(cx, cy + 3)];
  }
  else {
    [triangle moveToPoint:NSMakePoint(cx - 2, cy - 4)];
    [triangle lineToPoint:NSMakePoint(cx + 3, cy)];
    [triangle lineToPoint:NSMakePoint(cx - 2, cy + 4)];
  }
  [triangle closePath];
  [(selected ? [NSColor selectedTextColor] : [NSColor darkGrayColor]) set];
  [triangle fill];
}

- (void)drawHeader
{
  NSRect visible = [self visibleRect];
  NSRect header =
      NSMakeRect(NSMinX(visible), NSMinY(visible), NSWidth(visible), [self headerHeight]);
  [[NSColor controlColor] set];
  NSRectFill(header);
  [[NSColor darkGrayColor] set];
  NSRectFill(NSMakeRect(NSMinX(header), NSMaxY(header) - 1, NSWidth(header), 1));
  NSDictionary *attributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:_textSize] };
  for (NSString *column in _shownColumns) {
    CGFloat x = [self xOfColumn:column];
    CGFloat width = [self widthOf:column];
    [[ColumnRow(column) objectAtIndex:1] drawAtPoint:NSMakePoint(x + CellPad, NSMinY(header) + 3)
                                      withAttributes:attributes];
    [[NSColor grayColor] set];
    NSRectFill(NSMakeRect(x + width - 1, NSMinY(header) + 2, 1, NSHeight(header) - 4));
    if ([column isEqualToString:_sortColumn]) {
      /* The arrow points up for ascending (S-VIEW-107). */
      CGFloat cx = x + width - 12, cy = NSMidY(header);
      NSBezierPath *arrow = [NSBezierPath bezierPath];
      if ([self ascendingOf:column]) {
        [arrow moveToPoint:NSMakePoint(cx - 4, cy + 2)];
        [arrow lineToPoint:NSMakePoint(cx + 4, cy + 2)];
        [arrow lineToPoint:NSMakePoint(cx, cy - 3)];
      }
      else {
        [arrow moveToPoint:NSMakePoint(cx - 4, cy - 2)];
        [arrow lineToPoint:NSMakePoint(cx + 4, cy - 2)];
        [arrow lineToPoint:NSMakePoint(cx, cy + 3)];
      }
      [arrow closePath];
      [[NSColor darkGrayColor] set];
      [arrow fill];
    }
  }
}

#pragma mark - Pointer

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
}

- (NSString *)columnAtX:(CGFloat)x
{
  for (NSString *column in _shownColumns) {
    CGFloat left = [self xOfColumn:column];
    if (x >= left && x < left + [self widthOf:column]) {
      return column;
    }
  }
  return nil;
}

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
  NSPoint point = [self localPoint:event];
  if ([event modifierFlags] & NSControlKeyMask) {
    [NSMenu popUpContextMenu:[self menuForEvent:event] withEvent:event forView:self];
    return;
  }
  if (point.y < NSMinY([self visibleRect]) + [self headerHeight]) {
    /* The sort happens on click, not on press (S-VIEW-106). */
    NSEvent *up = [[self window] nextEventMatchingMask:NSLeftMouseUpMask];
    NSString *column = [self columnAtX:point.x];
    if (column != nil && [column isEqualToString:[self columnAtX:[self localPoint:up].x]]) {
      [self sortByColumn:column];
    }
    return;
  }
  GWItem *pressed = [self itemAtPoint:point];
  if (pressed != nil && [self canExpand:pressed]) {
    NSUInteger row = [[_rowIndex objectForKey:pressed.identity] unsignedIntegerValue];
    if (NSPointInRect(point, [self triangleRectOfRow:row])) {
      /* A triangle opens or folds; it does not select (S-VIEW-124). */
      [self toggleFolder:pressed.path recursive:([event modifierFlags] & NSAlternateKeyMask) != 0];
      if ([_delegate respondsToSelector:@selector(listLayoutDidChangeRows:)]) {
        [_delegate listLayoutDidChangeRows:self];
      }
      return;
    }
  }
  _pressPoint = point;
  _pressOnItem = pressed != nil;
  _dragStarted = NO;
  [_collection pressAt:point clickCount:[event clickCount] modifiers:[event modifierFlags]];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint point = [self localPoint:event];
  if (_pressOnItem) {
    if (!_dragStarted && hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
      _dragStarted = YES;
      [_collection beginDragFromView:self event:event imageAt:_pressPoint];
    }
    return;
  }
  [_collection dragTo:point];
  [self autoscroll:event];
}

- (void)mouseUp:(NSEvent *)event
{
  if (!_dragStarted) {
    [_collection releaseAt:[self localPoint:event]];
  }
  _pressOnItem = NO;
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  return [_collection contextMenuAt:[self localPoint:event]];
}

- (void)keyDown:(NSEvent *)event
{
  if (![_collection handleKeyDown:event]) {
    [super keyDown:event];
  }
}

#pragma mark - Drag and drop

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  return NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  return [_collection operationForDrag:info
                               atPoint:[self convertPoint:[info draggingLocation] fromView:nil]];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [self draggingUpdated:info];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  return [_collection performDrag:info
                          atPoint:[self convertPoint:[info draggingLocation] fromView:nil]];
}

@end
