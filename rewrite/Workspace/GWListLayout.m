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
/* More columns than the table below has. */
enum { MaxColumns = 16 };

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
- (void)forgetRecords;
- (void)updateWindow;
- (void)layOutSoon;
- (void)sizeToRows;
- (NSUInteger)rowOfItem:(GWItem *)item;
- (NSRect)rectOfRow:(NSUInteger)row;
- (NSRange)rowsInRect:(NSRect)rect;
- (NSFont *)rowFont;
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

/* The plain characters, space to tilde, and what the toolkit's text layout
 * gives each of them in one font (S-VIEW-128). */
enum { PlainFirst = 0x20, PlainCount = 95, PlainRun = 16, PlainLongest = 256 };

enum { LigatureCount = 5 };

typedef struct {
  BOOL usable;
  NSGlyph glyphs[PlainCount];
  NSSize advances[PlainCount];
  /* The ligatures the toolkit's glyph generator makes where the font has
   * them, in the order it tries them: ffl, ffi, ff, fi, fl. */
  BOOL hasLigature[LigatureCount];
  NSGlyph ligatureGlyphs[LigatureCount];
  NSSize ligatureAdvances[LigatureCount];
  NSPoint first;   /* where the layout puts the first glyph in its line */
  CGFloat lineTop; /* where it puts the line in a cell */
  CGFloat lineHeight;
} GWPlainText;

BOOL GWListDrawsPlainText = YES;

/* The glyphs of text and their advances as the toolkit's layout makes them
 * of plain text, and the width they add up to; the number of glyphs, or -1
 * when text is not plain.  glyphs and advances have room for PlainLongest. */
static NSInteger PlainGlyphs(const GWPlainText *plain, NSString *text, NSGlyph *glyphs,
                             NSSize *advances, CGFloat *width)
{
  NSUInteger length = [text length];
  if (!plain->usable || length > PlainLongest) {
    return -1;
  }
  unichar characters[PlainLongest];
  [text getCharacters:characters range:NSMakeRange(0, length)];
  NSInteger count = 0;
  *width = 0;
  for (NSUInteger i = 0; i < length; i++) {
    unichar character = characters[i];
    if (character < PlainFirst || character >= PlainFirst + PlainCount) {
      return -1;
    }
    NSInteger ligature = -1;
    if (character == 'f' && i + 1 < length) {
      unichar next = characters[i + 1], third = i + 2 < length ? characters[i + 2] : 0;
      if (next == 'f' && third == 'l' && plain->hasLigature[0]) {
        ligature = 0;
      }
      else if (next == 'f' && third == 'i' && plain->hasLigature[1]) {
        ligature = 1;
      }
      else if (next == 'f' && plain->hasLigature[2]) {
        ligature = 2;
      }
      else if (next == 'i' && plain->hasLigature[3]) {
        ligature = 3;
      }
      else if (next == 'l' && plain->hasLigature[4]) {
        ligature = 4;
      }
    }
    if (ligature >= 0) {
      glyphs[count] = plain->ligatureGlyphs[ligature];
      advances[count] = plain->ligatureAdvances[ligature];
      i += ligature < 2 ? 2 : 1;
    }
    else {
      glyphs[count] = plain->glyphs[character - PlainFirst];
      advances[count] = plain->advances[character - PlainFirst];
    }
    *width += advances[count++].width;
  }
  return count;
}

/* What the list keeps of a row in or near the viewport, so that drawing it
 * again reads and measures nothing (S-VIEW-128).  It holds for one item
 * object in one state of its decoration and one set of column widths; the
 * list drops it when any of those change or the row leaves the margin. */
@interface GWListRow : NSObject {
@public
  GWItem *item;
  NSArray *texts;    /* one per shown column, as drawn */
  CGFloat sizeWidth; /* of the size text, which ends at its cell's right edge */
  BOOL decorated;    /* the item's decoration was read when this was made */
  BOOL expandable;   /* a folder row with a triangle */
  /* The looks the whole row was last asked to be painted with. */
  BOOL selected;
  BOOL dimmed;
  GWLabel label;
}
@end

@implementation GWListRow
@end

NSUInteger GWListRowComparisons = 0;
NSUInteger GWListRecordsMade = 0;
NSUInteger GWListRowsDrawn = 0;
/* (Tests) Rows looked at to find the row of an item that is not a row's
 * own object. */
NSUInteger GWListRowsLookedAt = 0;

/* The sort orders in which an item object never changes its place among
 * the others while it lives: a change to the file makes the model publish
 * a new object.  A label can be set on the same object, and the sizes of
 * folders and the last opened dates are not the item's own. */
static BOOL OrderIsKeptPerItem(NSString *column)
{
  return [@[ @"name", @"kind", @"dateModified", @"dateCreated", @"size" ] containsObject:column];
}

/* The place of item among sorted[0..count): the first row that comes after
 * it in the order of key, looked for from row low on. */
static NSUInteger PlaceOfItem(__unsafe_unretained GWItem *item, __unsafe_unretained id *sorted,
                              NSUInteger low, NSUInteger count, GWSortKey key, BOOL natural)
{
  NSUInteger high = count;
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    GWListRowComparisons++;
    if (GWCompareItems(sorted[middle], item, key, natural) == NSOrderedDescending) {
      high = middle;
    }
    else {
      low = middle + 1;
    }
  }
  return low;
}

/* The rows of items in the order of key when sorted holds the rows of
 * before in that order: the rows that left are taken out and the new ones
 * put in their places, found by a binary search, so a few changes among
 * many rows cost a few comparisons (S-VIEW-128).  Items are told apart as
 * objects: an item that did not change is the same object in both.  nil
 * when so much changed that sorting all rows is less work. */
