/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWIconLayout.h"
#import "GWAliasCommands.h"
#import "GWAppImageIcons.h"
#import "GWCustomIcons.h"
#import "GWExtensionsManager.h"
#import "GWImageDrawing.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWLabelDot.h"
#import "GWThumbnails.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWFolderModel.h>
#import <GWCore/GWFolderViewState.h>
#import <GWCore/GWItemInfo.h>
#import <GWCore/GWSettings.h>
#import <GWCore/GWStallGuard.h>

static const CGFloat Margin = 8;
static const CGFloat IconTop = 4;
static const CGFloat PlateGap = 3;
/* Wide cells start further in from the left and top edges (S-VIEW-001). */
static const CGFloat WideCellIndent = 16;
static const CGFloat WideCellTop = 8;
static const CGFloat WidePlateGap = 5;
static const CGFloat DragThreshold = 3;

/* A selected name's pill reaches this far past its text on each side. */
static const CGFloat PillPadding = 8;
/* The most an item paints past its icon and its name: the pill of a name and its edge. */
static const CGFloat PaintReach = PillPadding + 1;
/* A name keeps this far inside its cell on each side, so neighbouring names stay apart even
 * with their pills (S-VIEW-025). */
static const CGFloat CellInset = 7;

NSColor *GWSelectionColor(BOOL active)
{
  if (!active) {
    return [NSColor colorWithCalibratedWhite:212.0 / 255 alpha:1];
  }
  NSColor *themed = [[GSTheme theme] colorNamed:@"highlightedTableRowBackgroundColor"
                                          state:GSThemeNormalState];
  return themed ?: [NSColor blackColor];
}

NSColor *GWSelectionTextColor(BOOL active)
{
  return active ? [NSColor whiteColor] : [NSColor textColor];
}

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return GWIconForItemShowingPreview(item, size, YES);
}

/* What -iconForFile: gives an item of the kind, without reading the item:
 * it resolves links and looks into folders, which on a share that stops
 * answering would freeze the application.  Items alike share a picture
 * anyway (GWIconCacheToken). */
static NSImage *TypeIconWithoutFile(GWItem *item)
{
  NSString *extension = [item.path pathExtension];
  if (item.kind == GWItemKindFolder && !GWNameIsPackage(item.path)) {
    return [NSImage imageNamed:@"Folder"] ?: [NSImage imageNamed:@"common_Folder"];
  }
  return [[NSWorkspace sharedWorkspace] iconForFileType:extension];
}

/* The picture that needs no decoration: what the system gives the type. */
static NSImage *TypeIconForItem(GWItem *item, CGFloat size)
{
  static GWBoundedCache *cache;
  if (cache == nil) {
    cache = GWThemedIconCache(1024);
  }
  NSString *token = GWIconCacheToken(item.path, item.kind == GWItemKindFolder);
  /* A program is told by its header, not its name (S-SHELL-116), so it
   * has a key apart from documents with the same extension.  The header
   * is read with the decoration, never while drawing. */
  BOOL program = item.decorationLoaded && item.executableRole == GWExecutableRoleProgram;
  NSString *key = [NSString stringWithFormat:@"%d:%@:%d%@", (int)item.kind, token, (int)size,
                                             program ? @":program" : @""];
  if ([item conformsToProtocol:@protocol(GWItemPicture)]) {
    key = [NSString stringWithFormat:@"picture:%@:%d", item.path, (int)size];
  }
  NSImage *image = [cache objectForKey:key];
  if (image == nil) {
    image = [item conformsToProtocol:@protocol(GWItemPicture)]
                ? [[(id<GWItemPicture>)item itemPicture] copy]
            : program ? [[NSImage imageNamed:@"common_UnknownTool"] copy]
            : [GWStallGuard mayStallAtPath:item.path]
                ? [TypeIconWithoutFile(item) copy]
                : [[[NSWorkspace sharedWorkspace] iconForFile:item.path] copy];
    if (image == nil) {
      return nil;
    }
    [image setSize:NSMakeSize(size, size)];
    [cache setObject:image forKey:key];
  }
  return image;
}

/* Its pixels made four times as large without smoothing, so a 32 pixel
 * icon stays sharp at the sizes the views draw. */
static NSImage *ClassicIcon(GWItem *item, CGFloat size)
{
  static GWBoundedCache *cache;
  if (cache == nil) {
    cache = GWThemedIconCache(256);
  }
  NSString *key = [NSString stringWithFormat:@"%@:%@:%d", item.path,
                                             item.modificationDate, (int)size];
  id image = [cache objectForKey:key];
  if (image == nil) {
    enum { Side = 32, Scale = 4, Large = Side * Scale };
    NSData *pixels = GWClassicIconPixels(item.path);
    if (pixels != nil) {
      NSBitmapImageRep *rep =
          [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                  pixelsWide:Large
                                                  pixelsHigh:Large
                                               bitsPerSample:8
                                             samplesPerPixel:4
                                                    hasAlpha:YES
                                                    isPlanar:NO
                                              colorSpaceName:NSCalibratedRGBColorSpace
                                                 bytesPerRow:Large * 4
                                                bitsPerPixel:32];
      const uint32_t *from = [pixels bytes];
      uint32_t *to = (uint32_t *)[rep bitmapData];
      for (int y = 0; y < Large; y++) {
        for (int x = 0; x < Large; x++) {
          to[y * Large + x] = from[(y / Scale) * Side + x / Scale];
        }
      }
      NSImage *large = [[NSImage alloc] initWithSize:NSMakeSize(Large, Large)];
      [large addRepresentation:rep];
      [large setCacheMode:NSImageCacheNever];
      /* Kept for each item, so it holds pixels, not an X window (S-PLAT-653). */
      image = GWImageByDrawing(NSMakeSize(size, size), ^{
        GWDrawImageUpright(large, NSMakeRect(0, 0, size, size), 1.0);
      });
    }
    else {
      image = [NSNull null];
    }
    [cache setObject:image forKey:key];
  }
  return image == [NSNull null] ? nil : image;
}

static NSImage *BareIconForItem(GWItem *item, CGFloat size, BOOL preview)
{
  /* A picture's own content, once it is ready (S-LOOK-400). */
  NSImage *thumbnail = preview ? GWThumbnailForItem(item, size) : nil;
  if (thumbnail != nil) {
    return thumbnail;
  }
  /* The icon the item was given (S-INSP-209). */
  NSImage *custom = [item conformsToProtocol:@protocol(GWItemPicture)]
                        ? nil
                        : GWCustomIconForItem(item, size);
  if (custom != nil) {
    return custom;
  }
  /* The picture a classic application or document carries. */
  if (![item conformsToProtocol:@protocol(GWItemPicture)] && item.classicRole != GWClassicRoleNone) {
    NSImage *classic = ClassicIcon(item, size);
    if (classic != nil) {
      return classic;
    }
  }
  if ([item.launcherIcon length] > 0) {
    NSImage *own = [[NSImage alloc] initWithContentsOfFile:item.launcherIcon];
    [own setSize:NSMakeSize(size, size)];
    if (own != nil) {
      return own;
    }
  }
  /* (T-035) An AppImage wears its own icon from the store (S-LOOK-411). */
  NSImage *appImage =
      [item conformsToProtocol:@protocol(GWItemPicture)] ? nil : GWAppImageIconForItem(item, size);
  if (appImage != nil) {
    return appImage;
  }
  if (![item conformsToProtocol:@protocol(GWItemPicture)] && item.isAlias) {
    /* Aliases and links wear the arrow (S-ALIAS-206). */
    return GWAliasIconForItem(item, size);
  }
  return TypeIconForItem(item, size);
}

NSImage *GWIconForItemInLayout(id<GWLayoutView> layout, GWItem *item, CGFloat size, BOOL preview)
{
  if (!item.decorationLoaded) {
    [[GWDecorationQueue sharedQueue] requestItem:item forClient:layout urgent:YES];
    return TypeIconForItem(item, size);
  }
  return GWIconForItemShowingPreview(item, size, preview);
}

NSImage *GWIconForItemShowingPreview(GWItem *item, CGFloat size, BOOL preview)
{
  /* The decoration first: the picture depends on it (S-SHELL-116). */
  [item loadDecoration];
  NSImage *bare = BareIconForItem(item, size, preview);
  if (item.label == GWLabelNone || bare == nil) {
    return bare;
  }
  /* The picture with its label dot, made once.  The key holds the label, and the entry the bare
   * picture it was made from, so a picture that changed (a thumbnail arriving) is composed
   * again. */
  static GWBoundedCache *marked;
  if (marked == nil) {
    marked = GWThemedIconCache(1024);
  }
  NSString *key =
      [NSString stringWithFormat:@"%@:%d:%d:%d", item.path, (int)item.label, (int)size, preview];
  NSArray *entry = [marked objectForKey:key];
  if (entry == nil || [entry objectAtIndex:0] != bare) {
    entry = @[ bare, GWImageWithLabel(bare, item.label) ];
    [marked setObject:entry forKey:key];
  }
  return [entry objectAtIndex:1];
}

const CGFloat GWPlateTitleMargin = 3;

NSRect GWPlateTitleRect(NSRect plate)
{
  return NSInsetRect(plate, GWPlateTitleMargin, 0);
}

/* text with its middle given up to an ellipsis until it fits width, so
 * its start and its end still show. */
