/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWListLayout.h"
#import "GWExtensionsManager.h"
#import "GWImageDrawing.h"
#import "GWItemCollectionController.h"
#import "GWLocalization.h"
#import "GWOperations.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWStallGuard.h>

static const CGFloat DragThreshold = 3;
static const CGFloat CellPad = 4;
/* Each level of an expanded folder moves the name column's content right
 * by one indent; the triangle sits left of the icon (S-VIEW-124). */
static const CGFloat Indent = 16;
/* The triangle's target reaches from 4 points in to the icon; the
 * triangle is drawn in its middle. */
static const CGFloat TriangleX = 4;
static const CGFloat TriangleWidth = 20;
/* Cell metrics of S-VIEW-127: the name's icon and text, the inset of the
 * other columns' text and the right inset of the size. */
static const CGFloat NameIconX = 27;
static const CGFloat NameTextGap = 7;
static const CGFloat TextInset = 14;
static const CGFloat SizeRightInset = 13;
static const CGFloat HeaderHeight = 17;
static const CGFloat SortArrowRightInset = 5;
/* The titles sit a point left of their cells' text (Name two), and
 * Size's ends four points earlier. */
static const CGFloat TitleShift = 1;
static const CGFloat NameTitleShift = 2;
static const CGFloat SizeTitleRightInset = 4;

/* Store name, title, default width, default ascending (S-VIEW-101, S-VIEW-109). */
static NSArray *ColumnTable(void)
{
  static NSArray *table;
  if (table == nil) {
    table = @[
      @[ @"name", GWLocalizedNoop(@"Name", @"list column title"), @201, @YES ],
      @[ @"dateModified", GWLocalizedNoop(@"Date Modified", @"list column title"), @126, @NO ],
      @[ @"dateCreated", GWLocalizedNoop(@"Date Created", @"list column title"), @126, @NO ],
      @[ @"size", GWLocalizedNoop(@"Size", @"list column title"), @90, @NO ],
      @[ @"kind", GWLocalizedNoop(@"Kind", @"list column title"), @101, @YES ],
      /* The comment under its own title, blank when none (S-VIEW-101). */
      @[ @"description", GWLocalizedNoop(@"Description", @"list column title"), @100, @YES ],
      @[ @"label", GWLocalizedNoop(@"Label", @"list column title"), @80, @YES ],
      @[ @"version", GWLocalizedNoop(@"Version", @"list column title"), @80, @YES ],
      @[ @"comments", GWLocalizedNoop(@"Comments", @"list column title"), @200, @YES ],
      @[ @"dateLastOpened", GWLocalizedNoop(@"Date Last Opened", @"list column title"), @126, @NO ],
      /* Search results only: the folder that holds the item (S-SRCH-400). */
      @[ @"where", GWLocalizedNoop(@"Where", @"list column title"), @200, @YES ]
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

static BOOL IsDateColumn(NSString *column)
{
  return [@[ @"dateModified", @"dateCreated", @"dateLastOpened" ] containsObject:column];
}

static NSString *LabelName(GWLabel label)
{
  NSArray *names = @[
    @"--", GWLocalizedNoop(@"Gray", @"label color"), GWLocalizedNoop(@"Green", @"label color"),
    GWLocalizedNoop(@"Purple", @"label color"), GWLocalizedNoop(@"Blue", @"label color"),
    GWLocalizedNoop(@"Yellow", @"label color"), GWLocalizedNoop(@"Red", @"label color"),
    GWLocalizedNoop(@"Orange", @"label color")
  ];
  return GWLocalizedKey([names objectAtIndex:label & 7]);
}

@interface GWListLayout ()
- (void)drawHeaderInView:(NSView *)header dirty:(NSRect)dirty;
- (void)headerMouseDown:(NSEvent *)event inView:(NSView *)header;
@end

/* The column titles live in the scroll view's header, so the vertical
 * scroller starts below them as in a table (S-VIEW-127). */
@interface GWListHeaderView : NSView
@property (nonatomic, weak) GWListLayout *list;
@end

@implementation GWListHeaderView

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [_list drawHeaderInView:self dirty:dirty];
}

- (void)mouseDown:(NSEvent *)event
{
  [_list headerMouseDown:event inView:self];
}

@end

/* The square right of the header, above the vertical scroller. */
@interface GWListCornerView : NSView
@end

@implementation GWListCornerView

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [[GSTheme theme] drawTableCornerView:self withClip:dirty];
}

@end

/* Draws text in rect, against its right edge when right is set. */
static void DrawCellText(NSString *text, NSRect rect, BOOL right, NSDictionary *attributes)
{
  if (right) {
    CGFloat width = ceil([text sizeWithAttributes:attributes].width);
    rect.origin.x = MAX(NSMinX(rect), NSMaxX(rect) - width);
    rect.size.width = MIN(NSWidth(rect), width);
  }
  [text drawInRect:rect withAttributes:attributes];
}

@implementation GWListLayout {
  NSArray *_rows;
  NSArray *_levels;                  /* NSNumber per row */
  NSDictionary *_rowIndex;           /* GWItemIdentity -> NSNumber */
  NSMutableSet *_expanded;           /* paths of expanded folders */
  NSMutableDictionary *_childModels; /* path -> GWFolderModel, observed */
  NSArray *_shownColumns;            /* of names */
  /* path -> @[item, comment], read when first shown.  An entry holds for
   * that item only: a change to the file makes the model publish a new
   * item, so a reload keeps what is known of the rows that did not change. */
  NSMutableDictionary *_comments;
  NSMutableDictionary *_versions;    /* path -> version text, read when first shown */
  CGFloat _sizeRoom;                 /* width of the longest size text with its insets */
  NSMutableDictionary *_nameWidths;  /* display name -> its width in _nameWidthsFont */
  NSFont *_nameWidthsFont;
  GWListHeaderView *_header;
  GWListCornerView *_corner;
  NSRect _band;
  NSPoint _pressPoint;
  BOOL _pressOnItem;
  BOOL _dragStarted;
  /* The row a press outside the Name column began on: a drag from it selects
   * rows rather than moving the file. */
  GWItem *_sweepAnchor;
  /* column -> NSNumber ascending: the direction each column was last sorted
   * in by a click while this window shows the folder (S-VIEW-109). */
  NSMutableDictionary *_clickedDirections;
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
    _comments = [NSMutableDictionary dictionary];
    _versions = [NSMutableDictionary dictionary];
    _header = [[GWListHeaderView alloc] initWithFrame:NSMakeRect(0, 0, 0, HeaderHeight)];
    _header.list = self;
    _corner = [[GWListCornerView alloc]
        initWithFrame:NSMakeRect(0, 0, [NSScroller scrollerWidth], HeaderHeight)];
    [self registerForDraggedTypes:[GWItemCollectionController dropTypes]];
    /* An extension's badges come and go with work it does in the
     * background (S-EXT-027). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(extensionBadgesDidChange:)
                                                 name:GWExtensionBadgesDidChangeNotification
                                               object:nil];
    /* Cells a share did not answer for are read again once it does. */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(volumeDidRecover:)
                                                 name:GWStallGuardVolumeDidRecoverNotification
                                               object:nil];
  }
  return self;
}