static NSArray *RowsAfterChange(NSArray *before, NSArray *sorted, NSArray *items, GWSortKey key,
                                BOOL natural)
{
  NSUInteger oldCount = [before count], newCount = [items count];
  if (oldCount == 0 || newCount == 0 || [sorted count] != oldCount) {
    return nil;
  }
  __unsafe_unretained id *old = (__unsafe_unretained id *)malloc(oldCount * sizeof(id));
  __unsafe_unretained id *now = (__unsafe_unretained id *)malloc(newCount * sizeof(id));
  __unsafe_unretained id *rows = (__unsafe_unretained id *)malloc(oldCount * sizeof(id));
  __unsafe_unretained id *merged = (__unsafe_unretained id *)malloc(newCount * sizeof(id));
  /* Where each old item is in old, by its address. */
  NSUInteger slots = 16;
  while (slots < oldCount * 2) {
    slots *= 2;
  }
  uint32_t *table = (uint32_t *)calloc(slots, sizeof(uint32_t));
  unsigned char *kept = (unsigned char *)calloc(oldCount, 1);
  [before getObjects:old range:NSMakeRange(0, oldCount)];
  [items getObjects:now range:NSMakeRange(0, newCount)];
  [sorted getObjects:rows range:NSMakeRange(0, oldCount)];
#define SLOT(pointer) ((NSUInteger)(((uintptr_t)(__bridge void *)(pointer)) >> 4) * 2654435761u)
  for (NSUInteger i = 0; i < oldCount; i++) {
    NSUInteger slot = SLOT(old[i]) & (slots - 1);
    while (table[slot] != 0) {
      slot = (slot + 1) & (slots - 1);
    }
    table[slot] = (uint32_t)(i + 1);
  }
  NSMutableArray *arrived = nil;
  NSUInteger stayed = 0;
  for (NSUInteger i = 0; i < newCount; i++) {
    NSUInteger slot = SLOT(now[i]) & (slots - 1);
    while (table[slot] != 0 && old[table[slot] - 1] != now[i]) {
      slot = (slot + 1) & (slots - 1);
    }
    if (table[slot] != 0) {
      kept[table[slot] - 1] = 1;
      stayed++;
    }
    else {
      if (arrived == nil) {
        arrived = [NSMutableArray array];
      }
      [arrived addObject:now[i]];
    }
  }
  NSArray *result = nil;
  NSUInteger arrivals = [arrived count];
  if (arrivals == 0 && stayed == oldCount) {
    result = sorted;
  }
  else if (arrivals <= 64 || arrivals <= stayed / 8) {
    /* The rows that stay, in their order. */
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < oldCount; i++) {
      NSUInteger slot = SLOT(rows[i]) & (slots - 1);
      while (table[slot] != 0 && old[table[slot] - 1] != rows[i]) {
        slot = (slot + 1) & (slots - 1);
      }
      if (table[slot] != 0 && kept[table[slot] - 1]) {
        rows[count++] = rows[i];
      }
    }
    if (count == stayed) {
      NSUInteger from = 0, to = 0;
      for (GWItem *item in GWSortedItems(arrived, key, natural)) {
        NSUInteger place = PlaceOfItem(item, rows, from, count, key, natural);
        memcpy(merged + to, rows + from, (place - from) * sizeof(id));
        to += place - from;
        merged[to++] = item;
        from = place;
      }
      memcpy(merged + to, rows + from, (count - from) * sizeof(id));
      /* A folder that comes in this order is its own rows. */
      result = memcmp(merged, now, newCount * sizeof(id)) == 0
                   ? items
                   : [NSArray arrayWithObjects:merged count:newCount];
    }
  }
#undef SLOT
  free(old);
  free(now);
  free(rows);
  free(merged);
  free(table);
  free(kept);
  return result;
}

/* Whether items are in the order of key already, as a folder's own order
 * often is. */
static BOOL ItemsAreSorted(NSArray *items, GWSortKey key, BOOL natural)
{
  NSUInteger count = [items count];
  if (count < 2) {
    return YES;
  }
  __unsafe_unretained id *all = (__unsafe_unretained id *)malloc(count * sizeof(id));
  [items getObjects:all range:NSMakeRange(0, count)];
  BOOL sorted = YES;
  for (NSUInteger i = 1; i < count && sorted; i++) {
    GWListRowComparisons++;
    sorted = GWCompareItems(all[i - 1], all[i], key, natural) != NSOrderedDescending;
  }
  free(all);
  return sorted;
}

@implementation GWListLayout {
  /* The rows are the items themselves, in the order shown: a row's place
   * is its index times the row height, and nothing is kept per row but for
   * the ones in or near the viewport (S-VIEW-128). */
  NSArray *_rows;
  NSData *_levels;     /* a byte per row; nil while no folder is expanded */
  NSArray *_rootItems; /* the folder's items the rows were made of */
  NSArray *_rootRows;  /* those in the order of the sort column */
  NSString *_sortedBy; /* the column, direction and folder sizes of that order */
  BOOL _sortedNatural;
  NSDictionary *_sortedSizes;
  BOOL _childrenChanged;  /* an expanded folder's rows are to be made again */
  NSMapTable *_rowOfItem; /* item -> row + 1, made when first asked for */
  /* name -> row, or the rows of that name where several rows bear it: for
   * an item that is another object than the row's, made when first needed. */
  NSMutableDictionary *_rowsOfName;
  NSUInteger _lastRow;    /* the row last asked for: keys walk from it */
  NSArray *_paintedRows;  /* the rows and levels the view was last painted for */
  NSData *_paintedLevels;
  NSString *_paintedLook; /* what else every row's picture depends on */
  BOOL _paintedActive;
  NSRange _window; /* the rows of the viewport and a screen each way */
  NSArray *_windowRows;
  NSMapTable *_records;              /* item -> GWListRow, of rows in the window */
  NSHashTable *_requested;           /* items of the window whose decoration is asked for */
  NSMutableSet *_expanded;           /* paths of expanded folders */
  NSMutableDictionary *_childModels; /* path -> GWFolderModel, observed */
  NSArray *_shownColumns;            /* of names */
  NSFont *_font;                     /* the rows' font, asked for once per reload */
  CGFloat _sizeRoom;                 /* the widest size text shown, with its insets */
  CGFloat _sizeRoomLaidOut;          /* what the columns were last laid out for */
  NSMutableDictionary *_sizeWidths;  /* size text -> its width in _sizeWidthsFont */
  NSFont *_sizeWidthsFont;
  GWPlainText _plain; /* how plain text is drawn in _plainFont */
  NSFont *_plainFont;
  NSFont *_plainGlyphFont;           /* the font the layout draws its glyphs with */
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
    _lastRow = 0;
    _records = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory |
                                                  NSPointerFunctionsObjectPointerPersonality
                                     valueOptions:NSPointerFunctionsStrongMemory];
    _requested = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory |
                                                   NSPointerFunctionsObjectPointerPersonality];
    _expanded = [NSMutableSet set];
    _childModels = [NSMutableDictionary dictionary];
    _sortColumn = @"name";
    _columns = @{};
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
  [self forgetRecords];
  [self setNeedsDisplay:YES];
  /* What could not be asked of the share is asked for now. */
  _windowRows = nil;
  [self updateWindow];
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