static NSString *MiddleShortened(NSString *text, NSDictionary *attributes, CGFloat width)
{
  if ([text sizeWithAttributes:attributes].width <= width) {
    return text;
  }
  NSString *ellipsis = [NSString stringWithFormat:@"%C", (unichar)0x2026];
  NSString *shortened = text;
  for (NSUInteger keep = [text length] - 1;
       keep > 0 && [shortened sizeWithAttributes:attributes].width > width; keep--) {
    /* No space stands before the ellipsis. */
    NSString *head = [[text substringToIndex:keep - keep / 2]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    shortened = [NSString stringWithFormat:@"%@%@%@", head, ellipsis,
                                           [text substringFromIndex:[text length] - keep / 2]];
  }
  return shortened;
}

/* A name broken onto at most two lines (S-VIEW-024): after the last space,
 * hyphen or underscore that keeps the first line within width, else as
 * many characters as fit; a second line that is too long loses its middle
 * to an ellipsis, so the end of the name still shows.  With wraps off the
 * name keeps to one line and loses its middle instead (S-PREF-104). */
static NSArray *PlateLines(NSString *name, NSDictionary *attributes, CGFloat width, BOOL wraps,
                           CGFloat *widest)
{
  CGFloat whole = [name sizeWithAttributes:attributes].width;
  if (whole <= width) {
    /* The common case is measured once only. */
    *widest = whole;
    return @[ name ];
  }
  if (!wraps) {
    NSString *line = MiddleShortened(name, attributes, width);
    *widest = [line sizeWithAttributes:attributes].width;
    return @[ line ];
  }
  NSUInteger fit = 1;
  while (fit < [name length] &&
         [[name substringToIndex:fit + 1] sizeWithAttributes:attributes].width <= width) {
    fit++;
  }
  NSUInteger cut = fit;
  NSCharacterSet *breaks = [NSCharacterSet characterSetWithCharactersInString:@" -_"];
  NSRange found = [name rangeOfCharacterFromSet:breaks
                                        options:NSBackwardsSearch
                                          range:NSMakeRange(0, fit)];
  if (found.location != NSNotFound && found.location > 0) {
    cut = found.location + 1;
  }
  NSString *first = [name substringToIndex:cut];
  NSString *rest = MiddleShortened([name substringFromIndex:cut], attributes, width);
  *widest =
      MAX([first sizeWithAttributes:attributes].width, [rest sizeWithAttributes:attributes].width);
  return @[ first, rest ];
}

/* A name plate as measured: its lines and the width of the widest; for a name shortened on
 * one line also the width of the whole name, which it shows while selected (S-VIEW-025). */
@interface GWPlate : NSObject {
@public
  NSArray *_lines;
  CGFloat _width;
  CGFloat _wholeWidth;
}
@end

@implementation GWPlate
@end

/* What the last layout of the shown items was made from, so a resize that changed only
 * the visible size keeps what it need not redo (S-VIEW-370). */
typedef struct {
  const void *items;
  const void *stored;
  CGFloat iconSize, textSize, spacing, plateWidth;
  NSInteger mode;
  BOOL labelOnRight, wideCells, showInfo, snap, arranged, wraps;
} GWLayoutInputs;

/* Everything a reload reads except the visible size. */
static BOOL SameInputs(const GWLayoutInputs *a, const GWLayoutInputs *b)
{
  return a->items == b->items && a->stored == b->stored && a->iconSize == b->iconSize &&
         a->textSize == b->textSize && a->spacing == b->spacing && a->plateWidth == b->plateWidth &&
         a->mode == b->mode && a->labelOnRight == b->labelOnRight && a->wideCells == b->wideCells &&
         a->showInfo == b->showInfo && a->snap == b->snap && a->arranged == b->arranged &&
         a->wraps == b->wraps;
}

typedef struct {
  NSRect icon, label, whole;
} GWItemGeometry;

/* How an item must meet what is asked for: its icon or plate holds the point, its icon or
 * plate meets the rect, or the whole of both meets the rect. */
typedef NS_ENUM(NSInteger, GWMeeting) { GWMeetingPoint, GWMeetingParts, GWMeetingWhole };

/* An item's index, by the height of its centre. */
typedef struct {
  CGFloat top;
  NSUInteger index;
} GWRowEntry;

static int CompareRows(const void *a, const void *b)
{
  const GWRowEntry *x = a, *y = b;
  if (x->top != y->top) {
    return x->top < y->top ? -1 : 1;
  }
  return x->index < y->index ? -1 : (x->index > y->index ? 1 : 0);
}

static int CompareIndexes(const void *a, const void *b)
{
  NSUInteger x = *(const NSUInteger *)a, y = *(const NSUInteger *)b;
  return x < y ? -1 : (x > y ? 1 : 0);
}

/* What the view keeps of an item near the viewport, by the item itself (S-VIEW-422): what
 * was last painted of it, so that a change repaints the items it touched and no others,
 * and its info line.  The records of items far from the viewport are let go. */
@interface GWIconRecord : NSObject {
@public
  /* The rectangle the item was painted in and what it looked like then. */
  NSRect _painted;
  NSUInteger _look;
  BOOL _isPainted;
  /* The pass over the viewport that last met the item. */
  NSUInteger _pass;
  /* The info line: asked of a worker thread once, nil until it answers and
   * for an item that has none (S-VIEW-008). */
  NSString *_info;
  BOOL _infoAsked;
}
@end

@implementation GWIconRecord
@end

/* One line of a name laid out for drawing, kept while the item is near the viewport: the
 * toolkit keeps the layout of the last few strings it drew only, and a window of icons
 * draws more names than that, so each redraw would lay every one out again (S-VIEW-423). */
@interface GWTextLine : NSObject {
@public
  NSTextStorage *_storage;
  NSLayoutManager *_manager;
  NSTextContainer *_container;
  NSRect _used;
  NSSize _room;
  NSUInteger _ink;
  BOOL _screenFonts;
  /* The width of the text alone, measured when a pill is first drawn behind it. */
  CGFloat _textWidth;
}
@end

@implementation GWTextLine
@end

/* How many of each the view keeps before it lets go of those away from the viewport. */
static const NSUInteger PlateLimit = 8192;
static const NSUInteger LineLimit = 1024;
/* Single lookups of an item's index walk the items; this many in one layout and an index
 * is built, which a drag or a rename of many items then uses. */
static const NSUInteger WalkedLookups = 8;

@implementation GWIconLayout {
  GWIconGrid *_grid;
  NSArray *_items;
  /* The items stand on the grid's cells in their order: the place of the item at an index is
   * arithmetic, and nothing is kept or measured for an item until it comes near the viewport,
   * so a folder of any size is laid out at once (S-VIEW-421). */
  BOOL _virtual;
  /* Else the place of each item of _items, as shown; plain points, so a resize step of a big
   * folder makes no object per item. */
  NSPoint *_placePoints;
  /* Whether each place is one the user chose rather than a grid cell: only those may lie
   * past the right edge and widen the view (S-VIEW-342). */
  BOOL *_freePlaces;
  NSUInteger _placeCount;
  /* Those items by the height of their centre (S-VIEW-371). */
  GWRowEntry *_rows;
  NSUInteger _rowCount;
  /* Item -> index, built once enough single lookups walked the items. */
  NSMapTable *_indexes;
  NSUInteger _lookups;
  /* The items in reading order and their indexes in that order, until the next layout. */
  NSArray *_reading;
  NSUInteger *_readingOrder;
  /* Shown name -> GWPlate, measured once (S-VIEW-026): measuring text is
   * the dearest part of showing a name, and every hit test and redraw asks
   * for the plate again.  Only the names near the viewport are ever measured. */
  NSMutableDictionary *_plates;
  /* Item -> GWIconRecord, for the items near the viewport. */
  NSMapTable *_records;
  NSUInteger _pass;
  /* The items the decoration queue was asked for and has not delivered. */
  NSHashTable *_requested;
  /* What the last look at the viewport found, so the same viewport asks nothing again. */
  NSRange _nearSlots;
  const void *_nearItems;
  BOOL _nearVirtual;
  /* Removed from the view that showed it; it has no viewport until it is shown again. */
  BOOL _setAside;
  BOOL _wasHeld; /* some view held it once */
  /* Line of text -> GWTextLine, the ink a line is drawn in -> its attributes; the second
   * table of lines holds the shadows of light names. */
  NSMutableDictionary *_lines[2];
  NSMutableDictionary *_inks;
  CGFloat _platesTextSize;
  CGFloat _platesWidth;
  BOOL _platesWrap;
  BOOL _wrapsSetting;
  BOOL _wrapsKnown;
  NSDictionary *_textAttributes;
  NSMutableDictionary *_expected; /* name -> NSValue */
  NSMutableSet *_promoted;        /* names whose stored place came from _expected */
  /* The room the items are laid out in, and the room the view was offered: in a scroll
   * view that hides its scrollers, the room with no scroller shown (S-VIEW-382). */
  NSSize _visible;
  NSSize _offered;
  /* Set while the view sets its own frame: the scroll view then shows or hides its
   * scrollers, and the layout checks the outcome itself afterwards. */
  BOOL _settingFrame;
  /* The inputs of the last reload, so a resize that changed only the visible size
   * keeps what it need not redo (S-VIEW-370). */
  GWLayoutInputs _reloaded;
  BOOL _hasReloaded;
  /* The inputs name arrays by address, so these keep them alive: a freed array's address
   * may be taken by a different one. */
  NSArray *_reloadedItems;
  NSDictionary *_reloadedStored;
  /* Counted for the tests: relayouts, plates measured, rectangles examined, items asked of
   * the decoration queue, items painted, lines of text laid out. */
  NSUInteger _reloadCount;
  NSUInteger _measureCount;
  NSUInteger _testCount;
  NSUInteger _requestCount;
  NSUInteger _paintCount;
  NSUInteger _lineCount;
  NSRect _band;
  NSPoint _pressPoint;
  BOOL _pressOnItem;
  BOOL _dragStarted;
  NSPoint _dragOrigin;
  GWItem *_dropTarget;
}

@synthesize collection = _collection;
@synthesize grid = _grid;

+ (Class)gridClass
{
  return [GWIconGrid class];
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _grid = [[[[self class] gridClass] alloc] init];
    _iconSize = 64;
    _textSize = 12;
    _gridSpacing = 54;
    _showsIconPreview = YES;
    _storedPlaces = @{};
    _plates = [NSMutableDictionary dictionary];
    NSPointerFunctionsOptions byItem =
        NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality;
    _records = [NSMapTable mapTableWithKeyOptions:byItem
                                     valueOptions:NSPointerFunctionsStrongMemory];
    _requested = [NSHashTable hashTableWithOptions:byItem];
    _lines[0] = [NSMutableDictionary dictionary];
    _lines[1] = [NSMutableDictionary dictionary];
    _inks = [NSMutableDictionary dictionary];
    _expected = [NSMutableDictionary dictionary];
    _promoted = [NSMutableSet set];
    _items = @[];
    [self registerForDraggedTypes:[GWItemCollectionController dropTypes]];
    /* An extension's badges come and go with work it does in the
     * background (S-EXT-027). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(extensionBadgesDidChange:)
                                                 name:GWExtensionBadgesDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(settingDidChange:)
                                                 name:GWSettingsDidChangeNotification
                                               object:nil];
    /* The colours of the names are the theme's. */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidChange:)
                                                 name:GSThemeDidActivateNotification
                                               object:nil];
  }
  return self;
}

- (void)themeDidChange:(NSNotification *)note
{
  [self forgetTextLines];
  [self setNeedsDisplay:YES];
}

/* Long names on one or two lines show at once in every shown view, the
 * desktop's included (S-PREF-104). */