- (void)volumeDidRecover:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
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

/* NSScrollView puts these in its header and corner for a document that
 * has them. */
- (NSView *)headerView
{
  return _header;
}

- (NSView *)cornerView
{
  return _corner;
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
  /* A column may carry only its direction, after a sort. */
  NSNumber *visible = [[self settingsOf:name] objectForKey:@"visible"];
  if (visible != nil) {
    return [visible boolValue];
  }
  /* The default set (S-VIEW-105). */
  return [@[ @"dateModified", @"size", @"kind", @"description" ] containsObject:name];
}

- (CGFloat)storedWidthOf:(NSString *)name
{
  NSNumber *width = [[self settingsOf:name] objectForKey:@"width"];
  return width != nil ? MAX(40, [width doubleValue])
                      : [[ColumnRow(name) objectAtIndex:2] doubleValue];
}

/* The stored width, but never less than the Size column needs (S-VIEW-108). */
- (CGFloat)neededWidthOf:(NSString *)name
{
  CGFloat width = [self storedWidthOf:name];
  return [name isEqualToString:@"size"] ? MAX(width, _sizeRoom) : width;
}

/* The last column shown takes the room left (S-VIEW-105). */
- (CGFloat)widthOf:(NSString *)name
{
  CGFloat width = [self neededWidthOf:name];
  if ([name isEqualToString:[_shownColumns lastObject]]) {
    width = MAX(width, NSWidth([self bounds]) - [self xOfColumn:name]);
  }
  return width;
}