/* Makes room in the Size column for the size of item (S-VIEW-108).  Only
 * rows in or near the viewport are asked, once their decoration is read,
 * so no row is measured for a folder that is opened: the column is as wide
 * as the widest size the list has shown needs, and never narrows while the
 * window shows the folder.  Sizes are written in few ways, so their widths
 * are kept by text.  The width of the text. */
- (CGFloat)makeRoomForSizeOf:(GWItem *)item
{
  NSFont *font = [self rowFont];
  if (_sizeWidths == nil || _sizeWidthsFont != font || [_sizeWidths count] > 1000) {
    _sizeWidths = [NSMutableDictionary dictionary];
    _sizeWidthsFont = font;
  }
  NSString *text = [self textOf:@"size" item:item];
  NSNumber *known = [_sizeWidths objectForKey:text];
  if (known == nil) {
    known = @(ceil([self widthOf:text attributes:@{ NSFontAttributeName : font }]));
    [_sizeWidths setObject:known forKey:text];
  }
  _sizeRoom = MAX(_sizeRoom, [known doubleValue] + TextInset + SizeRightInset);
  return [known doubleValue];
}

/* Whether the Size column must be laid out wider than it is. */
- (BOOL)sizeNeedsRoom
{
  return _sizeRoom > _sizeRoomLaidOut && _sizeRoom > [self storedWidthOf:@"size"] &&
         [_shownColumns containsObject:@"size"];
}

- (void)setTextSize:(CGFloat)textSize
{
  _textSize = textSize;
  _font = nil;
}

/* Most of what a list writes is plain text in one font on one line: names,
 * sizes, dates.  The toolkit's string drawing lays every string out anew
 * (it keeps sixteen, a screen of rows has two hundred), which is most of
 * the time a row takes to draw.  So one layout of the plain characters is
 * asked what it gives each: its glyph, its advance, the baseline and the
 * font drawn with.  Plain text that fits its cell is then measured by
 * adding advances and drawn as the layout would draw it, in runs of
 * sixteen glyphs from the same points, with no layout made.  Anything else
 * (other characters, text too long for its cell, a scaled view) goes the
 * toolkit's way.  t_ListVirtual compares the two pixel by pixel. */
- (void)learnPlainText
{
  NSFont *font = [self rowFont];
  if (_plainFont == font) {
    return;
  }
  _plainFont = font;
  _plain.usable = NO;
  unichar sample[PlainCount + 1];
  for (NSUInteger i = 0; i < PlainCount; i++) {
    sample[i] = (unichar)(PlainFirst + i);
  }
  sample[PlainCount] = 'x'; /* so that the last one has a next */
  NSString *text = [NSString stringWithCharacters:sample length:PlainCount + 1];
  NSTextStorage *storage = [[NSTextStorage alloc] initWithString:text
                                                      attributes:@{ NSFontAttributeName : font }];
  NSLayoutManager *layout = [[NSLayoutManager alloc] init];
  [storage addLayoutManager:layout];
  NSTextContainer *container = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(1e6, 1e6)];
  [container setLineFragmentPadding:0];
  [layout addTextContainer:container];
  [layout setUsesScreenFonts:YES];
  NSRange run = NSMakeRange(0, 0), line = NSMakeRange(0, 0);
  if ([layout glyphRangeForTextContainer:container].length != PlainCount + 1) {
    return;
  }
  NSFont *glyphFont = [layout effectiveFontForGlyphAtIndex:0 range:&run];
  NSRect fragment = [layout lineFragmentRectForGlyphAtIndex:0 effectiveRange:&line];
  if (glyphFont == nil || run.length != PlainCount + 1 || line.length != PlainCount + 1) {
    return;
  }
  for (NSUInteger i = 0; i < PlainCount; i++) {
    /* The advance the layout itself asks the font for, to the last bit:
     * the backend puts a glyph on the pixel its point falls in, so a sum
     * that is off by a rounding error can move a letter by a pixel. */
    _plain.glyphs[i] = [layout glyphAtIndex:i];
    _plain.advances[i] = [glyphFont advancementForGlyph:_plain.glyphs[i]];
  }
  _plain.first = [layout locationForGlyphAtIndex:0];
  _plain.lineTop = NSMinY(fragment);
  _plain.lineHeight = NSHeight(fragment);
  NSArray *ligatures = @[ @"fflx", @"ffix", @"ffx", @"fix", @"flx" ];
  for (NSUInteger i = 0; i < LigatureCount; i++) {
    [storage replaceCharactersInRange:NSMakeRange(0, [storage length])
                           withString:[ligatures objectAtIndex:i]];
    /* One glyph for the letters before the x when the font has the ligature. */
    _plain.hasLigature[i] = [layout glyphRangeForTextContainer:container].length == 2;
    if (_plain.hasLigature[i]) {
      _plain.ligatureGlyphs[i] = [layout glyphAtIndex:0];
      _plain.ligatureAdvances[i] = [glyphFont advancementForGlyph:_plain.ligatureGlyphs[i]];
    }
  }
  _plainGlyphFont = glyphFont;
  _plain.usable = YES;
}

/* The width of text when it is plain, as the toolkit's layout measures it;
 * -1 when it is not. */
- (CGFloat)plainWidthOf:(NSString *)text
{
  NSGlyph glyphs[PlainLongest];
  NSSize advances[PlainLongest];
  CGFloat width = 0;
  [self learnPlainText];
  return GWListDrawsPlainText && PlainGlyphs(&_plain, text, glyphs, advances, &width) >= 0 ? width
                                                                                           : -1;
}

- (CGFloat)widthOf:(NSString *)text attributes:(NSDictionary *)attributes
{
  CGFloat width = [self plainWidthOf:text];
  return width >= 0 ? width : [text sizeWithAttributes:attributes].width;
}

/* Draws text in rect as -drawInRect:withAttributes: would; plain says that
 * the view is not scaled, so that plain text may go the short way. */
- (void)drawText:(NSString *)text
          inRect:(NSRect)rect
      attributes:(NSDictionary *)attributes
           plain:(BOOL)plain
{
  NSGlyph glyphs[PlainLongest];
  NSSize advances[PlainLongest];
  CGFloat width = 0;
  if (plain) {
    [self learnPlainText];
  }
  NSInteger count =
      plain && GWListDrawsPlainText ? PlainGlyphs(&_plain, text, glyphs, advances, &width) : -1;
  if (count < 0 || width > NSWidth(rect) || _plain.lineHeight > NSHeight(rect)) {
    [text drawInRect:rect withAttributes:attributes];
    return;
  }
  NSGraphicsContext *context = GSCurrentContext();
  [(NSColor *)[attributes objectForKey:NSForegroundColorAttributeName] set];
  [_plainGlyphFont set];
  /* The layout's own sums in the layout's own order, and sixteen glyphs
   * handed to the context at a time, as the layout hands them. */
  NSPoint point = _plain.first;
  point.x += 0 + NSMinX(rect);
  point.y += _plain.lineTop + NSMinY(rect);
  for (NSInteger start = 0; start < count; start += PlainRun) {
    NSInteger run = MIN((NSInteger)PlainRun, count - start);
    DPSmoveto(context, point.x, point.y);
    GSShowGlyphsWithAdvances(context, glyphs + start, advances + start, (size_t)run);
    DPSnewpath(context);
    for (NSInteger i = 0; i < run; i++) {
      point.x += advances[start + i].width;
    }
  }
}