- (void)settingDidChange:(NSNotification *)note
{
  _wrapsKnown = NO;
  if ([[[note userInfo] objectForKey:GWSettingsKeyKey] isEqual:@"FSNWrapsIconLabels"]) {
    [self tileForVisibleSize:_offered];
    [self setNeedsDisplay:YES];
  }
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  free(_placePoints);
  free(_freePlaces);
  free(_rows);
  free(_readingOrder);
}

/* The scroll view does not always pass a resize on to its document view,
 * so the view follows the frame of its own holder (S-VIEW-040, Q-A-0240).
 * A change the viewer already tiled for is not laid out again, nor is the
 * one the view's own new frame brings about: the layout already chose the
 * scrollers for it (S-VIEW-382). */
- (void)viewWillMoveToSuperview:(NSView *)superview
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center removeObserver:self name:NSViewFrameDidChangeNotification object:[self superview]];
  [center removeObserver:self name:NSViewBoundsDidChangeNotification object:[self superview]];
  /* Taken out of its scroll view (the window shows another view of the folder), the view
   * has no viewport: all of it would count as visible, so a folder of fifty thousand items
   * would be asked of the queue and looked through whole at every batch that came back.
   * Set aside it asks for nothing and looks at nothing (S-VIEW-421). */
  _setAside = superview == nil ? (_setAside || [self superview] != nil) : _setAside;
  if (_setAside) {
    [self letGoOfRequests];
  }
  if (superview != nil) {
    _wasHeld = YES;
    [superview setPostsFrameChangedNotifications:YES];
    [center addObserver:self
               selector:@selector(holderFrameDidChange:)
                   name:NSViewFrameDidChangeNotification
                 object:superview];
    /* Scrolling brings other items near the viewport (S-VIEW-421). */
    [superview setPostsBoundsChangedNotifications:YES];
    [center addObserver:self
               selector:@selector(holderDidScroll:)
                   name:NSViewBoundsDidChangeNotification
                 object:superview];
  }
}

- (void)letGoOfRequests
{
  if ([_requested count] > 0) {
    [[GWDecorationQueue sharedQueue] cancelClient:self];
    [_requested removeAllObjects];
  }
  _nearItems = NULL;
}

/* The toolkit does not announce every way out of a holder beforehand. */
- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  if ([self superview] == nil && _wasHeld) {
    _setAside = YES;
    [self letGoOfRequests];
  }
  else if ([self superview] != nil && _setAside) {
    /* Shown again: what is near the viewport is asked for anew. */
    _setAside = NO;
    [self noteViewport];
  }
}

/* Also a view its window never showed, while the window shows another. */
- (BOOL)isSetAside
{
  if ([self superview] != nil) {
    return NO;
  }
  if (_setAside || _wasHeld || (_collection.layout != nil && _collection.layout != self)) {
    [self letGoOfRequests];
    return YES;
  }
  return NO;
}

- (void)holderDidScroll:(NSNotification *)note
{
  [self noteViewport];
}

- (void)holderFrameDidChange:(NSNotification *)note
{
  if (_settingFrame) {
    return;
  }
  NSSize size = [[note object] frame].size;
  if (!NSEqualSizes(size, _visible)) {
    [self tileForVisibleSize:size];
  }
}

/* An item of the viewport or its margin was read: what was painted of it is out of date.
 * Its name may show otherwise now, so its rectangle is worked out again, once for all the
 * items of the batch (S-CORE-027). */
- (void)decorationDidLoadForItem:(GWItem *)item
{
  [_requested removeObject:item];
  GWIconRecord *record = [_records objectForKey:item];
  if (record != nil && record->_isPainted) {
    [self setNeedsDisplayInRect:record->_painted];
    record->_isPainted = NO;
  }
}

- (void)decorationDidLoad
{
  [self repaintChangedItems];
}

- (void)extensionBadgesDidChange:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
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
  return NO;
}

#pragma mark - Metrics

/* Looking a font up is far dearer than drawing with it, so the font of
 * the current text size is kept. */
- (NSDictionary *)textAttributes
{
  if (_textAttributes == nil) {
    _textAttributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:_textSize] };
  }
  return _textAttributes;
}

- (void)setTextSize:(CGFloat)textSize
{
  if (textSize != _textSize) {
    _textSize = textSize;
    _textAttributes = nil;
    [self forgetTextLines];
  }
}

- (void)setLabelOnRight:(BOOL)labelOnRight
{
  if (labelOnRight != _labelOnRight) {
    _labelOnRight = labelOnRight;
    /* The lines are laid out centred or from the left. */
    [self forgetTextLines];
  }
}

- (CGFloat)lineHeight
{
  return ceil(_textSize * 1.25);
}

- (CGFloat)plateWidth
{
  /* A name keeps to its cell with room to its neighbours, the title margins included
   * (S-VIEW-025, S-VIEW-023); beside the icon the cell holds the icon as well. */
  CGFloat room =
      _labelOnRight ? MAX(_iconSize * 2, 120) - CellInset : _grid.cellWidth - 2 * CellInset;
  return room - 2 * GWPlateTitleMargin;
}

/* Whether a long name may take a second line: below the icon as the
 * Preferences say (S-PREF-104), always beside it. */
- (BOOL)wrapsNames
{
  if (!_wrapsKnown) {
    /* Asked for every plate; the setting is looked up once and again when it changes. */
    _wrapsSetting = [[GWSettings sharedSettings] wrapsIconLabels];
    _wrapsKnown = YES;
  }
  return _labelOnRight || _wrapsSetting;
}

/* The pitch holds the icon, a plate of as many lines as a name may take
 * and the info line at every text size (S-VIEW-002). */
- (void)updateGrid
{
  CGFloat lines = ([self wrapsNames] ? 2 : 1) + (_showItemInfo ? 1 : 0);
  if (_labelOnRight) {
    _grid.cellWidth = _iconSize + 8 + MAX(_iconSize * 2, 120);
    _grid.cellHeight = MAX(_iconSize + 2 * IconTop, lines * [self lineHeight] + 4);
    _grid.iconOffset = NSMakePoint(4 + _iconSize / 2, _grid.cellHeight / 2);
  }
  else if (_wideCells) {
    /* A stored spacing widens both ways from the default of 54; the
     * height still holds the plate and the info line (S-VIEW-002). */
    CGFloat extra = (_gridSpacing > 0 ? _gridSpacing : 54) - 54;
    _grid.cellWidth = MAX(_iconSize * 2, 120) + 20 + extra;
    _grid.cellHeight =
        MAX(_iconSize + 42 + extra, _iconSize + WidePlateGap + lines * [self lineHeight] + 7);
    _grid.iconOffset =
        NSMakePoint(_grid.cellWidth / 2 + WideCellIndent, WideCellTop + _iconSize / 2);
  }
  else {
    CGFloat pitch = MAX(_iconSize + _gridSpacing - 22,
                        IconTop + _iconSize + PlateGap + lines * [self lineHeight] + 6);
    pitch = MAX(pitch, _iconSize + 24);
    _grid.cellWidth = pitch;
    _grid.cellHeight = pitch;
    _grid.iconOffset = NSMakePoint(pitch / 2, IconTop + _iconSize / 2);
  }
  _grid.margin = Margin;
  _grid.width = MAX(_visible.width, _grid.cellWidth + 2 * Margin);
  _grid.snapToGrid = _snapToGrid;
  _grid.arranged = _arranged;
}

- (GWPlate *)plateFor:(GWItem *)item
{
  CGFloat width = [self plateWidth];
  BOOL wraps = [self wrapsNames];
  if (_platesTextSize != _textSize || _platesWidth != width || _platesWrap != wraps) {
    [_plates removeAllObjects];
    _platesTextSize = _textSize;
    _platesWidth = width;
    _platesWrap = wraps;
  }
  NSString *name = item.displayName;
  GWPlate *plate = [_plates objectForKey:name];
  if (plate == nil) {
    _measureCount++;
    NSDictionary *attributes = [self textAttributes];
    plate = [[GWPlate alloc] init];
    plate->_lines = PlateLines(name, attributes, width, wraps, &plate->_width);
    if ([plate->_lines count] == 1 && ![[plate->_lines firstObject] isEqual:name]) {
      plate->_wholeWidth = [name sizeWithAttributes:attributes].width;
    }
    [_plates setObject:plate forKey:name];
  }
  return plate;
}

/* Whether the item's plate has an info line: a folder always, its count
 * showing once it is known, a file once its head proved to be a picture's
 * (S-VIEW-008). */
- (BOOL)hasInfoLine:(GWItem *)item
{
  if (!_showItemInfo) {
    return NO;
  }
  return item.kind == GWItemKindFolder || [self infoLineFor:item] != nil;
}

/* The info line as far as it is known; it is read on a worker thread for the items near
 * the viewport, never while drawing (S-VIEW-424). */
- (NSString *)infoLineFor:(GWItem *)item
{
  if (!_showItemInfo) {
    return nil;
  }
  GWIconRecord *record = [_records objectForKey:item];
  return record != nil ? record->_info : nil;
}

- (GWIconRecord *)recordOfItem:(GWItem *)item
{
  GWIconRecord *record = [_records objectForKey:item];
  if (record == nil) {
    record = [[GWIconRecord alloc] init];
    [_records setObject:record forKey:item];
  }
  return record;
}

/* "1,920 x 1,080" (with a multiplication sign and the locale's grouping). */
static NSString *PixelSizeText(NSUInteger width, NSUInteger height)
{
  NSNumberFormatterStyle style = NSNumberFormatterDecimalStyle;
  return [NSString
      stringWithFormat:@"%@ \u00D7 %@",
                       [NSNumberFormatter localizedStringFromNumber:@(width) numberStyle:style],
                       [NSNumberFormatter localizedStringFromNumber:@(height) numberStyle:style]];
}

/* Has the info lines of items read that were not asked for yet: the count of a folder's
 * entries, the pixel size in the head of a picture.  The reading is a worker's; the
 * answers come back here and repaint their items.  An item that changes is another
 * object, so it is asked again. */
