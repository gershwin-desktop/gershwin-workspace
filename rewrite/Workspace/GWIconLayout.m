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

/* What the placed geometry of the shown items was made from.  A layout holds
 * the rectangles of all its items so a redraw or a hit test touches only the few
 * near the point, not every item of a big folder (S-VIEW-371). */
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

/* What the rectangles depend on; places only change in a reload, which
 * always rebuilds them. */
static BOOL SameGeometryInputs(const GWLayoutInputs *a, const GWLayoutInputs *b)
{
  return a->items == b->items && a->iconSize == b->iconSize && a->textSize == b->textSize &&
         a->plateWidth == b->plateWidth && a->mode == b->mode &&
         a->labelOnRight == b->labelOnRight && a->wideCells == b->wideCells &&
         a->showInfo == b->showInfo && a->wraps == b->wraps;
}

/* What the size of a name plate depends on. */
static BOOL SameLabelInputs(const GWLayoutInputs *a, const GWLayoutInputs *b)
{
  return a->items == b->items && a->textSize == b->textSize && a->plateWidth == b->plateWidth &&
         a->mode == b->mode && a->showInfo == b->showInfo && a->wraps == b->wraps;
}

typedef struct {
  NSRect icon, label, whole;
} GWItemGeometry;

/* How an item must meet what is asked for: its icon or plate holds the point, its icon or
 * plate meets the rect, or the whole of both meets the rect. */
typedef NS_ENUM(NSInteger, GWMeeting) { GWMeetingPoint, GWMeetingParts, GWMeetingWhole };

/* An item's index, by the top of its rectangle. */
typedef struct {
  CGFloat top;
  NSUInteger index;
} GWRowEntry;

static int CompareRows(const void *a, const void *b)
{
  CGFloat x = ((const GWRowEntry *)a)->top, y = ((const GWRowEntry *)b)->top;
  return x < y ? -1 : (x > y ? 1 : 0);
}

static int CompareIndexes(const void *a, const void *b)
{
  NSUInteger x = *(const NSUInteger *)a, y = *(const NSUInteger *)b;
  return x < y ? -1 : (x > y ? 1 : 0);
}

@implementation GWIconLayout {
  GWIconGrid *_grid;
  NSArray *_items;
  /* The place of each item of _items, as shown; plain points, so a resize step of a big
   * folder makes no object per item. */
  NSPoint *_placePoints;
  /* Whether each place is one the user chose rather than a grid cell: only those may lie
   * past the right edge and widen the view (S-VIEW-342). */
  BOOL *_freePlaces;
  NSUInteger _placeCount;
  NSDictionary *_places; /* identity -> NSValue, made when first asked for */
  /* Shown name -> GWPlate, measured once (S-VIEW-026): measuring text is
   * the dearest part of laying out a big folder, and every hit test and
   * redraw asks for the plate again. */
  NSMutableDictionary *_plates;
  /* Identity -> @[modification date, size text or NSNull], so the file
   * head is read once per version of a file, not at every redraw
   * (S-VIEW-008). */
  NSMutableDictionary *_imageSizes;
  CGFloat _platesTextSize;
  CGFloat _platesWidth;
  BOOL _platesWrap;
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
  NSArray *_reloadedItems, *_geometryItems, *_labelItems;
  NSDictionary *_reloadedStored;
  /* Per item, in the order of _items (S-VIEW-371). */
  GWItemGeometry *_geometry;
  NSSize *_labelSizes;
  GWRowEntry *_rows;
  NSUInteger _rowCount;
  NSUInteger _geometryCount;
  CGFloat _tallest;
  GWLayoutInputs _geometryInputs;
  GWLayoutInputs _labelInputs;
  BOOL _hasGeometry;
  BOOL _hasLabels;
  /* Counted for the tests: relayouts, plates measured, rectangles examined. */
  NSUInteger _reloadCount;
  NSUInteger _measureCount;
  NSUInteger _testCount;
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
    _imageSizes = [NSMutableDictionary dictionary];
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
  }
  return self;
}

/* Long names on one or two lines show at once in every shown view, the
 * desktop's included (S-PREF-104). */