/* Draws the text of a cell, against the cell's right edge when right is
 * set; width is the text's own, rounded up. */
- (void)drawCellText:(NSString *)text
              inRect:(NSRect)rect
               right:(BOOL)right
               width:(CGFloat)width
          attributes:(NSDictionary *)attributes
               plain:(BOOL)plain
{
  if (right) {
    rect.origin.x = MAX(NSMinX(rect), NSMaxX(rect) - width);
    rect.size.width = MIN(NSWidth(rect), width);
  }
  if (NSWidth(rect) > 0 && NSHeight(rect) > 0) {
    [self drawText:text inRect:rect attributes:attributes plain:plain];
  }
}

- (NSFont *)rowFont
{
  if (_font == nil) {
    _font = [NSFont systemFontOfSize:_textSize];
  }
  return _font;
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
  /* Nor does the other folder need the room this one's sizes took. */
  _sizeRoom = 0;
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
 * (S-VIEW-115).  A row in or near the viewport keeps what was read
 * (GWListRow). */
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
  NSString *path = item.path;
  return CellTextFromFile(path,
                          ^NSString * {
                            return GWBundleVersionAtPath(path);
                          })
             ?: @"--";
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
    return item.listedKindDescription ?: @"";
  }
  if ([column isEqualToString:@"label"]) {
    return LabelName(item.label);
  }
  if ([column isEqualToString:@"comments"] || [column isEqualToString:@"description"]) {
    NSString *path = item.path;
    NSString *comment = CellTextFromFile(path, ^NSString * {
      return [GWItemInfo commentForPath:path] ?: @"";
    });
    if (comment == nil) {
      return @"--";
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
  _childrenChanged = YES;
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
  _childrenChanged = YES;
  [self reloadItems];
}

- (GWItem *)disclosureTargetForKey:(GWDirection)direction onItem:(GWItem *)item plain:(BOOL)plain
{
  NSUInteger found = [self rowOfItem:item];
  if (found == NSNotFound) {
    return nil;
  }
  NSInteger row = (NSInteger)found;
  NSInteger level = [self levelOfRow:found];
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
    return child != nil && [self levelOfRow:(NSUInteger)row + 1] > level ? child : nil;
  }
  if (open) {
    [self toggleFolder:item.path recursive:NO];
    return nil;
  }
  for (NSInteger up = row - 1; level > 0 && up >= 0; up--) {
    if ([self levelOfRow:(NSUInteger)up] < level) {
      return [_rows objectAtIndex:(NSUInteger)up];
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

- (NSInteger)levelOfRow:(NSUInteger)row
{
  return _levels != nil ? ((const unsigned char *)[_levels bytes])[row] : 0;
}

- (NSInteger)levelOfItem:(GWItem *)item
{
  NSUInteger row = _levels != nil ? [self rowOfItem:item] : NSNotFound;
  return row != NSNotFound ? [self levelOfRow:row] : 0;
}

/* The rows of an expanded folder follow its model (Q-A-0254). */
- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  _childrenChanged = YES;
  [self reloadItems];
}

- (void)folderModelDidVanish:(GWFolderModel *)model
{
  [self forgetFolder:model.path];
  [self reloadItems];
}

/* Only the folder rows in the viewport show a size that may be another
 * now; the rows keep their order (S-CORE-024). */
- (void)setFolderSizes:(NSDictionary *)folderSizes
{
  _folderSizes = [folderSizes copy];
  NSRange visible = [self rowsInRect:[self visibleRect]];
  for (NSUInteger row = visible.location; row < NSMaxRange(visible); row++) {
    GWItem *item = [_rows objectAtIndex:row];
    if (item.kind == GWItemKindFolder) {
      [_records removeObjectForKey:item];
      [self setNeedsDisplayInRect:[self rectOfRow:row]];
    }
  }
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
  _sortedBy = nil;
  [self reloadItems];
}

#pragma mark - Rows

/* The rows of items and, below each expanded folder, of what it holds. */
- (void)addRows:(NSArray *)sorted
          level:(NSInteger)level
             to:(NSMutableArray *)rows
         levels:(NSMutableData *)levels
{
  unsigned char depth = (unsigned char)MIN(level, 255);
  for (GWItem *item in sorted) {
    [rows addObject:item];
    [levels appendBytes:&depth length:1];
    if (item.kind == GWItemKindFolder && [_expanded containsObject:item.path] &&
        [self canExpand:item]) {
      /* An expanded folder still being listed shows its rows when it has
       * them all (S-CORE-141). */
      GWFolderModel *model = [self modelOfFolder:item.path];
      [self addRows:[self sorted:(model.partial ? nil : model.items) ?: @[]]
              level:level + 1
                 to:rows
             levels:levels];
    }
  }
}

/* Makes the rows for items, the folder's own in its order.  The order by
 * the sort column is kept from call to call: the same items are not sorted
 * again, a folder that comes in that order is taken as it is, and a few
 * items that came or went are put in or taken out of the rows there are
 * (S-VIEW-128). */
- (void)makeRowsOfItems:(NSArray *)items
{
  items = items ?: @[];
  BOOL natural = NaturalDirection(_sortColumn, [self ascendingOf:_sortColumn]);
  BOOL bySize = [_sortColumn isEqualToString:@"size"] && [_folderSizes count] > 0;
  NSDictionary *sizes = bySize ? _folderSizes : nil;
  BOOL sameOrder =
      [_sortColumn isEqualToString:_sortedBy] && natural == _sortedNatural && sizes == _sortedSizes;
  BOOL kept = OrderIsKeptPerItem(_sortColumn) && !bySize;
  if (items != _rootItems || !sameOrder || !kept) {
    GWSortKey key = (GWSortKey)SortKeyOfColumn(_sortColumn);
    /* A folder's items come in the model's order, and the model says which
     * that is (S-CORE-141): in the order of this column they are their own
     * rows, with no item compared.  The first screen of a listing still
     * being read is the start of the order by name only: in another order
     * the rows wait for the whole folder. */
    BOOL ordered = kept && [GWFolderModel items:items areOrderedByKey:key ascending:natural];
    BOOL held = !ordered && [GWFolderModel itemsArePartial:items];
    NSArray *rows = ordered ? items : nil;
    if (held) {
      rows = @[];
    }
    if (rows == nil && sameOrder && kept) {
      rows = RowsAfterChange(_rootItems, _rootRows, items, key, natural);
    }
    if (rows == nil) {
      rows = kept && ItemsAreSorted(items, key, natural) ? items : [self sorted:items];
    }
    _childrenChanged = _childrenChanged || rows != _rootRows;
    _rootRows = rows;
    /* Rows held back are made when the same items are offered again. */
    _rootItems = held ? nil : items;
    _sortedBy = [_sortColumn copy];
    _sortedNatural = natural;
    _sortedSizes = sizes;
  }
  if ([_expanded count] == 0) {
    [self setRows:_rootRows levels:nil];
  }
  else if (_childrenChanged) {
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableData *levels = [NSMutableData data];
    [self addRows:_rootRows level:0 to:rows levels:levels];
    [self setRows:[rows copy] levels:levels];
  }
  _childrenChanged = NO;
}

- (void)setRows:(NSArray *)rows levels:(NSData *)levels
{
  if (rows != _rows) {
    _rows = rows;
    _rowOfItem = nil;
    _rowsOfName = nil;
  }
  _levels = levels;
}

- (NSArray *)rowsShowingItems:(NSArray *)items
{
  [self makeRowsOfItems:items];
  return _rows;
}

/* The row item is shown in, NSNotFound when in none.  The rows next to the
 * one asked for last are tried first, as the arrow keys walk from row to
 * row; else a table of all rows answers, made when first needed and anew
 * after the rows changed. */
- (NSUInteger)rowOfItem:(GWItem *)item
{
  NSUInteger count = [_rows count];
  if (item == nil || count == 0) {
    return NSNotFound;
  }
  for (NSInteger near = (NSInteger)_lastRow - 1; near <= (NSInteger)_lastRow + 1; near++) {
    if (near >= 0 && near < (NSInteger)count && [_rows objectAtIndex:(NSUInteger)near] == item) {
      return _lastRow = (NSUInteger)near;
    }
  }
  if (_rowOfItem == nil) {
    _rowOfItem = [[NSMapTable alloc]
        initWithKeyOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality
              valueOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsIntegerPersonality
                  capacity:count];
    NSUInteger row = 0;
    for (GWItem *shown in _rows) {
      NSMapInsert(_rowOfItem, (__bridge void *)shown, (void *)(uintptr_t)++row);
    }
  }
  NSUInteger row = (NSUInteger)(uintptr_t)NSMapGet(_rowOfItem, (__bridge void *)item);
  if (row == 0) {
    /* Another object for a file that is shown, as a caller may hold one,
     * or an item that is shown no more: the rows of its name answer, with
     * no walk over all rows per question. */
    if (_rowsOfName == nil) {
      _rowsOfName = [[NSMutableDictionary alloc] initWithCapacity:count];
      NSUInteger at = 0;
      for (GWItem *shown in _rows) {
        NSString *name = shown.name;
        id known = [_rowsOfName objectForKey:name];
        if (known == nil) {
          [_rowsOfName setObject:@(at) forKey:name];
        }
        else if ([known isKindOfClass:[NSMutableArray class]]) {
          [known addObject:@(at)];
        }
        else {
          [_rowsOfName setObject:[NSMutableArray arrayWithObjects:known, @(at), nil] forKey:name];
        }
        at++;
      }
      GWListRowsLookedAt += at;
    }
    id found = [_rowsOfName objectForKey:item.name];
    NSArray *candidates = found == nil                            ? @[]
                          : [found isKindOfClass:[NSArray class]] ? found
                                                                  : @[ found ];
    for (NSNumber *candidate in candidates) {
      GWItem *shown = [_rows objectAtIndex:[candidate unsignedIntegerValue]];
      GWListRowsLookedAt++;
      if ([shown.identity isEqual:item.identity]) {
        return _lastRow = [candidate unsignedIntegerValue];
      }
    }
    return NSNotFound;
  }
  return _lastRow = row - 1;
}

- (NSRect)rectOfRow:(NSUInteger)row
{
  return NSMakeRect(0, row * [self rowHeight], NSWidth([self bounds]), [self rowHeight]);
}

/* The rows a rectangle reaches: all are one height, so it is a division. */
- (NSRange)rowsInRect:(NSRect)rect
{
  CGFloat height = [self rowHeight];
  NSInteger count = (NSInteger)[_rows count];
  if (NSIsEmptyRect(rect) || count == 0) {
    return NSMakeRange(0, 0);
  }
  NSInteger first = MAX(0, (NSInteger)floor(NSMinY(rect) / height));
  NSInteger last = MIN(count - 1, (NSInteger)ceil(NSMaxY(rect) / height) - 1);
  return last < first ? NSMakeRange(0, 0)
                      : NSMakeRange((NSUInteger)first, (NSUInteger)(last - first + 1));
}

#pragma mark - The rows in and near the viewport

- (void)forgetRecords
{
  [_records removeAllObjects];
}

- (NSUInteger)recordCount
{
  return [_records count];
}

/* What a row shows in column: all of it once the item's decoration is
 * read, before that only what the listing gave, the name (S-VIEW-116). */
- (NSString *)shownTextOf:(NSString *)column
                     item:(GWItem *)item
                decorated:(BOOL)decorated
                    width:(CGFloat)width
               attributes:(NSDictionary *)attributes
{
  if ([column isEqualToString:@"name"]) {
    return decorated ? item.displayName : item.name;
  }
  if (!decorated) {
    return @"";
  }
  if (IsDateColumn(column)) {
    /* A narrow date cell drops the time, then shows the numeric date (S-VIEW-119). */
    return GWDateTextFitting([self dateOfColumn:column item:item], _useRelativeDates, width,
                             ^CGFloat(NSString *candidate) {
                               return [self widthOf:candidate attributes:attributes];
                             });
  }
  return [self textOf:column item:item];
}

/* The record of the row of item, made when the row is first drawn and
 * kept while the row is in the window. */
- (GWListRow *)recordOfItem:(GWItem *)item row:(NSUInteger)row widths:(const CGFloat *)widths
{
  GWListRow *record = [_records objectForKey:item];
  if (record != nil) {
    return record;
  }
  NSDictionary *attributes = @{ NSFontAttributeName : [self rowFont] };
  record = [[GWListRow alloc] init];
  record->item = item;
  record->decorated = item.decorationLoaded;
  record->expandable = item.kind == GWItemKindFolder &&
                       !(record->decorated ? item.isPackage : GWNameIsPackage(item.name));
  record->selected = [_collection isSelected:item];
  record->dimmed = item.dimmed;
  record->label = record->decorated ? item.label : GWLabelNone;
  NSMutableArray *texts = [NSMutableArray arrayWithCapacity:[_shownColumns count]];
  NSUInteger index = 0;
  for (NSString *column in _shownColumns) {
    NSString *text = [self shownTextOf:column
                                  item:item
                             decorated:record->decorated
                                 width:widths[index++]
                            attributes:attributes];
    [texts addObject:text ?: @""];
    if (record->decorated && [column isEqualToString:@"size"]) {
      record->sizeWidth = [self makeRoomForSizeOf:item];
    }
  }
  record->texts = texts;
  GWListRecordsMade++;
  if (NSLocationInRange(row, _window) && _windowRows == _rows) {
    [_records setObject:record forKey:item];
  }
  if ([self sizeNeedsRoom]) {
    /* Not while drawing: the columns move once this pass is over. */
    [self layOutSoon];
  }
  return record;
}

/* The rows of the viewport and one screen above and below it. */
- (NSRange)rowsNearViewport
{
  NSRect visible = [self visibleRect];
  NSRange rows = [self rowsInRect:NSInsetRect(visible, 0, -NSHeight(visible))];
  return rows;
}

/* Follows the viewport: the decoration of the rows in and near it is asked
 * for, the viewport's own first, what was asked for rows that left is
 * taken back, and the records of those rows are let go (S-CORE-027,
 * S-VIEW-128).  Nothing here looks at a row outside the window. */
- (void)updateWindow
{
  NSRange window = [self rowsNearViewport];
  if (NSEqualRanges(window, _window) && _windowRows == _rows) {
    return;
  }
  NSRange visible = [self rowsInRect:[self visibleRect]];
  NSMapTable *records =
      [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory |
                                         NSPointerFunctionsObjectPointerPersonality
                            valueOptions:NSPointerFunctionsStrongMemory];
  NSHashTable *wanted =
      [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory |
                                        NSPointerFunctionsObjectPointerPersonality];
  NSMutableArray *ask = [NSMutableArray array];
  NSMutableArray *later = [NSMutableArray array];
  BOOL sizes = [_shownColumns containsObject:@"size"];
  for (NSUInteger row = window.location; row < NSMaxRange(window); row++) {
    GWItem *item = [_rows objectAtIndex:row];
    GWListRow *record = [_records objectForKey:item];
    if (record != nil) {
      [records setObject:record forKey:item];
    }
    if (!item.decorationLoaded) {
      [wanted addObject:item];
      [NSLocationInRange(row, visible) ? ask : later addObject:item];
    }
    else if (sizes && !(_windowRows == _rows && NSLocationInRange(row, _window))) {
      /* A row that comes near with its size known. */
      [self makeRoomForSizeOf:item];
    }
  }
  NSMutableArray *left = [NSMutableArray array];
  for (GWItem *item in _requested) {
    if (![wanted containsObject:item] && !item.decorationLoaded) {
      [left addObject:item];
    }
  }
  _records = records;
  _requested = wanted;
  _window = window;
  _windowRows = _rows;
  [ask addObjectsFromArray:later];
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];
  if ([left count] > 0) {
    [queue cancelItems:left forClient:self];
  }
  /* A share that stopped answering would hold the queue's reader. */
  if ([ask count] > 0 && ![GWStallGuard isStalledAtPath:[[ask firstObject] path]]) {
    [queue requestItems:ask forClient:self];
  }
}

- (void)viewportDidChange:(NSNotification *)note
{
  [self updateWindow];
  if ([self sizeNeedsRoom]) {
    [self layOutSoon];
  }
}

- (void)layOutSoon
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(reloadItems)
                                             object:nil];
  [self performSelector:@selector(reloadItems) withObject:nil afterDelay:0];
}