- (void)askInfoOfItems:(NSArray *)items
{
  NSMutableArray *asked = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  NSMutableIndexSet *folders = [NSMutableIndexSet indexSet];
  for (GWItem *item in items) {
    if (item.kind != GWItemKindFolder && item.kind != GWItemKindFile) {
      continue;
    }
    GWIconRecord *record = [self recordOfItem:item];
    if (!record->_infoAsked) {
      record->_infoAsked = YES;
      if (item.kind == GWItemKindFolder) {
        [folders addIndex:[asked count]];
      }
      [asked addObject:item];
      [paths addObject:item.path];
    }
  }
  NSUInteger count = [asked count];
  if (count == 0) {
    return;
  }
  /* Per item: the count of a folder's entries, or the width and height of a picture, or
   * nothing. */
  NSMutableData *answers = [NSMutableData dataWithLength:count * 2 * sizeof(NSUInteger)];
  NSMutableIndexSet *answered = [NSMutableIndexSet indexSet];
  GWDetach(
      ^{
        NSUInteger *numbers = [answers mutableBytes];
        for (NSUInteger i = 0; i < count; i++) {
          NSString *path = [paths objectAtIndex:i];
          if ([folders containsIndex:i]) {
            NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path
                                                                                 error:NULL];
            numbers[2 * i] = [names count];
            [answered addIndex:i];
          }
          else if (GWImageHeadSize([GWRegularFileHandle(path) readDataOfLength:64 * 1024],
                                   &numbers[2 * i], &numbers[2 * i + 1])) {
            [answered addIndex:i];
          }
        }
      },
      ^{
        const NSUInteger *numbers = [answers bytes];
        BOOL any = NO;
        for (NSUInteger i = 0; i < count; i++) {
          GWItem *item = [asked objectAtIndex:i];
          GWIconRecord *record = [self->_records objectForKey:item];
          if (record == nil || ![answered containsIndex:i]) {
            continue;
          }
          record->_info = item.kind == GWItemKindFolder
                              ? GWItemCountText(numbers[2 * i])
                              : PixelSizeText(numbers[2 * i], numbers[2 * i + 1]);
          any = YES;
        }
        if (any) {
          [self infoLinesDidArrive];
        }
      });
}

/* A picture's plate grew by its info line, which may be the lowest thing in the view. */
- (void)infoLinesDidArrive
{
  if (!_showItemInfo) {
    return;
  }
  NSSize before = [self frame].size;
  [self showContent];
  if (!NSEqualSizes(before, [self frame].size)) {
    [self setNeedsDisplay:YES];
  }
  [self repaintChangedItems];
}

#pragma mark - Layout

/* The inputs as they stand for the given items: the collection's for deciding whether a
 * reload is due, the shown ones for the rectangles. */
- (GWLayoutInputs)currentInputsForItems:(NSArray *)items
{
  GWLayoutInputs now = { .items = (__bridge const void *)items,
                         .stored = (__bridge const void *)_storedPlaces,
                         .iconSize = _iconSize,
                         .textSize = _textSize,
                         .spacing = _gridSpacing,
                         .plateWidth = [self plateWidth],
                         .mode = (NSInteger)[[GWSettings sharedSettings] extensionDisplayMode],
                         .labelOnRight = _labelOnRight,
                         .wideCells = _wideCells,
                         .showInfo = _showItemInfo,
                         .snap = _snapToGrid,
                         .arranged = _arranged,
                         .wraps = [self wrapsNames] };
  return now;
}

/* The scroll view the view is the document of, when it shows a scroller only where the
 * content needs one; the view then chooses the scrollers itself (S-VIEW-382). */
- (NSScrollView *)hidingScrollView
{
  NSScrollView *scroll = [self enclosingScrollView];
  if (scroll == nil || ![scroll autohidesScrollers] || [scroll documentView] != self) {
    return nil;
  }
  return scroll;
}

/* The room the scroll view leaves with no scroller shown. */
static NSSize RoomWithoutScrollers(NSScrollView *scroll)
{
  return [NSScrollView contentSizeForFrameSize:[scroll frame].size
                         hasHorizontalScroller:NO
                           hasVerticalScroller:NO
                                    borderType:[scroll borderType]];
}

/* A resize step lays out once: the same size with nothing else changed is
 * left as it is, and a new size alone keeps the decoration requests and the
 * measured plates (S-VIEW-370).  In a scroll view that hides its scrollers the
 * size the scroll view leaves with no scroller counts, whatever scroller it
 * shows at the moment (S-VIEW-382). */
- (void)tileForVisibleSize:(NSSize)size
{
  NSScrollView *scroll = [self hidingScrollView];
  if (scroll != nil) {
    size = RoomWithoutScrollers(scroll);
  }
  GWLayoutInputs now = [self currentInputsForItems:_collection.items];
  BOOL unchanged = _hasReloaded && SameInputs(&now, &_reloaded) && [_expected count] == 0;
  if (unchanged && NSEqualSizes(size, _offered)) {
    return;
  }
  _offered = size;
  [self reloadKeepingRequests:unchanged];
}

- (void)expectNames:(NSArray *)names atPoint:(NSPoint)point
{
  CGFloat step = 0;
  for (NSString *name in names) {
    [_expected setObject:[NSValue valueWithPoint:NSMakePoint(point.x + step, point.y + step)]
                  forKey:name];
    step += 16;
  }
}

/* A stored place that cannot be reached is moved or dropped (S-VIEW-033);
 * this view scrolls, so only its near edges bound it. */
- (NSValue *)usablePlaceForStored:(NSValue *)stored
{
  return GWUsablePosition([stored pointValue], _iconSize,
                          NSMakeRect(0, 0, _visible.width, _visible.height),
                          YES);
}

- (void)reloadItems
{
  [self reloadKeepingRequests:NO];
}

/* Lays the items out for the room offered, choosing the scrollers the way the scroll view
 * will (S-VIEW-382): the items are laid out for the room with no scroller; content taller
 * than that room gets the vertical scroller, and only when the scroller's width costs a
 * column are they laid out again for the narrower room.  Content that needs the scroller at
 * the full width needs it at the narrower one too, so the choice is final: the scroller
 * toggles no second layout, and a later pass at the same size finds nothing to change. */
- (void)reloadKeepingRequests:(BOOL)keep
{
  NSSize frameBefore = [self frame].size;
  NSSize visibleBefore = _visible;
  BOOL shownBefore = _hasReloaded;
  NSScrollView *scroll = [self hidingScrollView];
  if (scroll != nil) {
    _offered = RoomWithoutScrollers(scroll);
  }
  _visible = _offered;
  [self placeItemsKeepingRequests:keep];
  if (scroll != nil) {
    /* Only a scroll view that shows a horizontal scroller at all can take its height away;
     * the folder window's icon view shows none (S-VIEW-342). */
    NSSize content = [self contentSize];
    CGFloat width = [scroll hasHorizontalScroller] ? content.width : 0;
    [self takeRoom:GWRoomForDocument(self, content.height, width, 0)];
  }
  [self showContent];
  /* The scroll view rounds on its own; should it still have chosen other scrollers, the
   * view takes the room it was left, once.  A narrower room only makes the content taller
   * and a wider one only shorter, so the scroll view keeps its choice. */
  if (scroll != nil && !NSEqualSizes([[scroll contentView] frame].size, _visible)) {
    [self takeRoom:[[scroll contentView] frame].size];
    [self showContent];
  }
  _reloaded = [self currentInputsForItems:_collection.items];
  _reloadedItems = _collection.items;
  _reloadedStored = _storedPlaces;
  _hasReloaded = YES;
  /* A view of another size is painted whole; in one that kept its size only the items
   * that are not where and what they were painted are (S-VIEW-422). */
  if (!shownBefore || !NSEqualSizes(frameBefore, [self frame].size) ||
      !NSEqualSizes(visibleBefore, _visible)) {
    [self setNeedsDisplay:YES];
  }
  else {
    [self repaintChangedItems];
  }
  [self noteViewport];
}

/* Lays the items out again for another room, which only a changed number of columns
 * moves. */
- (void)takeRoom:(NSSize)room
{
  if (NSEqualSizes(room, _visible)) {
    return;
  }
  NSUInteger columns = [_grid columns];
  _visible = room;
  [self updateGrid];
  if ([_grid columns] != columns) {
    [self placeItemsKeepingRequests:YES];
  }
}

/* How far an item can reach above and below its centre: its icon, and a plate of as many
 * lines as a name and its info line may take.  No name is measured for it. */
- (void)getReachUp:(CGFloat *)up down:(CGFloat *)down
{
  CGFloat tallest = (([self wrapsNames] ? 2 : 1) + (_showItemInfo ? 1 : 0)) * [self lineHeight];
  if (_labelOnRight) {
    *up = *down = MAX(_iconSize, tallest) / 2;
  }
  else {
    *up = _iconSize / 2;
    *down = _iconSize / 2 + (_wideCells ? WidePlateGap : PlateGap) + tallest;
  }
}

/* The most an item at centre covers unless its whole name shows over its neighbours. */
- (NSRect)reachOfCentre:(NSPoint)centre
{
  CGFloat up, down;
  [self getReachUp:&up down:&down];
  NSRect icon, label;
  [self getIcon:&icon
          label:&label
      forCenter:centre
      labelSize:NSMakeSize(ceil([self plateWidth]) + 2 * GWPlateTitleMargin + 1, 0)];
  NSRect reach = NSUnionRect(icon, NSMakeRect(NSMinX(label), centre.y, NSWidth(label), 1));
  reach.origin.y = centre.y - up;
  reach.size.height = up + down;
  return reach;
}

- (NSPoint)centreAtIndex:(NSUInteger)index
{
  return _virtual ? [_grid placeOfCell:index] : _placePoints[index];
}

/* The items whose centre lies between two heights, as a run of slots: slots are the items'
 * indexes when they stand on the grid, where a row is found by division, else the entries
 * of _rows, found by bisection (S-VIEW-371). */
- (NSRange)slotsFrom:(CGFloat)low to:(CGFloat)high
{
  NSUInteger count = [_items count];
  if (count == 0 || high < low) {
    return NSMakeRange(0, 0);
  }
  if (_virtual) {
    NSUInteger columns = [_grid columns];
    CGFloat first = [_grid placeOfCell:0].y, pitch = _grid.cellHeight;
    CGFloat rows = ceil((CGFloat)count / columns);
    CGFloat from = MAX(0, ceil((low - first) / pitch - 1e-6));
    CGFloat to = MIN(rows - 1, floor((high - first) / pitch + 1e-6));
    if (to < from) {
      return NSMakeRange(0, 0);
    }
    NSUInteger start = (NSUInteger)from * columns;
    NSUInteger end = MIN(count, ((NSUInteger)to + 1) * columns);
    return NSMakeRange(start, end - start);
  }
  NSUInteger start = 0, end = _rowCount;
  while (start < end) {
    NSUInteger middle = start + (end - start) / 2;
    if (_rows[middle].top < low) {
      start = middle + 1;
    }
    else {
      end = middle;
    }
  }
  NSUInteger stop = start;
  while (stop < _rowCount && _rows[stop].top <= high) {
    stop++;
  }
  return NSMakeRange(start, stop - start);
}