/* A column with no stored place follows the stored ones in table order. */
- (NSInteger)indexOf:(NSString *)name
{
  NSNumber *index = [[self settingsOf:name] objectForKey:@"index"];
  return index != nil ? [index integerValue]
                      : 1000 + (NSInteger)[ColumnTable() indexOfObject:ColumnRow(name)];
}

- (NSComparisonResult)placeOf:(NSString *)a comparedTo:(NSString *)b
{
  NSInteger ia = [self indexOf:a], ib = [self indexOf:b];
  return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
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
    return [self placeOf:a comparedTo:b];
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
  /* A further click turns the direction.  The first click on a column
   * takes the direction it last had in this window (the folder's own sort
   * column counts as sorted already), else its natural one
   * (newest or largest first, text from A), whatever the folder's store
   * says: a folder shown anew starts every column the natural way, as the
   * old application does (S-VIEW-109). */
  if (_clickedDirections == nil) {
    _clickedDirections = [NSMutableDictionary dictionary];
  }
  /* The column the folder came sorted by counts as sorted in this window. */
  if (_sortColumn != nil && [_clickedDirections objectForKey:_sortColumn] == nil) {
    [_clickedDirections setObject:@([self ascendingOf:_sortColumn]) forKey:_sortColumn];
  }
  BOOL ascending;
  NSNumber *clicked = [_clickedDirections objectForKey:name];
  if ([_sortColumn isEqualToString:name]) {
    ascending = ![self ascendingOf:name];
  }
  else if (clicked != nil) {
    ascending = [clicked boolValue];
  }
  else {
    ascending = [[ColumnRow(name) objectAtIndex:3] boolValue];
  }
  [_clickedDirections setObject:@(ascending) forKey:name];
  [settings setObject:@(ascending) forKey:@"ascending"];
  [columns setObject:settings forKey:name];
  _columns = [columns copy];
  _sortColumn = [name copy];
  [self reloadItems];
  /* The new order is read from its start; the selection stays where it is
   * and is not scrolled to (S-VIEW-109). */
  [self scrollPoint:NSMakePoint(NSMinX([self visibleRect]), 0)];
  [_delegate listLayoutDidChangeSort:self];
}

- (void)forgetSortDirections
{
  _clickedDirections = nil;
}

- (NSDictionary *)effectiveColumns
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSArray *row in ColumnTable()) {
    /* Where belongs to search results only (S-SRCH-400). */
    if (![[row objectAtIndex:0] isEqualToString:@"where"]) {
      [names addObject:[row objectAtIndex:0]];
    }
  }
  [names sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    return [self placeOf:a comparedTo:b];
  }];
  NSMutableDictionary *columns = [_columns mutableCopy];
  [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
    NSMutableDictionary *settings =
        [[self settingsOf:name] mutableCopy] ?: [NSMutableDictionary dictionary];
    [settings setObject:@(i) forKey:@"index"];
    [settings setObject:@([self storedWidthOf:name]) forKey:@"width"];
    [settings setObject:@([self isVisible:name]) forKey:@"visible"];
    [settings setObject:@([self ascendingOf:name]) forKey:@"ascending"];
    [columns setObject:settings forKey:name];
  }];
  return columns;
}

#pragma mark - Metrics