/* The viewport is the clip view's: its scrolling moves the window. */
- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center removeObserver:self name:NSViewBoundsDidChangeNotification object:nil];
  [center removeObserver:self name:NSViewFrameDidChangeNotification object:nil];
  NSView *clip = [self superview];
  if (clip != nil) {
    [clip setPostsBoundsChangedNotifications:YES];
    [clip setPostsFrameChangedNotifications:YES];
    [center addObserver:self
               selector:@selector(viewportDidChange:)
                   name:NSViewBoundsDidChangeNotification
                 object:clip];
    [center addObserver:self
               selector:@selector(viewportDidChange:)
                   name:NSViewFrameDidChangeNotification
                 object:clip];
  }
}

#pragma mark - GWLayoutView

- (void)extensionBadgesDidChange:(NSNotification *)note
{
  [self setNeedsDisplayInRect:[self visibleRect]];
}

/* The queue tells of every item by itself; nothing is left for the end of
 * a batch. */
- (void)decorationDidLoad
{
}

/* The row of an item whose decoration was read shows all its cells now;
 * only that row is painted again (S-VIEW-116). */
- (void)decorationDidLoadForItem:(GWItem *)item
{
  [_requested removeObject:item];
  for (NSUInteger row = _window.location; row < NSMaxRange(_window) && _windowRows == _rows;
       row++) {
    if ([_rows objectAtIndex:row] == item) {
      [_records removeObjectForKey:item];
      [self setNeedsDisplayInRect:[self rectOfRow:row]];
      if ([_shownColumns containsObject:@"size"]) {
        [self makeRoomForSizeOf:item];
      }
      if ([self sizeNeedsRoom]) {
        [self reloadItems];
      }
      return;
    }
  }
}