- (NSUInteger)indexOfSlot:(NSUInteger)slot
{
  return _virtual ? slot : _rows[slot].index;
}

/* The slots of the items that can reach into rect. */
- (NSRange)slotsReaching:(NSRect)rect
{
  CGFloat up, down;
  [self getReachUp:&up down:&down];
  return [self slotsFrom:NSMinY(rect) - down to:NSMaxY(rect) + up];
}

/* The extent the items need: the grid fits the room it was laid out for, if only one
 * column wide, and only icons the user placed reach past its right edge (S-VIEW-342).
 * The lowest item is among those whose centre is within a plate of the lowest centre, and
 * the one furthest right among the placed ones that can reach past what is known so far,
 * so only those few names are measured, whatever the size of the folder (S-VIEW-421). */
- (NSSize)contentSize
{
  NSSize content = NSMakeSize(_grid.cellWidth + 2 * Margin, 0);
  NSUInteger count = [_items count];
  if (count == 0) {
    return content;
  }
  CGFloat up, down;
  [self getReachUp:&up down:&down];
  CGFloat lowest = _virtual ? [self centreAtIndex:count - 1].y : _rows[_rowCount - 1].top;
  NSRange slots = [self slotsFrom:lowest - down to:lowest];
  for (NSUInteger slot = slots.location; slot < NSMaxRange(slots); slot++) {
    GWItemGeometry g = [self geometryAtIndex:[self indexOfSlot:slot]];
    content.height = MAX(content.height, NSMaxY(g.whole) + Margin);
  }
  /* A width that fits the room beside a scroller is the same to every caller as the one
   * column, so a placed icon is measured only when it may reach past that. */
  CGFloat known = MAX(content.width, _visible.width - [NSScroller scrollerWidth] - 8);
  for (NSUInteger i = 0; !_virtual && i < count; i++) {
    if (_freePlaces[i] && NSMaxX([self reachOfCentre:_placePoints[i]]) + Margin > known) {
      known = MAX(known, NSMaxX([self geometryAtIndex:i].whole) + Margin);
      content.width = known;
    }
  }
  return content;
}

/* Sizes the view to its content; the scrollers this shows or hides are the ones the
 * layout chose, so the holder's frame change it brings is not laid out again. */
- (void)showContent
{
  NSSize content = [self contentSize];
  _settingFrame = YES;
  [self setFrameSize:NSMakeSize(GWDocumentExtent(content.width, _visible.width),
                                GWDocumentExtent(content.height, _visible.height))];
  _settingFrame = NO;
}

/* A place that was only expected for a name ends with the item that took it, so a file
 * made later under that name is placed fresh (Q-A-0182); folder places stay.  Nothing is
 * looked at while no place is expected or was. */
- (void)settleExpectedPlaces
{
  if ([_promoted count] == 0 && [_expected count] == 0) {
    return;
  }
  NSMutableDictionary *stored = [_storedPlaces mutableCopy];
  NSMutableSet *gone = [_promoted mutableCopy];
  for (GWItem *item in _items) {
    [gone removeObject:item.name];
  }
  [stored removeObjectsForKeys:[gone allObjects]];
  [_promoted minusSet:gone];
  for (GWItem *item in _items) {
    NSValue *expected = [_expected count] > 0 ? [_expected objectForKey:item.name] : nil;
    if (expected != nil) {
      [stored setObject:expected forKey:item.name];
      [_expected removeObjectForKey:item.name];
      [_promoted addObject:item.name];
    }
  }
  _storedPlaces = [stored copy];
}

/* Places the items for the room in _visible.  Items with no place of their own in a view
 * with the plain grid stand on its cells in their order: nothing is worked out per item
 * (S-VIEW-421).  Stored places, and a grid with rules of its own, get a point per item. */
- (void)placeItemsKeepingRequests:(BOOL)keep
{
  _reloadCount++;
  _items = [_collection.items copy] ?: @[];
  /* The first screen of a listing still being read (S-CORE-141) stands on the plain grid,
   * where the items that follow move none of it.  A place of its own can only be given to
   * an item once all are there: a folder whose stores hold places shows nothing until
   * then, and the places the entries carry themselves are asked for then. */
  BOOL partial = [GWFolderModel itemsArePartial:_items];
  if (partial && !_arranged && [_storedPlaces countInStores] > 0) {
    _items = @[];
  }
  [self updateGrid];
  if (!keep) {
    [self settleExpectedPlaces];
  }
  NSUInteger count = [_items count];
  /* A view kept arranged does not even look at the stored places, which are read from the
   * folder only when first asked for (S-VIEW-420); nor does a view with no item to place,
   * as a window is until its folder is listed. */
  BOOL placed = !_arranged && !partial && count > 0 && [_storedPlaces count] > 0;
  _virtual = !placed && [_grid isMemberOfClass:[GWIconGrid class]];
  free(_placePoints);
  free(_freePlaces);
  free(_rows);
  _placePoints = NULL;
  _freePlaces = NULL;
  _rows = NULL;
  _rowCount = 0;
  _placeCount = count;
  _indexes = nil;
  _lookups = 0;
  _reading = nil;
  /* What is near the viewport is looked at again after every layout. */
  _nearItems = NULL;
  free(_readingOrder);
  _readingOrder = NULL;
  if (_virtual) {
    return;
  }
  NSPoint *wanted = NULL;
  if (placed) {
    wanted = malloc((count + 1) * sizeof(NSPoint));
    for (NSUInteger i = 0; i < count; i++) {
      NSValue *stored = [_storedPlaces objectForKey:[[_items objectAtIndex:i] name]];
      NSValue *usable = stored != nil ? [self usablePlaceForStored:stored] : nil;
      wanted[i] = usable != nil ? [usable pointValue] : NSMakePoint(-1, -1);
    }
  }
  _placePoints = malloc((count + 1) * sizeof(NSPoint));
  [_grid getPlaces:_placePoints forStoredPoints:wanted count:count];
  _freePlaces = calloc(count + 1, sizeof(BOOL));
  for (NSUInteger i = 0; wanted != NULL && !_snapToGrid && i < count; i++) {
    _freePlaces[i] = wanted[i].x >= 0 && NSEqualPoints(wanted[i], _placePoints[i]);
  }
  free(wanted);
  _rows = calloc(count + 1, sizeof(GWRowEntry));
  _rowCount = count;
  BOOL sorted = YES;
  for (NSUInteger i = 0; i < count; i++) {
    _rows[i].top = _placePoints[i].y;
    _rows[i].index = i;
    sorted = sorted && (i == 0 || _rows[i - 1].top <= _rows[i].top);
  }
  /* A grid is laid out in reading order already; only free places need the sort. */
  if (!sorted) {
    qsort(_rows, _rowCount, sizeof(GWRowEntry), CompareRows);
  }
}

#pragma mark - Geometry

/* Where item is among the shown items, NSNotFound when it is not one of them.  A few
 * lookups walk the items, which costs nothing to prepare; more build an index.  An item
 * read anew is another object for the same entry and still found, by its identity. */
- (NSUInteger)indexOfItem:(GWItem *)item
{
  if (item == nil) {
    return NSNotFound;
  }
  NSUInteger index = NSNotFound;
  if (_indexes == nil && _lookups < WalkedLookups) {
    _lookups++;
    index = [_items indexOfObjectIdenticalTo:item];
  }
  else {
    if (_indexes == nil) {
      _indexes = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsStrongMemory |
                                                    NSPointerFunctionsObjectPointerPersonality
                                       valueOptions:NSPointerFunctionsStrongMemory];
      NSUInteger i = 0;
      for (GWItem *each in _items) {
        [_indexes setObject:@(i++) forKey:each];
      }
    }
    NSNumber *found = [_indexes objectForKey:item];
    index = found != nil ? [found unsignedIntegerValue] : NSNotFound;
  }
  if (index == NSNotFound) {
    GWItemIdentity *identity = item.identity;
    index = [_items indexOfObjectPassingTest:^BOOL(GWItem *each, NSUInteger i, BOOL *stop) {
      return [each.identity isEqual:identity];
    }];
  }
  return index;
}

/* Where an item is shown, nil when it is not one of the shown items. */
- (NSValue *)placeOfItem:(GWItem *)item
{
  NSUInteger index = [self indexOfItem:item];
  return index == NSNotFound ? nil : [NSValue valueWithPoint:[self centreAtIndex:index]];
}

/* The size of an item's name plate with its info line. */
- (NSSize)labelSizeForItem:(GWItem *)item
{
  GWPlate *plate = [self plateFor:item];
  CGFloat width = ceil(plate->_width) + 2 * GWPlateTitleMargin;
  CGFloat height =
      [plate->_lines count] * [self lineHeight] + ([self hasInfoLine:item] ? [self lineHeight] : 0);
  return NSMakeSize(width, height);
}

/* The icon and the plate of an item at a place; the one rule for every question about an
 * item's rectangles. */
- (void)getIcon:(NSRect *)icon label:(NSRect *)label forCenter:(NSPoint)c labelSize:(NSSize)size
{
  *icon = NSMakeRect(c.x - _iconSize / 2, c.y - _iconSize / 2, _iconSize, _iconSize);
  *label =
      _labelOnRight
          ? NSMakeRect(NSMaxX(*icon) + 4, c.y - size.height / 2, size.width, size.height)
          : NSMakeRect(c.x - size.width / 2, NSMaxY(*icon) + (_wideCells ? WidePlateGap : PlateGap),
                       size.width, size.height);
}

/* The rectangles of the item at index, its name measured if it was not yet. */
- (GWItemGeometry)geometryAtIndex:(NSUInteger)index
{
  GWItemGeometry g;
  [self getIcon:&g.icon
          label:&g.label
      forCenter:[self centreAtIndex:index]
      labelSize:[self labelSizeForItem:[_items objectAtIndex:index]]];
  g.whole = NSUnionRect(g.icon, g.label);
  return g;
}

/* The plate of an item as drawn and hit: the measured one, or for a selected name shortened
 * on one line the whole name on that line, kept inside the view; the one rule for drawing,
 * hit tests and the band (S-VIEW-025). */
- (NSRect)shownLabelOfItem:(GWItem *)item measured:(NSRect)label
{
  if (![_collection isSelected:item]) {
    return label;
  }
  CGFloat whole = [self plateFor:item]->_wholeWidth;
  if (whole <= 0) {
    return label;
  }
  CGFloat width = ceil(whole) + 2 * PillPadding;
  NSRect shown = NSMakeRect(NSMidX(label) - width / 2, NSMinY(label), width, NSHeight(label));
  if (_labelOnRight) {
    shown.origin.x = NSMinX(label);
  }
  shown.origin.x = MAX(0, MIN(NSMinX(shown), NSWidth([self bounds]) - width));
  return shown;
}