- (CGFloat)rowHeight
{
  /* S-VIEW-114. */
  return _iconSize >= 32 ? MAX(39, _textSize + 7) : _textSize + 7;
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

- (NSDate *)dateOfColumn:(NSString *)column item:(GWItem *)item
{
  if ([column isEqualToString:@"dateModified"]) {
    return item.modificationDate;
  }
  return [column isEqualToString:@"dateCreated"] ? item.creationDate : GWLastOpenedDate(item.path);
}

/* A package's short version string, else its build version, else "--"
 * (S-VIEW-115).  Reading the plist on every draw is too slow, so a row is read once. */
/* What a cell shows that is read from the item's file, through
 * GWStallGuard: drawing must not wait for a share that does not answer.
 * Then nil; the cell shows "--" and is read again once the share answers. */
static NSString *CellTextFromFile(NSString *path, NSString * (^read)(void))
{
  NSString *text = nil;
  if (![GWStallGuard
          performWork:^id {
            return read();
          }
              forPath:path
               result:&text
                 late:nil]) {
    return nil;
  }
  return text;
}

- (NSString *)versionTextOf:(GWItem *)item
{
  NSString *text = [_versions objectForKey:item.path];
  if (text == nil) {
    NSString *path = item.path;
    text = CellTextFromFile(path, ^NSString * {
      return GWBundleVersionAtPath(path) ?: @"--";
    });
    if (text == nil) {
      return @"--";
    }
    [_versions setObject:text forKey:item.path];
  }
  return text;
}

- (NSString *)textOf:(NSString *)column item:(GWItem *)item
{
  if ([column isEqualToString:@"name"]) {
    return item.displayName;
  }
  if (IsDateColumn(column)) {
    return GWDateText([self dateOfColumn:column item:item], _useRelativeDates);
  }
  if ([column isEqualToString:@"size"]) {
    if (item.kind != GWItemKindFolder) {
      return GWSizeText(item.spaceTaken);
    }
    /* "--" until calculated; packages are sized as one thing (S-VIEW-122). */
    NSNumber *size = [_folderSizes objectForKey:item.path];
    return size != nil ? GWSizeText([size unsignedLongLongValue]) : @"--";
  }
  if ([column isEqualToString:@"kind"]) {
    return item.kindDescription ?: @"";
  }
  if ([column isEqualToString:@"label"]) {
    return LabelName(item.label);
  }
  if ([column isEqualToString:@"comments"] || [column isEqualToString:@"description"]) {
    NSArray *known = [_comments objectForKey:item.path];
    NSString *comment = [known firstObject] == item ? [known lastObject] : nil;
    if (comment == nil) {
      NSString *path = item.path;
      comment = CellTextFromFile(path, ^NSString * {
        return [GWItemInfo commentForPath:path] ?: @"";
      });
      if (comment == nil) {
        return @"--";
      }
      [_comments setObject:@[ item, comment ] forKey:item.path];
    }
    /* Comments shows "--" when empty (S-VIEW-115), Description nothing. */
    return [comment length] > 0 || [column isEqualToString:@"description"] ? comment : @"--";
  }
  if ([column isEqualToString:@"version"]) {
    return [self versionTextOf:item];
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
  /* Columns the shared sort does not know: the last opened date, newest
   * first, and a result's folder (S-SRCH-400); ties go by name. */
  BOOL opened = [_sortColumn isEqualToString:@"dateLastOpened"];
  if (opened || [_sortColumn isEqualToString:@"where"]) {
    return [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
      NSComparisonResult order = opened
                                     ? [GWLastOpenedDate(b.path) compare:GWLastOpenedDate(a.path)]
                                     : [[a.path stringByDeletingLastPathComponent]
                                           compare:[b.path stringByDeletingLastPathComponent]
                                           options:NSCaseInsensitiveSearch | NSNumericSearch];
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
    model = [GWFolderModel modelShownForPath:path];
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

- (GWItem *)disclosureTargetForKey:(GWDirection)direction onItem:(GWItem *)item plain:(BOOL)plain
{
  NSNumber *index = item != nil ? [_rowIndex objectForKey:item.identity] : nil;
  if (index == nil) {
    return nil;
  }
  NSInteger row = [index integerValue];
  NSInteger level = [self levelOfItem:item];
  BOOL open = [self canExpand:item] && [_expanded containsObject:item.path];
  if (direction == GWDirectionRight) {
    if (![self canExpand:item]) {
      return nil;
    }
    if (!open) {
      [self toggleFolder:item.path recursive:NO];
      return nil;
    }
    if (!plain) {
      return nil;
    }
    GWItem *child =
        row + 1 < (NSInteger)[_rows count] ? [_rows objectAtIndex:(NSUInteger)row + 1] : nil;
    return child != nil && [self levelOfItem:child] > level ? child : nil;
  }
  if (open) {
    [self toggleFolder:item.path recursive:NO];
    return nil;
  }
  for (NSInteger up = row - 1; level > 0 && up >= 0; up--) {
    GWItem *candidate = [_rows objectAtIndex:(NSUInteger)up];
    if ([self levelOfItem:candidate] < level) {
      return candidate;
    }
  }
  return nil;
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
  [self measureSizeRoom];
  [self setNeedsDisplay:YES];
}

/* The longest size text decides how wide Size must be; measured when the rows or the folder
 * sizes change, not at every draw. */
- (void)measureSizeRoom
{
  CGFloat longest = 0;
  for (GWItem *item in _rows) {
    longest = MAX(longest, [self widthOfText:[self textOf:@"size" item:item]]);
  }
  _sizeRoom = ceil(longest) + TextInset + SizeRightInset;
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

- (NSArray *)rowsShowingItems:(NSArray *)items
{
  NSMutableArray *rows = [NSMutableArray array];
  [self addRows:items ?: @[] level:0 to:rows levels:[NSMutableArray array]];
  return rows;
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
  /* Requests from before the reload are stale; the rows follow in bulk (S-CORE-027, S-VIEW-116). */
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  for (GWItem *item in rows) {
    [[GWDecorationQueue sharedQueue] requestItem:item forClient:self urgent:NO];
  }
  NSMutableDictionary *index = [NSMutableDictionary dictionaryWithCapacity:[rows count]];
  [rows enumerateObjectsUsingBlock:^(GWItem *item, NSUInteger i, BOOL *stop) {
    [index setObject:@(i) forKey:item.identity];
  }];
  _rowIndex = index;
  [self measureSizeRoom];
  NSMutableDictionary *comments = [NSMutableDictionary dictionary];
  for (GWItem *item in rows) {
    NSArray *known = [_comments objectForKey:item.path];
    if ([known firstObject] == item) {
      [comments setObject:known forKey:item.path];
    }
  }
  _comments = comments;
  [_versions removeAllObjects];
  if (_collection != nil && _collection.layout == self) {
    /* The selection runs in the order of the rows, also when the sort
     * differs from the folder's order (S-CORE-053). */
    _collection.shownItems = [rows isEqualToArray:_collection.items] ? nil : rows;
  }
  CGFloat height = [_rows count] * [self rowHeight];
  CGFloat width = 0;
  for (NSString *name in _shownColumns) {
    width += [self neededWidthOf:name];
  }
  NSSize room = GWRoomForDocument(self, height, width, HeaderHeight);
  [self setFrameSize:NSMakeSize(GWDocumentExtent(width, room.width),
                                GWDocumentExtent(height, room.height))];
  [_header setFrameSize:NSMakeSize(NSWidth([self frame]), HeaderHeight)];
  [_header setNeedsDisplay:YES];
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
  CGFloat y = row * [self rowHeight];
  CGFloat nameWidth = [self widthOf:@"name"];
  NSRect whole = NSMakeRect(0, y, NSWidth([self bounds]), [self rowHeight]);
  NSRect icon = NSMakeRect([self iconXOfRow:row], y + floor(([self rowHeight] - _iconSize) / 2),
                           _iconSize, _iconSize);
  if (part == GWItemPartIcon) {
    return icon;
  }
  if (part == GWItemPartLabel) {
    CGFloat textWidth = [self widthOfText:item.displayName];
    CGFloat x = NSMaxX(icon) + NameTextGap - 2;
    return NSMakeRect(x, y, MIN(ceil(textWidth) + 4, nameWidth - x), [self rowHeight]);
  }
  return whole;
}

/* The width of a text in a row (a name, a size); measured once per text
 * and font, as every row's is asked for when the rows are laid out or
 * described.  A folder of very many names starts the store again rather
 * than keep them all. */
- (CGFloat)widthOfText:(NSString *)name
{
  NSFont *font = [NSFont systemFontOfSize:_textSize];
  if (_nameWidths == nil || ![font isEqual:_nameWidthsFont] || [_nameWidths count] > 20000) {
    _nameWidths = [NSMutableDictionary dictionary];
    _nameWidthsFont = font;
  }
  NSNumber *width = [_nameWidths objectForKey:name];
  if (width == nil) {
    width = @([name sizeWithAttributes:@{ NSFontAttributeName : font }].width);
    [_nameWidths setObject:width forKey:name];
  }
  return [width doubleValue];
}

- (CGFloat)iconXOfRow:(NSUInteger)row
{
  return [[_levels objectAtIndex:row] doubleValue] * Indent + NameIconX;
}

/* The triangle of a folder row, in this view's coordinates. */
- (NSRect)triangleRectOfRow:(NSUInteger)row
{
  CGFloat y = row * [self rowHeight];
  CGFloat x = [[_levels objectAtIndex:row] doubleValue] * Indent + TriangleX;
  return NSMakeRect(x, y, TriangleWidth, [self rowHeight]);
}

- (GWItem *)itemAtPoint:(NSPoint)point
{
  NSInteger row = (NSInteger)floor(point.y / [self rowHeight]);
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
  [self scrollRectToVisible:[self rectOfPart:GWItemPartWhole forItem:item]];
}

- (void)setBandRect:(NSRect)band
{
  _band = band;
  [self setNeedsDisplay:YES];
}

#pragma mark - Drawing

/* Where the text of column sits in a row; the name's follows its icon. */
- (NSRect)textRectOfColumn:(NSString *)column nameText:(CGFloat)nameText y:(CGFloat)y
{
  CGFloat x = [self xOfColumn:column];
  CGFloat right = x + [self widthOf:column];
  if ([column isEqualToString:@"name"]) {
    x = nameText;
  }
  else {
    x += TextInset;
    right -= [column isEqualToString:@"size"] ? SizeRightInset : CellPad;
  }
  return NSMakeRect(x, y, MAX(0, right - x), [self rowHeight]);
}

- (void)drawRect:(NSRect)dirty
{
  BOOL active = [[self window] isKeyWindow];
  NSFont *font = [NSFont systemFontOfSize:_textSize];
  CGFloat rowHeight = [self rowHeight];
  /* Stripes run on below the last item, as in a table (S-VIEW-127). */
  NSArray *stripes = [NSColor controlAlternatingRowBackgroundColors];
  NSInteger first = (NSInteger)floor(NSMinY(dirty) / rowHeight);
  for (NSInteger row = first; row * rowHeight < NSMaxY(dirty); row++) {
    [(NSColor *)[stripes objectAtIndex:(NSUInteger)row % [stripes count]] set];
    NSRectFill(NSMakeRect(NSMinX(dirty), row * rowHeight, NSWidth(dirty), rowHeight));
  }
  /* Rows are all one height, so only those the dirty rect reaches are
   * looked at, not all of a big folder. */
  NSInteger last = MIN((NSInteger)[_rows count] - 1, (NSInteger)floor(NSMaxY(dirty) / rowHeight));
  for (NSInteger row = MAX(0, first); row <= last; row++) {
    GWItem *item = [_rows objectAtIndex:(NSUInteger)row];
    NSRect whole = [self rectOfPart:GWItemPartWhole forItem:item];
    if (!NSIntersectsRect(whole, dirty)) {
      continue;
    }
    BOOL selected = [_collection isSelected:item];
    NSColor *text = [NSColor textColor];
    if (selected) {
      [GWSelectionColor(active) set];
      NSRectFill(whole);
      text = GWSelectionTextColor(active);
    }
    if (item.dimmed) {
      text = GWDimmedTextColor(text);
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
    GWDrawImageUpright(GWIconForItemInLayout(self, item, _iconSize, YES), icon,
                       item.dimmed ? GWDimmedFraction : 1.0);
    [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                inIconRect:icon
                                                   flipped:[self isFlipped]];
    CGFloat textY = NSMinY(whole) + floor((rowHeight - [font defaultLineHeightForFont]) / 2);
    for (NSString *column in _shownColumns) {
      NSRect cell = [self textRectOfColumn:column nameText:NSMaxX(icon) + NameTextGap y:textY];
      /* A narrow date cell drops the time, then shows the numeric date (S-VIEW-119). */
      NSString *text =
          IsDateColumn(column)
              ? GWDateTextFitting([self dateOfColumn:column item:item], _useRelativeDates,
                                  NSWidth(cell), ^CGFloat(NSString *candidate) {
                                    return [candidate sizeWithAttributes:attributes].width;
                                  })
              : [self textOf:column item:item];
      DrawCellText(text, cell, [column isEqualToString:@"size"], attributes);
    }
  }
  GWDrawBand(_band);
}

/* A classic filled triangle: pointing right when folded, down when open. */
- (void)drawTriangleOpen:(BOOL)open inRect:(NSRect)rect selected:(BOOL)selected
{
  GWDrawDisclosureTriangle(open, rect,
                           selected && [[self window] isKeyWindow] ? GWSelectionTextColor(YES)
                                                                   : [NSColor darkGrayColor]);
}

/* Theme header cells, the sort column highlighted with its arrow, the
 * titles placed like the cells below them (S-VIEW-107, S-VIEW-127). */
- (void)drawHeaderInView:(NSView *)header dirty:(NSRect)dirty
{
  NSTableHeaderCell *cell = [[NSTableHeaderCell alloc] initTextCell:@""];
  NSDictionary *attributes =
      @{ NSFontAttributeName : [cell font], NSForegroundColorAttributeName : [cell textColor] };
  CGFloat textY = floor((HeaderHeight - 1 - [[cell font] defaultLineHeightForFont]) / 2);
  CGFloat nameText = NameIconX + _iconSize + NameTextGap;
  CGFloat right = 0;
  for (NSString *column in _shownColumns) {
    NSRect frame = NSMakeRect([self xOfColumn:column], 0, [self widthOf:column], HeaderHeight);
    right = NSMaxX(frame);
    if (!NSIntersectsRect(frame, dirty)) {
      continue;
    }
    BOOL sorted = [column isEqualToString:_sortColumn];
    [cell setHighlighted:sorted];
    [cell drawWithFrame:frame inView:header];
    NSRect text = [self textRectOfColumn:column nameText:nameText y:textY];
    text.origin.x -= [column isEqualToString:@"name"] ? NameTitleShift : TitleShift;
    if ([column isEqualToString:@"size"]) {
      text.size.width -= SizeTitleRightInset;
    }
    if (sorted) {
      /* The title stops short of the arrow. */
      text.size.width = MIN(NSWidth(text), NSMaxX(frame) - SortArrowRightInset - 12 - NSMinX(text));
      [self drawSortArrowAscending:[self ascendingOf:column]
                           centerX:NSMaxX(frame) - SortArrowRightInset - 4
                           centerY:floor(HeaderHeight / 2)];
    }
    DrawCellText(GWLocalizedKey([ColumnRow(column) objectAtIndex:1]), text,
                 [column isEqualToString:@"size"], attributes);
  }
  if (right < NSMaxX([header bounds])) {
    [cell setHighlighted:NO];
    [cell drawWithFrame:NSMakeRect(right, 0, NSMaxX([header bounds]) - right, HeaderHeight)
                 inView:header];
  }
}

/* The arrow points up for ascending (S-VIEW-107). */
- (void)drawSortArrowAscending:(BOOL)ascending centerX:(CGFloat)cx centerY:(CGFloat)cy
{
  NSBezierPath *arrow = [NSBezierPath bezierPath];
  if (ascending) {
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

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  [_collection noteActivatingEvent:event];
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
  NSPoint point = [self localPoint:event];
  if ([event modifierFlags] & NSControlKeyMask) {
    [NSMenu popUpContextMenu:[self menuForEvent:event] withEvent:event forView:self];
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
  BOOL plain = ([event modifierFlags] & (NSShiftKeyMask | NSCommandKeyMask)) == 0;
  _sweepAnchor = plain && ![[self columnAtX:point.x] isEqualToString:@"name"] ? pressed : nil;
  [_collection pressAt:point clickCount:[event clickCount] modifiers:[event modifierFlags]];
}

- (void)headerMouseDown:(NSEvent *)event inView:(NSView *)header
{
  /* The sort happens on click, not on press (S-VIEW-106). */
  NSEvent *up = [[self window] nextEventMatchingMask:NSLeftMouseUpMask];
  NSString *column = [self columnAtX:[header convertPoint:[event locationInWindow] fromView:nil].x];
  NSString *released = [self columnAtX:[header convertPoint:[up locationInWindow] fromView:nil].x];
  if (column != nil && [column isEqualToString:released]) {
    [self sortByColumn:column];
  }
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint point = [self localPoint:event];
  if (_sweepAnchor != nil) {
    if (_dragStarted || hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
      _dragStarted = YES;
      CGFloat last = [_rows count] * [self rowHeight] - 1;
      GWItem *over = [self itemAtPoint:NSMakePoint(point.x, MIN(MAX(point.y, 0), last))];
      [_collection sweepFrom:_sweepAnchor to:over];
      [self autoscroll:event];
    }
    return;
  }
  if (_pressOnItem) {
    if (!_dragStarted && hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
      _dragStarted = YES;
      [_collection beginDragFromView:self event:event imageAt:_pressPoint];
    }
    return;
  }
  [_collection dragBandWithEvent:event inView:self];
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
  /* Generic is what the toolkit leaves of the offer while Command is held. */
  return NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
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