/* What every row's picture depends on besides its item: when it differs
 * from the last time, all rows are painted anew. */
- (NSString *)look
{
  NSMutableString *look = [NSMutableString
      stringWithFormat:@"%g %g %d %@ %d %g", _textSize, _iconSize, _useRelativeDates, _sortColumn,
                       [self ascendingOf:_sortColumn], NSWidth([self bounds])];
  for (NSString *column in _shownColumns) {
    [look appendFormat:@" %@ %g", column, [self neededWidthOf:column]];
  }
  return look;
}

/* Whether the record of a row still says how the row looks. */
- (BOOL)recordIsCurrent:(GWListRow *)record
{
  GWItem *item = record->item;
  return record->decorated == item.decorationLoaded && record->dimmed == item.dimmed &&
         record->selected == [_collection isSelected:item] &&
         (!record->decorated || (record->label == item.label &&
                                 [[record->texts firstObject] isEqualToString:item.displayName]));
}

/* Paints again the rows of the viewport that show another item than when
 * the view was last painted, or the same item looking different: a file
 * that came, went or changed costs the rows from it on down, a look that
 * changed its own row (S-VIEW-128). */
- (void)paintChangedRows
{
  CGFloat height = [self rowHeight];
  NSRect visible = [self visibleRect];
  NSInteger first = MAX(0, (NSInteger)floor(NSMinY(visible) / height));
  NSInteger last = (NSInteger)ceil(NSMaxY(visible) / height) - 1;
  NSUInteger count = [_rows count], painted = [_paintedRows count];
  for (NSInteger at = first; at <= last; at++) {
    NSUInteger row = (NSUInteger)at;
    if (row >= count && row >= painted) {
      break;
    }
    GWItem *item = row < count ? [_rows objectAtIndex:row] : nil;
    GWItem *before = row < painted ? [_paintedRows objectAtIndex:row] : nil;
    BOOL same =
        item == before &&
        (item == nil ||
         [self levelOfRow:row] ==
             (_paintedLevels != nil ? ((const unsigned char *)[_paintedLevels bytes])[row] : 0));
    GWListRow *record = item != nil ? [_records objectForKey:item] : nil;
    if (same && record != nil && [self recordIsCurrent:record]) {
      continue;
    }
    if (record != nil) {
      [_records removeObjectForKey:item];
    }
    [self setNeedsDisplayInRect:[self rectOfRow:row]];
  }
}