/* The name field of a rename: one line with the whole name, over the name's first line and
 * its neighbours, as the old application edits a name (S-CORE-076). */
- (NSRect)renameRectForItem:(GWItem *)item
{
  NSRect label = [self rectOfPart:GWItemPartLabel forItem:item];
  CGFloat text = [item.displayName sizeWithAttributes:[self textAttributes]].width;
  /* The pill's reach and room for the bezel and the caret. */
  CGFloat width = ceil(text) + 2 * PillPadding + 8;
  NSRect field = NSMakeRect(_labelOnRight ? NSMinX(label) - 4 : NSMidX(label) - width / 2,
                            NSMinY(label) - 2, width, [self lineHeight] + 4);
  field.origin.x = MAX(0, MIN(NSMinX(field), NSWidth([self bounds]) - width));
  return field;
}

- (NSFont *)renameFont
{
  return [[self textAttributes] objectForKey:NSFontAttributeName];
}

/* Whether the item shows its whole name over its neighbours. */
- (BOOL)showsWholeName:(GWItem *)item
{
  return [_collection isSelected:item] && [self plateFor:item]->_wholeWidth > 0;
}

/* The indexes of the items whose icon or plate meets rect, in item order.  Only the items
 * whose rows the rect reaches are looked at (S-VIEW-371), and of those only the ones whose
 * cell it touches have their name measured: an item cannot be met outside its reach unless
 * it is selected and shows its whole name. */
- (NSMutableData *)indexesMeeting:(NSRect)rect mode:(GWMeeting)mode
{
  NSMutableData *found = [NSMutableData data];
  NSRange slots = [self slotsReaching:rect];
  for (NSUInteger slot = slots.location; slot < NSMaxRange(slots); slot++) {
    _testCount++;
    NSUInteger i = [self indexOfSlot:slot];
    GWItem *item = [_items objectAtIndex:i];
    NSRect reach = [self reachOfCentre:[self centreAtIndex:i]];
    BOOL near =
        mode == GWMeetingPoint ? NSPointInRect(rect.origin, reach) : NSIntersectsRect(rect, reach);
    if (!near && ![_collection isSelected:item]) {
      continue;
    }
    GWItemGeometry g = [self geometryAtIndex:i];
    NSRect label = [self shownLabelOfItem:item measured:g.label];
    BOOL hit;
    switch (mode) {
      case GWMeetingPoint:
        hit = NSPointInRect(rect.origin, g.icon) || NSPointInRect(rect.origin, label);
        break;
      case GWMeetingWhole:
        hit = NSIntersectsRect(rect, NSUnionRect(g.whole, label));
        break;
      default:
        hit = NSIntersectsRect(rect, g.icon) || NSIntersectsRect(rect, label);
        break;
    }
    if (hit) {
      [found appendBytes:&i length:sizeof(i)];
    }
  }
  if (!_virtual) {
    qsort([found mutableBytes], [found length] / sizeof(NSUInteger), sizeof(NSUInteger),
          CompareIndexes);
  }
  return found;
}

#pragma mark - Viewport

/* What painting the item at index may touch: the icon with its selection frame and its
 * badges, the name with its pills and its shadow. */
- (NSRect)paintRectAtIndex:(NSUInteger)index
{
  GWItemGeometry g = [self geometryAtIndex:index];
  NSRect label = [self shownLabelOfItem:[_items objectAtIndex:index] measured:g.label];
  return NSUnionRect(NSInsetRect(g.icon, -4, -4), NSInsetRect(label, -PaintReach, -2));
}

/* Everything the painting of an item depends on besides its rectangle, as one number:
 * two paintings with the same number in the same rectangle look the same. */
- (NSUInteger)lookOfItem:(GWItem *)item
{
  BOOL selected = [_collection isSelected:item] || item == _dropTarget;
  BOOL decorated = item.decorationLoaded;
  NSUInteger look = 1;
  look |= selected ? 2 : 0;
  look |= selected && [[self window] isKeyWindow] ? 4 : 0;
  look |= item.dimmed ? 8 : 0;
  look |= decorated ? 16 : 0;
  look |= item == [_collection renamedItem] ? 32 : 0;
  look |= [_flyingPaths count] > 0 && [_flyingPaths containsObject:item.path] ? 64 : 0;
  look |= (NSUInteger)(decorated ? item.label : GWLabelNone) << 8;
  look ^= [item.displayName hash] << 16;
  look ^= [[self infoLineFor:item] hash] << 12;
  return look;
}

/* Repaints the items in view that are not where and what they were last painted, and the
 * places of painted items that left the view; everything else keeps its pixels
 * (S-VIEW-422).  Asked after every change that moves nothing wholesale: a selection, a
 * batch of the folder's changes, decorations and info lines that arrived. */
- (void)repaintChangedItems
{
  if ([self isSetAside]) {
    return;
  }
  NSRect visible = [self visibleRect];
  _pass++;
  NSRange slots = [self slotsReaching:visible];
  for (NSUInteger slot = slots.location; slot < NSMaxRange(slots); slot++) {
    NSUInteger index = [self indexOfSlot:slot];
    GWItem *item = [_items objectAtIndex:index];
    GWIconRecord *record = [_records objectForKey:item];
    NSRect paint = [self paintRectAtIndex:index];
    if (record != nil) {
      record->_pass = _pass;
    }
    if (record != nil && record->_isPainted && NSEqualRects(record->_painted, paint) &&
        record->_look == [self lookOfItem:item]) {
      continue;
    }
    if (record != nil && record->_isPainted) {
      [self setNeedsDisplayInRect:record->_painted];
      record->_isPainted = NO;
    }
    [self setNeedsDisplayInRect:paint];
  }
  for (GWIconRecord *record in [_records objectEnumerator]) {
    if (record->_isPainted && record->_pass != _pass) {
      [self setNeedsDisplayInRect:record->_painted];
      record->_isPainted = NO;
    }
  }
}

/* Looks at what is in the viewport and one viewport above and below it (S-VIEW-421): those
 * items are asked of the decoration queue, the ones in view first, and of the info reader;
 * what was asked for items that left is given up, and what was kept for them let go.  The
 * rest of the folder holds nothing and is asked nothing. */
- (void)noteViewport
{
  if ([self isSetAside]) {
    return;
  }
  NSRect visible = [self visibleRect];
  NSRect near = NSInsetRect(visible, 0, -NSHeight(visible));
  NSRange slots = [self slotsReaching:near];
  if (NSEqualRanges(slots, _nearSlots) && _nearItems == (__bridge const void *)_items &&
      _nearVirtual == _virtual) {
    return;
  }
  _nearSlots = slots;
  _nearItems = (__bridge const void *)_items;
  _nearVirtual = _virtual;
  NSRange seen = [self slotsReaching:visible];
  NSHashTable *wanted =
      [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory |
                                        NSPointerFunctionsObjectPointerPersonality];
  NSMutableArray *ask = [NSMutableArray array];
  NSMutableArray *nearItems = [NSMutableArray arrayWithCapacity:slots.length];
  /* The items in view come first in what is asked, then those of the margin. */
  for (int margin = 0; margin < 2; margin++) {
    for (NSUInteger slot = slots.location; slot < NSMaxRange(slots); slot++) {
      if (NSLocationInRange(slot, seen) == (margin == 1)) {
        continue;
      }
      GWItem *item = [_items objectAtIndex:[self indexOfSlot:slot]];
      [wanted addObject:item];
      [nearItems addObject:item];
      if (!item.decorationLoaded && ![_requested containsObject:item]) {
        [ask addObject:item];
      }
    }
  }
  NSMutableArray *left = [NSMutableArray array];
  for (GWItem *item in _requested) {
    if (![wanted containsObject:item]) {
      [left addObject:item];
    }
  }
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];
  if ([left count] > 0) {
    [queue cancelItems:left forClient:self];
    for (GWItem *item in left) {
      [_requested removeObject:item];
    }
  }
  if ([ask count] > 0) {
    _requestCount += [ask count];
    for (GWItem *item in ask) {
      [_requested addObject:item];
    }
    [queue requestItems:ask forClient:self];
  }
  if (_showItemInfo) {
    [self askInfoOfItems:nearItems];
  }
  /* Records of items away from the viewport go at once: they hold what was painted, which
   * the next painting writes anew.  Measured names and laid out lines are kept until
   * there are many, so scrolling back and forth measures and lays out nothing again. */
  for (GWItem *item in [[_records keyEnumerator] allObjects]) {
    if (![wanted containsObject:item]) {
      [_records removeObjectForKey:item];
    }
  }
  if ([_plates count] > PlateLimit) {
    NSMutableDictionary *kept = [NSMutableDictionary dictionary];
    for (GWItem *item in nearItems) {
      NSString *name = item.displayName;
      GWPlate *plate = [_plates objectForKey:name];
      if (plate != nil) {
        [kept setObject:plate forKey:name];
      }
    }
    _plates = kept;
  }
  /* The lines in view are laid out again at their next drawing. */
  if ([_lines[0] count] + [_lines[1] count] > LineLimit) {
    [_lines[0] removeAllObjects];
    [_lines[1] removeAllObjects];
  }
}

- (void)refreshSelection
{
  [self repaintChangedItems];
}

- (NSDictionary *)shownPlaces
{
  NSMutableDictionary *shown = [NSMutableDictionary dictionaryWithCapacity:[_items count]];
  NSUInteger index = 0;
  for (GWItem *item in _items) {
    [shown setObject:[NSValue valueWithPoint:[self centreAtIndex:index++]] forKey:item.name];
  }
  return shown;
}

- (void)placeOnGridInOrder:(NSArray *)items
{
  NSMutableDictionary *stored = [NSMutableDictionary dictionary];
  NSUInteger cell = 0;
  for (GWItem *item in items) {
    [stored setObject:[NSValue valueWithPoint:[_grid placeOfCell:cell++]] forKey:item.name];
  }
  _storedPlaces = [stored copy];
  [self reloadItems];
}

- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSUInteger index = [self indexOfItem:item];
  if (index == NSNotFound) {
    return NSZeroRect;
  }
  /* The shown item, which is the one whose name and info line are known. */
  item = [_items objectAtIndex:index];
  NSRect icon, label;
  [self getIcon:&icon
          label:&label
      forCenter:[self centreAtIndex:index]
      labelSize:part == GWItemPartIcon ? NSZeroSize : [self labelSizeForItem:item]];
  if (part == GWItemPartIcon) {
    return icon;
  }
  label = [self shownLabelOfItem:item measured:label];
  return part == GWItemPartLabel ? label : NSUnionRect(icon, label);
}