- (void)settingDidChange:(NSNotification *)note
{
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
  free(_geometry);
  free(_labelSizes);
  free(_rows);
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
  if (superview != nil) {
    [superview setPostsFrameChangedNotifications:YES];
    [center addObserver:self
               selector:@selector(holderFrameDidChange:)
                   name:NSViewFrameDidChangeNotification
                 object:superview];
  }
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

- (void)decorationDidLoad
{
  [self setNeedsDisplay:YES];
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
  return _labelOnRight || [[GWSettings sharedSettings] wrapsIconLabels];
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

- (NSString *)infoLineFor:(GWItem *)item
{
  if (!_showItemInfo) {
    return nil;
  }
  if (item.kind == GWItemKindFolder) {
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:item.path
                                                                         error:NULL];
    return GWItemCountText([names count]);
  }
  return item.kind == GWItemKindFile ? [self pixelSizeTextFor:item] : nil;
}

/* "1,920 x 1,080" (with a multiplication sign and the locale's grouping)
 * for a picture whose head says its size; nil for any other file. */
- (NSString *)pixelSizeTextFor:(GWItem *)item
{
  NSArray *known = [_imageSizes objectForKey:item.identity];
  if (known == nil || ![[known objectAtIndex:0] isEqual:item.modificationDate]) {
    NSString *text = nil;
    NSFileHandle *file = GWRegularFileHandle(item.path);
    NSUInteger width = 0, height = 0;
    if (GWImageHeadSize([file readDataOfLength:64 * 1024], &width, &height)) {
      NSNumberFormatterStyle style = NSNumberFormatterDecimalStyle;
      text = [NSString stringWithFormat:@"%@ \u00D7 %@",
                                        [NSNumberFormatter localizedStringFromNumber:@(width)
                                                                         numberStyle:style],
                                        [NSNumberFormatter localizedStringFromNumber:@(height)
                                                                         numberStyle:style]];
    }
    known = @[ item.modificationDate ?: [NSNull null], text ?: [NSNull null] ];
    [_imageSizes setObject:known forKey:item.identity];
  }
  NSString *text = [known objectAtIndex:1];
  return [text isKindOfClass:[NSString class]] ? text : nil;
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
  [self setNeedsDisplay:YES];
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

/* The extent the items need: the grid fits the room it was laid out for, if only one
 * column wide, and only icons the user placed reach past its right edge (S-VIEW-342). */
- (NSSize)contentSize
{
  NSSize content = NSMakeSize(_grid.cellWidth + 2 * Margin, 0);
  for (NSUInteger i = 0; i < _geometryCount; i++) {
    NSRect whole = _geometry[i].whole;
    if (NSEqualRects(whole, NSZeroRect)) {
      continue;
    }
    if (i < _placeCount && _freePlaces[i]) {
      content.width = MAX(content.width, NSMaxX(whole) + Margin);
    }
    content.height = MAX(content.height, NSMaxY(whole) + Margin);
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

/* Places the items for the room in _visible and brings their rectangles up to date. */
- (void)placeItemsKeepingRequests:(BOOL)keep
{
  _reloadCount++;
  _items = [_collection.items copy] ?: @[];
  if (!keep) {
    /* Requests from before the reload are stale; the folder follows in bulk (S-CORE-027). */
    [[GWDecorationQueue sharedQueue] cancelClient:self];
    for (GWItem *item in _items) {
      [[GWDecorationQueue sharedQueue] requestItem:item forClient:self urgent:NO];
    }
  }
  [self updateGrid];
  if (!keep) {
    NSMutableDictionary *stored = [_storedPlaces mutableCopy];
    /* A place that was only expected for a name ends with the item that took it, so a file
     * made later under that name is placed fresh (Q-A-0182); folder places stay. */
    NSMutableSet *gone = [_promoted mutableCopy];
    for (GWItem *item in _items) {
      [gone removeObject:item.name];
    }
    [stored removeObjectsForKeys:[gone allObjects]];
    [_promoted minusSet:gone];
    for (GWItem *item in _items) {
      NSValue *expected = [_expected objectForKey:item.name];
      if (expected != nil) {
        [stored setObject:expected forKey:item.name];
        [_expected removeObjectForKey:item.name];
        [_promoted addObject:item.name];
      }
    }
    _storedPlaces = [stored copy];
  }
  NSUInteger count = [_items count];
  /* Most folders have no stored place at all; then the grid is asked without any. */
  NSPoint *wanted = NULL;
  if ([_storedPlaces count] > 0) {
    wanted = malloc((count + 1) * sizeof(NSPoint));
    for (NSUInteger i = 0; i < count; i++) {
      NSValue *stored = [_storedPlaces objectForKey:[[_items objectAtIndex:i] name]];
      NSValue *usable = stored != nil ? [self usablePlaceForStored:stored] : nil;
      wanted[i] = usable != nil ? [usable pointValue] : NSMakePoint(-1, -1);
    }
  }
  free(_placePoints);
  _placePoints = malloc((count + 1) * sizeof(NSPoint));
  _placeCount = count;
  [_grid getPlaces:_placePoints forStoredPoints:wanted count:count];
  free(_freePlaces);
  _freePlaces = calloc(count + 1, sizeof(BOOL));
  for (NSUInteger i = 0; wanted != NULL && !_arranged && !_snapToGrid && i < count; i++) {
    _freePlaces[i] = wanted[i].x >= 0 && NSEqualPoints(wanted[i], _placePoints[i]);
  }
  free(wanted);
  /* The lookup by identity is made only when something asks for one item's place: a resize
   * step needs the places in order alone. */
  _places = nil;
  /* The rectangles follow the places; the plates are measured again only when what they
   * depend on changed. */
  _hasGeometry = NO;
  [self refreshGeometry];
}

#pragma mark - Geometry

/* Where an item is shown, nil when it is not one of the shown items. */
- (NSValue *)placeOfItem:(GWItem *)item
{
  if (_places == nil) {
    NSMutableDictionary *byIdentity = [NSMutableDictionary dictionaryWithCapacity:[_items count]];
    for (NSUInteger i = 0; i < [_items count] && i < _placeCount; i++) {
      [byIdentity setObject:[NSValue valueWithPoint:_placePoints[i]]
                     forKey:[[_items objectAtIndex:i] identity]];
    }
    _places = byIdentity;
  }
  return [_places objectForKey:item.identity];
}

/* The size of an item's name plate with its info line. */
- (NSSize)labelSizeForItem:(GWItem *)item
{
  _measureCount++;
  GWPlate *plate = [self plateFor:item];
  CGFloat width = ceil(plate->_width) + 2 * GWPlateTitleMargin;
  CGFloat height = [plate->_lines count] * [self lineHeight] +
                   ([self infoLineFor:item] != nil ? [self lineHeight] : 0);
  return NSMakeSize(width, height);
}

/* The icon and the plate of an item at a place; the one rule for the cache and for a single
 * item. */
- (void)getIcon:(NSRect *)icon label:(NSRect *)label forCenter:(NSPoint)c labelSize:(NSSize)size
{
  *icon = NSMakeRect(c.x - _iconSize / 2, c.y - _iconSize / 2, _iconSize, _iconSize);
  *label =
      _labelOnRight
          ? NSMakeRect(NSMaxX(*icon) + 4, c.y - size.height / 2, size.width, size.height)
          : NSMakeRect(c.x - size.width / 2, NSMaxY(*icon) + (_wideCells ? WidePlateGap : PlateGap),
                       size.width, size.height);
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

/* Brings the rectangles of all items up to date with what they depend on. */
- (void)refreshGeometry
{
  GWLayoutInputs now = [self currentInputsForItems:_items];
  if (_hasGeometry && SameGeometryInputs(&now, &_geometryInputs)) {
    return;
  }
  NSUInteger count = [_items count];
  if (!_hasLabels || !SameLabelInputs(&now, &_labelInputs) || _geometryCount != count) {
    free(_labelSizes);
    _labelSizes = calloc(count + 1, sizeof(NSSize));
    for (NSUInteger i = 0; i < count; i++) {
      _labelSizes[i] = [self labelSizeForItem:[_items objectAtIndex:i]];
    }
    _labelInputs = now;
    _labelItems = _items;
    _hasLabels = YES;
  }
  free(_geometry);
  free(_rows);
  _geometry = calloc(count + 1, sizeof(GWItemGeometry));
  _rows = calloc(count + 1, sizeof(GWRowEntry));
  _geometryCount = count;
  _rowCount = 0;
  _tallest = 0;
  BOOL sorted = YES;
  for (NSUInteger i = 0; i < count; i++) {
    if (i >= _placeCount) {
      continue;
    }
    GWItemGeometry *g = &_geometry[i];
    [self getIcon:&g->icon label:&g->label forCenter:_placePoints[i] labelSize:_labelSizes[i]];
    g->whole = NSUnionRect(g->icon, g->label);
    _tallest = MAX(_tallest, NSHeight(g->whole));
    if (_rowCount > 0 && g->whole.origin.y < _rows[_rowCount - 1].top) {
      sorted = NO;
    }
    _rows[_rowCount].top = g->whole.origin.y;
    _rows[_rowCount].index = i;
    _rowCount++;
  }
  /* A grid is laid out in reading order already; only free places need the sort. */
  if (!sorted) {
    qsort(_rows, _rowCount, sizeof(GWRowEntry), CompareRows);
  }
  _geometryInputs = now;
  _geometryItems = _items;
  _hasGeometry = YES;
}

/* The indexes of the items whose icon or plate meets rect, in item order; only the rows
 * the rect reaches are looked at (S-VIEW-371). */
- (NSMutableData *)indexesMeeting:(NSRect)rect mode:(GWMeeting)mode
{
  [self refreshGeometry];
  NSMutableData *found = [NSMutableData data];
  CGFloat low = NSMinY(rect) - _tallest, high = NSMaxY(rect);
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
  for (NSUInteger r = start; r < _rowCount && _rows[r].top <= high; r++) {
    _testCount++;
    NSUInteger i = _rows[r].index;
    const GWItemGeometry *g = &_geometry[i];
    NSRect label = [self shownLabelOfItem:[_items objectAtIndex:i] measured:g->label];
    BOOL hit;
    switch (mode) {
      case GWMeetingPoint:
        hit = NSPointInRect(rect.origin, g->icon) || NSPointInRect(rect.origin, label);
        break;
      case GWMeetingWhole:
        hit = NSIntersectsRect(rect, NSUnionRect(g->whole, label));
        break;
      default:
        hit = NSIntersectsRect(rect, g->icon) || NSIntersectsRect(rect, label);
        break;
    }
    if (hit) {
      [found appendBytes:&i length:sizeof(i)];
    }
  }
  qsort([found mutableBytes], [found length] / sizeof(NSUInteger), sizeof(NSUInteger),
        CompareIndexes);
  return found;
}

- (void)refreshSelection
{
  [self setNeedsDisplay:YES];
}

- (NSDictionary *)shownPlaces
{
  NSMutableDictionary *shown = [NSMutableDictionary dictionary];
  for (GWItem *item in _items) {
    NSValue *place = [self placeOfItem:item];
    if (place != nil) {
      [shown setObject:place forKey:item.name];
    }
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
  NSValue *place = [self placeOfItem:item];
  if (place == nil) {
    return NSZeroRect;
  }
  NSRect icon, label;
  [self getIcon:&icon
          label:&label
      forCenter:[place pointValue]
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

- (NSArray *)displayedItems
{
  /* Reading order: top row first, left to right; places on one row may
   * differ by a few points. */
  return [_items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
    NSPoint pa = [[self placeOfItem:a] pointValue];
    NSPoint pb = [[self placeOfItem:b] pointValue];
    CGFloat rowA = floor(pa.y / 10), rowB = floor(pb.y / 10);
    if (rowA != rowB) {
      return rowA < rowB ? NSOrderedAscending : NSOrderedDescending;
    }
    if (pa.x != pb.x) {
      return pa.x < pb.x ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSOrderedSame;
  }];
}

- (GWItem *)itemInDirection:(GWDirection)direction from:(GWItem *)item
{
  NSArray *ordered = [self displayedItems];
  if (item == nil) {
    /* The first arrow with nothing selected takes the top left (S-CORE-066). */
    return [ordered firstObject];
  }
  NSMutableArray *rects = [NSMutableArray arrayWithCapacity:[ordered count]];
  for (GWItem *each in ordered) {
    [rects addObject:[NSValue valueWithRect:[self rectOfPart:GWItemPartIcon forItem:each]]];
  }
  NSUInteger index = GWNearestRectInDirection(rects, [ordered indexOfObject:item], direction);
  return index == NSNotFound ? nil : [ordered objectAtIndex:index];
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
  _band = band;
  [self setNeedsDisplay:YES];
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
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:_labelOnRight ? NSLeftTextAlignment : NSCenterTextAlignment];
  BOOL active = [[self window] isKeyWindow];
  /* Only the items near the dirty rect are looked at, not all of a big folder (S-VIEW-371). */
  NSData *near = [self indexesMeeting:dirty mode:GWMeetingWhole];
  const NSUInteger *indexes = [near bytes];
  NSMutableArray *onTop = [NSMutableArray array];
  for (NSUInteger n = 0; n < [near length] / sizeof(NSUInteger); n++) {
    GWItem *item = [_items objectAtIndex:indexes[n]];
    if ([_flyingPaths containsObject:item.path]) {
      continue;
    }
    /* The folder a drag would drop into looks selected (S-CORE-116). */
    BOOL selected = [_collection isSelected:item] || item == _dropTarget;
    /* A cut item, and one in a running operation, is drawn dimmed (S-CORE-031, S-OPS-007a). */
    CGFloat fraction = item.dimmed ? GWDimmedFraction : 1.0;
    NSRect icon = _geometry[indexes[n]].icon;
    if (selected) {
      [[NSColor colorWithCalibratedWhite:0 alpha:0.15] set];
      [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(icon, -3, -3) xRadius:4 yRadius:4] fill];
    }
    GWDrawImageUpright(GWIconForItemInLayout(self, item, _iconSize, _showsIconPreview), icon,
                       fraction);
    [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                inIconRect:icon
                                                   flipped:[self isFlipped]];
    /* A name being edited is under its field, which shows it on one line. */
    if (item == [_collection renamedItem]) {
      continue;
    }
    if ([self showsWholeName:item]) {
      [onTop addObject:item];
      continue;
    }
    [self drawNameOfItem:item
                 inPlate:_geometry[indexes[n]].label
                selected:selected
                  active:active
               alignment:centred];
  }
  /* A whole name covers its neighbours' names, so it is drawn after all of them, over the
   * background put back under its plate: no neighbour's letters show past its pill. */
  for (GWItem *item in onTop) {
    NSRect plate = [self rectOfPart:GWItemPartLabel forItem:item];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(plate);
    [self drawBackgroundInRect:plate];
    [NSGraphicsContext restoreGraphicsState];
    [self drawNameOfItem:item inPlate:plate selected:YES active:active alignment:centred];
  }
  GWDrawBand(_band);
}

/* The name of item under its icon, its lines in plate (S-VIEW-005). */
- (void)drawNameOfItem:(GWItem *)item
               inPlate:(NSRect)plate
              selected:(BOOL)selected
                active:(BOOL)active
             alignment:(NSParagraphStyle *)centred
{
  NSColor *text = _lightNames ? [NSColor whiteColor] : [NSColor textColor];
  if (selected) {
    text = GWSelectionTextColor(active);
  }
  if (item.dimmed) {
    text = GWDimmedTextColor(text);
  }
  NSDictionary *attributes = @{
    NSFontAttributeName : [[self textAttributes] objectForKey:NSFontAttributeName],
    NSForegroundColorAttributeName : text,
    NSParagraphStyleAttributeName : centred
  };
  NSMutableArray *lines = [self showsWholeName:item]
                              ? [NSMutableArray arrayWithObject:item.displayName]
                              : [[self plateFor:item]->_lines mutableCopy];
  NSString *info = [self infoLineFor:item];
  if (info != nil) {
    [lines addObject:info];
  }
  if (selected) {
    [self drawPillsBehind:lines in:plate active:active];
  }
  /* A light name is drawn over a dark copy one point lower: the toolkit
   * draws no shadow under text (S-DESK-025). */
  NSMutableDictionary *shadow = nil;
  if (_lightNames && !selected) {
    shadow = [attributes mutableCopy];
    [shadow setObject:[NSColor colorWithCalibratedWhite:0 alpha:item.dimmed ? 0.2 : 0.5]
               forKey:NSForegroundColorAttributeName];
  }
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSString *line = [lines objectAtIndex:i];
    NSRect row = GWPlateTitleRect([self rowOfLine:i inPlate:plate]);
    if (shadow != nil) {
      /* One point lower on the screen, whichever way y runs. */
      [line drawInRect:NSOffsetRect(row, 0, [[NSView focusView] isFlipped] ? 1 : -1)
          withAttributes:shadow];
    }
    [line drawInRect:row withAttributes:attributes];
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
  NSMutableParagraphStyle *centred = [[NSMutableParagraphStyle alloc] init];
  [centred setAlignment:_labelOnRight ? NSLeftTextAlignment : NSCenterTextAlignment];
  [self drawNameOfItem:item inPlate:rect selected:YES active:YES alignment:centred];
}

/* One pill per line of the name, each as wide as its own text. */
- (void)drawPillsBehind:(NSArray *)lines in:(NSRect)plate active:(BOOL)active
{
  [GWSelectionColor(active) set];
  CGFloat height = [self lineHeight] + 2;
  for (NSUInteger i = 0; i < [lines count]; i++) {
    NSString *line = [lines objectAtIndex:i];
    CGFloat width = ceil([line sizeWithAttributes:[self textAttributes]].width);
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
    [self setNeedsDisplay:YES];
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
    NSPoint p = [[self placeOfItem:item] pointValue];
    NSRect icon = NSMakeRect(p.x - _iconSize / 2, p.y - _iconSize / 2, _iconSize, _iconSize);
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