- (void)reloadItems
{
  _font = nil;
  _shownColumns = [self visibleColumnNames];
  if (![_shownColumns containsObject:_sortColumn]) {
    /* A hidden sort column sorts by name (S-VIEW-110). */
    _sortColumn = @"name";
  }
  [self makeRowsOfItems:_collection.items];
  if (_collection != nil && _collection.layout == self) {
    /* The selection runs in the order of the rows, also when the sort
     * differs from the folder's order (S-CORE-053). */
    NSArray *shown = _rows == _collection.items ? nil : _rows;
    if (shown != _collection.shownItems) {
      _collection.shownItems = shown;
    }
  }
  [self sizeToRows];
  [self updateWindow];
  if ([self sizeNeedsRoom]) {
    /* A row that came near needs a wider Size column. */
    [self sizeToRows];
  }
  NSString *look = [self look];
  if (![look isEqualToString:_paintedLook]) {
    [self forgetRecords];
    [_header setNeedsDisplay:YES];
    [self setNeedsDisplay:YES];
  }
  else {
    [self paintChangedRows];
  }
  _paintedLook = look;
  _paintedRows = _rows;
  _paintedLevels = _levels;
}

/* The view is as tall as its rows and as wide as its columns, or as the
 * scroll view has room. */
- (void)sizeToRows
{
  _sizeRoomLaidOut = _sizeRoom;
  CGFloat height = [_rows count] * [self rowHeight];
  CGFloat width = 0;
  for (NSString *name in _shownColumns) {
    width += [self neededWidthOf:name];
  }
  NSSize room = GWRoomForDocument(self, height, width, HeaderHeight);
  NSSize size =
      NSMakeSize(GWDocumentExtent(width, room.width), GWDocumentExtent(height, room.height));
  if (!NSEqualSizes(size, [self frame].size)) {
    [self setFrameSize:size];
    [_header setFrameSize:NSMakeSize(size.width, HeaderHeight)];
  }
}

/* Only the rows of the viewport whose look changed are painted again: an
 * arrow key costs two rows. */
- (void)refreshSelection
{
  BOOL active = [[self window] isKeyWindow];
  if (active != _paintedActive) {
    /* Every selected row changes its color with the window's key state. */
    _paintedActive = active;
    [self setNeedsDisplayInRect:[self visibleRect]];
  }
  NSRange visible = [self rowsInRect:[self visibleRect]];
  for (NSUInteger row = visible.location; row < NSMaxRange(visible); row++) {
    GWItem *item = [_rows objectAtIndex:row];
    GWListRow *record = [_records objectForKey:item];
    if (record == nil || ![self recordIsCurrent:record]) {
      if (record != nil) {
        [_records removeObjectForKey:item];
      }
      [self setNeedsDisplayInRect:[self rectOfRow:row]];
    }
  }
}

- (NSArray *)displayedItems
{
  return _rows;
}

- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSUInteger row = [self rowOfItem:item];
  if (row == NSNotFound) {
    return NSZeroRect;
  }
  CGFloat y = row * [self rowHeight];
  NSRect icon = NSMakeRect([self iconXOfRow:row], y + floor(([self rowHeight] - _iconSize) / 2),
                           _iconSize, _iconSize);
  if (part == GWItemPartIcon) {
    return icon;
  }
  if (part == GWItemPartLabel) {
    CGFloat nameWidth = [self widthOf:@"name"];
    CGFloat textWidth = [self widthOfText:item.displayName];
    CGFloat x = NSMaxX(icon) + NameTextGap - 2;
    return NSMakeRect(x, y, MIN(ceil(textWidth) + 4, nameWidth - x), [self rowHeight]);
  }
  return [self rectOfRow:row];
}

/* The width of a text in a row (a name); measured once per text and font,
 * as every row's is asked for when the rows are described.  A folder of
 * very many names starts the store again rather than keep them all. */
- (CGFloat)widthOfText:(NSString *)name
{
  NSFont *font = [self rowFont];
  if (_nameWidths == nil || ![font isEqual:_nameWidthsFont] || [_nameWidths count] > 20000) {
    _nameWidths = [NSMutableDictionary dictionary];
    _nameWidthsFont = font;
  }
  NSNumber *width = [_nameWidths objectForKey:name];
  if (width == nil) {
    width = @([self widthOf:name attributes:@{ NSFontAttributeName : font }]);
    [_nameWidths setObject:width forKey:name];
  }
  return [width doubleValue];
}

- (CGFloat)iconXOfRow:(NSUInteger)row
{
  return [self levelOfRow:row] * Indent + NameIconX;
}