- (GWItem *)itemAtPoint:(NSPoint)point
{
  /* The one drawn on top holds the point: a whole name over its neighbours, else the last. */
  NSData *found = [self indexesMeeting:NSMakeRect(point.x, point.y, 0, 0) mode:GWMeetingPoint];
  NSUInteger count = [found length] / sizeof(NSUInteger);
  if (count == 0) {
    return nil;
  }
  const NSUInteger *indexes = [found bytes];
  for (NSUInteger n = 0; n < count; n++) {
    GWItem *item = [_items objectAtIndex:indexes[n]];
    if ([self showsWholeName:item]) {
      return item;
    }
  }
  return [_items objectAtIndex:indexes[count - 1]];
}

- (NSArray *)itemsInRect:(NSRect)rect
{
  NSData *found = [self indexesMeeting:rect mode:GWMeetingParts];
  NSMutableArray *items = [NSMutableArray array];
  const NSUInteger *indexes = [found bytes];
  for (NSUInteger i = 0; i < [found length] / sizeof(NSUInteger); i++) {
    [items addObject:[_items objectAtIndex:indexes[i]]];
  }
  return items;
}

/* An item's place for the reading order: the row, in which places may differ by a few
 * points, then the place in the row. */
typedef struct {
  CGFloat row, x;
  NSUInteger index;
} GWReadingEntry;

static int CompareReading(const void *a, const void *b)
{
  const GWReadingEntry *p = a, *q = b;
  if (p->row != q->row) {
    return p->row < q->row ? -1 : 1;
  }
  if (p->x != q->x) {
    return p->x < q->x ? -1 : 1;
  }
  return p->index < q->index ? -1 : (p->index > q->index ? 1 : 0);
}

/* Reading order: top row first, left to right.  Items on the plain grid are in it as they
 * are; other places are sorted once per layout, not per question (S-VIEW-425). */
- (NSArray *)displayedItems
{
  if (_virtual) {
    return _items;
  }
  if (_reading == nil) {
    NSUInteger count = [_items count];
    GWReadingEntry *entries = malloc((count + 1) * sizeof(GWReadingEntry));
    for (NSUInteger i = 0; i < count; i++) {
      entries[i] = (GWReadingEntry){ floor(_placePoints[i].y / 10), _placePoints[i].x, i };
    }
    qsort(entries, count, sizeof(GWReadingEntry), CompareReading);
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:count];
    _readingOrder = malloc((count + 1) * sizeof(NSUInteger));
    for (NSUInteger i = 0; i < count; i++) {
      _readingOrder[i] = entries[i].index;
      [ordered addObject:[_items objectAtIndex:entries[i].index]];
    }
    free(entries);
    _reading = ordered;
  }
  return _reading;
}

/* The arrow key target (S-CORE-065).  On the plain grid the answer lies in the rows next
 * to the item's own, so only those are looked at and no key costs more in a big folder
 * (S-VIEW-425); freely placed icons are all candidates. */
- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  if (item == nil) {
    /* The first arrow with nothing selected takes the top left (S-CORE-066). */
    return [[self displayedItems] firstObject];
  }
  NSUInteger index = [self indexOfItem:item];
  if (index == NSNotFound) {
    return nil;
  }
  /* Candidates in reading order, as a tie between two of them is settled by it. */
  NSArray *ordered = [self displayedItems];
  NSUInteger count = [ordered count], first = 0, last = count, from = index;
  if (_virtual) {
    NSUInteger columns = [_grid columns], row = index / columns;
    first = (row > 0 ? row - 1 : 0) * columns;
    last = MIN(count, (row + 2) * columns);
  }
  else {
    from = [ordered indexOfObjectIdenticalTo:[_items objectAtIndex:index]];
  }
  NSMutableArray *rects = [NSMutableArray arrayWithCapacity:last - first];
  for (NSUInteger i = first; i < last; i++) {
    NSRect icon, label;
    [self getIcon:&icon
            label:&label
        forCenter:[self centreAtIndex:_virtual ? i : _readingOrder[i]]
        labelSize:NSZeroSize];
    [rects addObject:[NSValue valueWithRect:icon]];
  }
  NSUInteger found = GWNearestRectInDirection(rects, from - first, direction);
  return found == NSNotFound ? nil : [ordered objectAtIndex:first + found];
}

- (void)scrollItemToVisible:(GWItem *)item
{
  [self scrollRectToVisible:NSInsetRect([self rectOfPart:GWItemPartWhole forItem:item], -4, -4)];
}

- (void)setFlyingPaths:(NSSet *)paths
{
  _flyingPaths = [paths copy];
  [self setNeedsDisplay:YES];
}

- (void)setShowsIconPreview:(BOOL)preview
{
  if (preview != _showsIconPreview) {
    _showsIconPreview = preview;
    [self setNeedsDisplay:YES];
  }
}

- (void)setBandRect:(NSRect)band
{
  /* The band alone changed: where it was and where it is are painted, not the view. */
  NSRect before = _band;
  _band = band;
  for (int i = 0; i < 2; i++) {
    NSRect rect = i == 0 ? before : band;
    if (!NSIsEmptyRect(rect)) {
      [self setNeedsDisplayInRect:NSInsetRect(rect, -2, -2)];
    }
  }
}

#pragma mark - Drawing

- (void)drawBackgroundInRect:(NSRect)rect
{
  [[NSColor whiteColor] set];
  NSRectFill(rect);
}

- (void)drawRect:(NSRect)dirty
{
  [self drawBackgroundInRect:dirty];
  BOOL active = [[self window] isKeyWindow];
  NSRect visible = [self visibleRect];
  /* Only the items near the dirty rect are looked at, not all of a big folder (S-VIEW-371).
   * An item paints past its icon and its name, so the ones that far outside the rect are
   * painted too: a strip a scroll brought into view gets all that shows in it (S-VIEW-438). */
  NSData *near = [self indexesMeeting:NSInsetRect(dirty, -PaintReach, -PaintReach)
                                 mode:GWMeetingWhole];
  const NSUInteger *indexes = [near bytes];
  NSMutableArray *onTop = [NSMutableArray array];
  for (NSUInteger n = 0; n < [near length] / sizeof(NSUInteger); n++) {
    GWItem *item = [_items objectAtIndex:indexes[n]];
    GWItemGeometry g = [self geometryAtIndex:indexes[n]];
    _paintCount++;
    /* What is painted of the item now, noted when all of it that shows is painted, so a
     * later change repaints the item only if it looks otherwise then (S-VIEW-422). */
    NSRect paint = [self paintRectAtIndex:indexes[n]];
    if (NSContainsRect(dirty, NSIntersectionRect(paint, visible))) {
      GWIconRecord *record = [self recordOfItem:item];
      record->_painted = paint;
      record->_look = [self lookOfItem:item];
      record->_isPainted = YES;
    }
    if ([_flyingPaths count] > 0 && [_flyingPaths containsObject:item.path]) {
      continue;
    }
    /* The folder a drag would drop into looks selected (S-CORE-116). */
    BOOL selected = [_collection isSelected:item] || item == _dropTarget;
    /* A cut item, and one in a running operation, is drawn dimmed (S-CORE-031, S-OPS-007a). */
    CGFloat fraction = item.dimmed ? GWDimmedFraction : 1.0;
    if (selected) {
      [[NSColor colorWithCalibratedWhite:0 alpha:0.15] set];
      [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(g.icon, -3, -3) xRadius:4
                                       yRadius:4] fill];
    }
    GWDrawImageUpright(GWIconForItemInLayout(self, item, _iconSize, _showsIconPreview), g.icon,
                       fraction);
    [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                inIconRect:g.icon
                                                   flipped:[self isFlipped]];
    /* A name being edited is under its field, which shows it on one line. */
    if (item == [_collection renamedItem]) {
      continue;
    }
    if ([self showsWholeName:item]) {
      [onTop addObject:item];
      continue;
    }
    [self drawNameOfItem:item inPlate:g.label selected:selected active:active];
  }
  /* A whole name covers its neighbours' names, so it is drawn after all of them, over the
   * background put back under its plate: no neighbour's letters show past its pill. */
  for (GWItem *item in onTop) {
    NSRect plate = [self rectOfPart:GWItemPartLabel forItem:item];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(plate);
    [self drawBackgroundInRect:plate];
    [NSGraphicsContext restoreGraphicsState];
    [self drawNameOfItem:item inPlate:plate selected:YES active:active];
  }
  GWDrawBand(_band);
}

#pragma mark - Names

/* The inks a line is drawn in. */
enum {
  InkSelected = 1,
  InkActive = 2,
  InkDimmed = 4,
  InkShadow = 8,
};

- (void)forgetTextLines
{
  [_lines[0] removeAllObjects];
  [_lines[1] removeAllObjects];
  [_inks removeAllObjects];
}

/* The attributes of a line in an ink, made once: font, colour and alignment. */
- (NSDictionary *)attributesOfInk:(NSUInteger)ink
{
  NSNumber *key = @(ink | (_lightNames ? 16 : 0));
  NSDictionary *attributes = [_inks objectForKey:key];
  if (attributes == nil) {
    NSColor *text = _lightNames ? [NSColor whiteColor] : [NSColor textColor];
    if (ink & InkSelected) {
      text = GWSelectionTextColor((ink & InkActive) != 0);
    }
    if (ink & InkDimmed) {
      text = GWDimmedTextColor(text);
    }
    if (ink & InkShadow) {
      text = [NSColor colorWithCalibratedWhite:0 alpha:(ink & InkDimmed) ? 0.2 : 0.5];
    }
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:_labelOnRight ? NSLeftTextAlignment : NSCenterTextAlignment];
    attributes = @{
      NSFontAttributeName : [[self textAttributes] objectForKey:NSFontAttributeName],
      NSForegroundColorAttributeName : text,
      NSParagraphStyleAttributeName : style
    };
    [_inks setObject:attributes forKey:key];
  }
  return attributes;
}

/* Whether text is laid out with screen fonts in the drawing at hand: as the toolkit decides
 * it for a string it draws, by the scale of the coordinates. */
static BOOL UsesScreenFonts(void)
{
  NSAffineTransformStruct t = [[GSCurrentContext() GSCurrentCTM] transformStruct];
  return t.m11 == 1.0 && t.m12 == 0.0 && t.m21 == 0.0 && fabs(t.m22) == 1.0;
}

/* The kept layout of line for a row and an ink, laid out when it is not the one kept. */
- (GWTextLine *)textLine:(NSString *)line inRoom:(NSSize)room ink:(NSUInteger)ink
{
  NSMutableDictionary *table = _lines[(ink & InkShadow) ? 1 : 0];
  GWTextLine *text = [table objectForKey:line];
  BOOL screenFonts = UsesScreenFonts();
  ink |= _lightNames ? 16 : 0;
  if (text == nil) {
    text = [[GWTextLine alloc] init];
    text->_storage = [[NSTextStorage alloc] init];
    text->_manager = [[NSLayoutManager alloc] init];
    [text->_storage addLayoutManager:text->_manager];
    text->_container = [[NSTextContainer alloc] initWithContainerSize:room];
    [text->_container setLineFragmentPadding:0];
    [text->_manager addTextContainer:text->_container];
    text->_ink = NSNotFound;
    [table setObject:text forKey:line];
  }
  if (text->_ink != ink || !NSEqualSizes(text->_room, room) || text->_screenFonts != screenFonts) {
    _lineCount++;
    [text->_storage beginEditing];
    [text->_storage replaceCharactersInRange:NSMakeRange(0, [text->_storage length])
                                  withString:line];
    if ([line length] > 0) {
      [text->_storage setAttributes:[self attributesOfInk:ink & ~(NSUInteger)16]
                              range:NSMakeRange(0, [line length])];
    }
    [text->_storage endEditing];
    [text->_container setContainerSize:room];
    [text->_manager setUsesScreenFonts:screenFonts];
    (void)[text->_manager glyphRangeForTextContainer:text->_container];
    text->_used = [text->_manager usedRectForTextContainer:text->_container];
    text->_ink = ink;
    text->_room = room;
    text->_screenFonts = screenFonts;
    text->_textWidth = -1;
  }
  return text;
}

/* Draws line in row the way the toolkit draws a string in a rect, from the layout kept for
 * it (S-VIEW-423).  A drawing that is not flipped, the drag picture's, is rare and left to
 * the toolkit. */
- (void)drawLine:(NSString *)line inRow:(NSRect)row ink:(NSUInteger)ink
{
  if (row.size.width <= 0 || row.size.height <= 0) {
    return;
  }
  if (![[NSView focusView] isFlipped]) {
    [line drawInRect:row withAttributes:[self attributesOfInk:ink]];
    return;
  }
  /* Text that starts at a fraction of a pixel comes out differently when a part of it is
   * clipped away, and a scroll paints the strip that came into view by itself: the row
   * starts on a whole pixel, so a name looks the same however it was painted (S-VIEW-438). */
  row.origin = [self centerScanRect:row].origin;
  GWTextLine *text = [self textLine:line inRoom:row.size ink:ink];
  /* Text that fits its row needs no clipping. */
  BOOL clip = !(text->_used.origin.x >= 0 && text->_used.origin.y <= 0 &&
                NSMaxX(text->_used) <= row.size.width && NSMaxY(text->_used) <= row.size.height);
  if (clip) {
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(row);
  }
  NSRange glyphs =
      [text->_manager glyphRangeForBoundingRect:NSMakeRect(0, 0, row.size.width, row.size.height)
                                inTextContainer:text->_container];
  [text->_manager drawBackgroundForGlyphRange:glyphs atPoint:row.origin];
  [text->_manager drawGlyphsForGlyphRange:glyphs atPoint:row.origin];
  if (clip) {
    [NSGraphicsContext restoreGraphicsState];
  }
}

/* The name of item under its icon, its lines in plate (S-VIEW-005). */
- (void)drawNameOfItem:(GWItem *)item
               inPlate:(NSRect)plate
              selected:(BOOL)selected
                active:(BOOL)active
{
  NSUInteger ink = (selected ? InkSelected : 0) | (selected && active ? InkActive : 0) |
                   (item.dimmed ? InkDimmed : 0);
  NSArray *lines =
      [self showsWholeName:item] ? @[ item.displayName ] : [self plateFor:item]->_lines;
  NSString *info = [self infoLineFor:item];
  if (info != nil) {
    lines = [lines arrayByAddingObject:info];
  }
  if (selected) {
    [self drawPillsBehind:lines in:plate active:active];
  }
  /* A light name is drawn over a dark copy one point lower: the toolkit
   * draws no shadow under text (S-DESK-025). */
  BOOL shadow = _lightNames && !selected;
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSString *line = [lines objectAtIndex:i];
    NSRect row = GWPlateTitleRect([self rowOfLine:i inPlate:plate]);
    if (shadow) {
      /* One point lower on the screen, whichever way y runs. */
      [self drawLine:line
               inRow:NSOffsetRect(row, 0, [[NSView focusView] isFlipped] ? 1 : -1)
                 ink:ink | InkShadow];
    }
    [self drawLine:line inRow:row ink:ink];
  }
}

/* The row of the index-th line of a name, counted from the top of plate in
 * the drawing at hand: the view's, flipped, or the drag picture's, which is
 * not (S-CORE-085). */
- (NSRect)rowOfLine:(NSUInteger)index inPlate:(NSRect)plate
{
  CGFloat height = [self lineHeight];
  CGFloat y = [[NSView focusView] isFlipped] ? NSMinY(plate) + index * height
                                             : NSMaxY(plate) - (index + 1) * height;
  return NSMakeRect(NSMinX(plate), y, NSWidth(plate), height);
}

/* The drag picture shows the names as they show selected (S-CORE-085). */
- (void)drawDragNameOfItem:(GWItem *)item inRect:(NSRect)rect
{
  [self drawNameOfItem:item inPlate:rect selected:YES active:YES];
}

/* The width of a line's text, measured once while the line is kept. */
- (CGFloat)widthOfLine:(NSString *)line
{
  GWTextLine *text = [_lines[0] objectForKey:line];
  if (text != nil && text->_textWidth >= 0) {
    return text->_textWidth;
  }
  CGFloat width = ceil([line sizeWithAttributes:[self textAttributes]].width);
  if (text != nil) {
    text->_textWidth = width;
  }
  return width;
}

/* One pill per line of the name, each as wide as its own text. */
- (void)drawPillsBehind:(NSArray *)lines in:(NSRect)plate active:(BOOL)active
{
  [GWSelectionColor(active) set];
  CGFloat height = [self lineHeight] + 2;
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSString *line = [lines objectAtIndex:i];
    CGFloat width = [self widthOfLine:line];
    CGFloat x = _labelOnRight ? NSMinX(GWPlateTitleRect(plate)) : NSMidX(plate) - width / 2;
    /* A point past the line's row above and below. */
    NSRect pill = NSMakeRect(x - PillPadding, NSMinY([self rowOfLine:i inPlate:plate]) - 1,
                             width + 2 * PillPadding, height);
    [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:height / 2 yRadius:height / 2] fill];
  }
}

#pragma mark - Pointer

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
}

/* The first click into a window that is not key selects at once
 * (S-CORE-056). */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  [_collection noteActivatingEvent:event];
  return YES;
}

- (void)mouseDown:(NSEvent *)event
{
  [[self window] makeFirstResponder:self];
  if ([event modifierFlags] & NSControlKeyMask) {
    [NSMenu popUpContextMenu:[self menuForEvent:event] withEvent:event forView:self];
    return;
  }
  _pressPoint = [self localPoint:event];
  _pressOnItem = [self itemAtPoint:_pressPoint] != nil;
  _dragStarted = NO;
  [_collection pressAt:_pressPoint clickCount:[event clickCount] modifiers:[event modifierFlags]];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint point = [self localPoint:event];
  if (_pressOnItem) {
    if (!_dragStarted && hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
      _dragStarted = YES;
      [self beginDragFrom:event];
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

- (void)beginDragFrom:(NSEvent *)event
{
  _dragOrigin = _pressPoint;
  GWItem *first = [[_collection selectedItems] firstObject];
  NSRect icon = [self rectOfPart:GWItemPartIcon forItem:first];
  [_collection beginDragFromView:self event:event imageAt:NSMakePoint(NSMinX(icon), NSMaxY(icon))];
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  /* Generic is what the toolkit leaves of the offer while Command is held. */
  return NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
}

/* A drag of icons onto the background of their own window moves them
 * there and runs no file operation (S-CORE-087).  Once the window sprang
 * open another folder for the drag, the view shows that folder and a drop
 * there moves the items into it (S-CORE-096). */
- (BOOL)isMoveInside:(id<NSDraggingInfo>)info point:(NSPoint)point
{
  NSString *folder = [_collection.owner collectionFolderPath];
  return [info draggingSource] == self &&
         [[_collection destinationAtPoint:point] isEqualToString:folder] &&
         GWDragStaysInFolder(
             [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType], folder);
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  if ([self isMoveInside:info point:point]) {
    return [_collection operationForMoveInside:info atPoint:point];
  }
  return [_collection operationForDrag:info atPoint:point];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [self draggingUpdated:info];
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
  [self setDropTargetItem:nil];
}

- (void)setDropTargetItem:(GWItem *)item
{
  if (item != _dropTarget) {
    _dropTarget = item;
    [self repaintChangedItems];
  }
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  if ([self isMoveInside:info point:point]) {
    [_collection.owner
        collectionMoveItems:[_collection selectedItems]
                         by:NSMakeSize(point.x - _dragOrigin.x, point.y - _dragOrigin.y)];
    return YES;
  }
  return [_collection performDrag:info atPoint:point];
}

/* Moves items by offset and stores their places (S-CORE-087).  In a view
 * kept arranged they go back to their places in the order. */
- (void)moveItems:(NSArray *)items by:(NSSize)offset
{
  /* The icons stay inside the view, all moved by the same amount
   * (S-CORE-087). */
  NSRect group = NSZeroRect;
  for (GWItem *item in items) {
    NSRect icon = [self rectOfPart:GWItemPartIcon forItem:item];
    group = NSIsEmptyRect(group) ? icon : NSUnionRect(group, icon);
  }
  offset = GWClampedGroupOffset(group, [self bounds], offset);
  NSMutableDictionary *stored = [[self shownPlaces] mutableCopy];
  for (GWItem *item in items) {
    NSPoint p = [[self placeOfItem:item] pointValue];
    p.x += offset.width;
    p.y += offset.height;
    [stored setObject:[NSValue valueWithPoint:p] forKey:item.name];
  }
  _storedPlaces = [stored copy];
  [self reloadItems];
  [_delegate iconLayoutDidMoveItems];
}

@end