/* The triangle of a folder row, in this view's coordinates. */
- (NSRect)triangleRectOfRow:(NSUInteger)row
{
  CGFloat y = row * [self rowHeight];
  CGFloat x = [self levelOfRow:row] * Indent + TriangleX;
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

/* A row is as wide as the view, so the rows a band crosses are those of
 * its height: no row is looked at to find them. */
- (NSArray *)itemsInRect:(NSRect)rect
{
  if (!NSIntersectsRect(rect,
                        NSMakeRect(0, NSMinY(rect), NSWidth([self bounds]), NSHeight(rect)))) {
    return @[];
  }
  return [_rows subarrayWithRange:[self rowsInRect:rect]];
}

- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  if (direction == GWDirectionLeft || direction == GWDirectionRight) {
    return nil;
  }
  if (item == nil) {
    return direction == GWDirectionDown ? [_rows firstObject] : [_rows lastObject];
  }
  NSUInteger found = [self rowOfItem:item];
  if (found == NSNotFound) {
    return nil;
  }
  NSInteger row = (NSInteger)found + (direction == GWDirectionDown ? 1 : -1);
  if (row < 0 || row >= (NSInteger)[_rows count]) {
    return nil;
  }
  return [_rows objectAtIndex:(NSUInteger)row];
}

- (void)scrollItemToVisible:(GWItem *)item
{
  [self scrollRectToVisible:[self rectOfPart:GWItemPartWhole forItem:item]];
}

/* The band is painted over the rows; only where it was and where it is
 * now are painted again. */
- (void)setBandRect:(NSRect)band
{
  NSRect changed = NSUnionRect(_band, band);
  _band = band;
  if (!NSIsEmptyRect(changed)) {
    [self setNeedsDisplayInRect:NSInsetRect(changed, -1, -1)];
  }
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
  NSFont *font = [self rowFont];
  CGFloat rowHeight = [self rowHeight];
  /* Stripes run on below the last item, as in a table (S-VIEW-127). */
  NSArray *stripes = [NSColor controlAlternatingRowBackgroundColors];
  NSInteger first = (NSInteger)floor(NSMinY(dirty) / rowHeight);
  for (NSInteger row = first; row * rowHeight < NSMaxY(dirty); row++) {
    [(NSColor *)[stripes objectAtIndex:(NSUInteger)row % [stripes count]] set];
    NSRectFill(NSMakeRect(NSMinX(dirty), row * rowHeight, NSWidth(dirty), rowHeight));
  }
  /* Where the cells of every row are: worked out once, not per row. */
  NSUInteger columns = MIN([_shownColumns count], (NSUInteger)MaxColumns);
  CGFloat lefts[MaxColumns], rights[MaxColumns], widths[MaxColumns];
  BOOL isName[MaxColumns], isSize[MaxColumns];
  CGFloat nameIndent = NameIconX + _iconSize + NameTextGap;
  for (NSUInteger i = 0; i < columns; i++) {
    NSString *column = [_shownColumns objectAtIndex:i];
    NSRect cell = [self textRectOfColumn:column nameText:nameIndent y:0];
    isName[i] = [column isEqualToString:@"name"];
    isSize[i] = [column isEqualToString:@"size"];
    lefts[i] = NSMinX(cell);
    rights[i] = NSMaxX(cell);
    widths[i] = NSWidth(cell);
  }
  /* The text attributes of the four looks a row can have, made when the
   * first row with that look is drawn. */
  NSDictionary *looks[4] = { nil, nil, nil, nil };
  /* The toolkit lays text out for the screen only in a view that is not
   * scaled; only then is plain text drawn the short way. */
  NSAffineTransformStruct matrix = [GSCurrentCTM(GSCurrentContext()) transformStruct];
  BOOL plain = matrix.m11 == 1.0 && matrix.m12 == 0.0 && matrix.m21 == 0.0 &&
               fabs(matrix.m22) == 1.0 && [[NSGraphicsContext currentContext] isDrawingToScreen];
  CGFloat textTop = floor((rowHeight - [font defaultLineHeightForFont]) / 2);
  /* Rows are all one height, so only those the dirty rect reaches are
   * looked at, not all of a big folder. */
  NSRange rows = [self rowsInRect:dirty];
  if (rows.length > 0 &&
      !(NSLocationInRange(rows.location, _window) &&
        NSLocationInRange(NSMaxRange(rows) - 1, _window) && _windowRows == _rows)) {
    [self updateWindow];
  }
  for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
    GWItem *item = [_rows objectAtIndex:row];
    NSRect whole = [self rectOfRow:row];
    CGFloat indent = [self levelOfRow:row] * Indent;
    GWListRowsDrawn++;
    /* The name's cell is narrower by the row's indent; the dates' widths
     * are what a record depends on. */
    GWListRow *record = [self recordOfItem:item row:row widths:widths];
    BOOL selected = [_collection isSelected:item];
    BOOL dimmed = item.dimmed;
    NSUInteger look = (selected ? 1 : 0) + (dimmed ? 2 : 0);
    if (looks[look] == nil) {
      NSColor *color = selected ? GWSelectionTextColor(active) : [NSColor textColor];
      looks[look] = @{
        NSFontAttributeName : font,
        NSForegroundColorAttributeName : dimmed ? GWDimmedTextColor(color) : color
      };
    }
    if (selected) {
      [GWSelectionColor(active) set];
      NSRectFill(whole);
    }
    NSRect icon = NSMakeRect(indent + NameIconX, NSMinY(whole) + floor((rowHeight - _iconSize) / 2),
                             _iconSize, _iconSize);
    if (record->expandable) {
      [self drawTriangleOpen:[_expanded containsObject:item.path]
                      inRect:[self triangleRectOfRow:row]
                    selected:selected && active];
    }
    GWDrawImageUpright(GWIconForItemInLayout(self, item, _iconSize, YES), icon,
                       dimmed ? GWDimmedFraction : 1.0);
    [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                inIconRect:icon
                                                   flipped:[self isFlipped]];
    CGFloat textY = NSMinY(whole) + textTop;
    for (NSUInteger i = 0; i < columns; i++) {
      CGFloat left = isName[i] ? lefts[i] + indent : lefts[i];
      NSRect cell = NSMakeRect(left, textY, MAX(0, rights[i] - left), rowHeight);
      [self drawCellText:[record->texts objectAtIndex:i]
                  inRect:cell
                   right:isSize[i]
                   width:record->sizeWidth
              attributes:looks[look]
                   plain:plain];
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
    NSString *title = GWLocalizedKey([ColumnRow(column) objectAtIndex:1]);
    [self drawCellText:title
                inRect:text
                 right:[column isEqualToString:@"size"]
                 width:ceil([title sizeWithAttributes:attributes].width)
            attributes:attributes
                 plain:NO];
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
    NSUInteger row = (NSUInteger)floor(point.y / [self rowHeight]);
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
