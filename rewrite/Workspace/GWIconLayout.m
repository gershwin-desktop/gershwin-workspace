/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWIconLayout.h"
#import "GWAliasCommands.h"
#import "GWAppImageIcons.h"
#import "GWCustomIcons.h"
#import "GWExtensionsManager.h"
#import "GWItemCollectionController.h"
#import "GWLabelDot.h"
#import "GWThumbnails.h"

static const CGFloat Margin = 8;
static const CGFloat IconTop = 4;
static const CGFloat PlateGap = 3;
/* Wide cells start further in from the left and top edges (S-VIEW-001). */
static const CGFloat WideCellIndent = 16;
static const CGFloat WideCellTop = 8;
static const CGFloat WidePlateGap = 5;
static const CGFloat DragThreshold = 3;

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return GWIconForItemShowingPreview(item, size, YES);
}

/* The picture that needs no decoration: what the system gives the type. */
static NSImage *TypeIconForItem(GWItem *item, CGFloat size)
{
  static NSCache *cache;
  if (cache == nil) {
    cache = GWThemedIconCache(1024);
  }
  NSString *token = GWIconCacheToken(item.path, item.kind == GWItemKindFolder);
  NSString *key = [NSString stringWithFormat:@"%d:%@:%d", (int)item.kind, token, (int)size];
  if ([item conformsToProtocol:@protocol(GWItemPicture)]) {
    key = [NSString stringWithFormat:@"picture:%@:%d", item.path, (int)size];
  }
  NSImage *image = [cache objectForKey:key];
  if (image == nil) {
    image = [item conformsToProtocol:@protocol(GWItemPicture)]
                ? [[(id<GWItemPicture>)item itemPicture] copy]
                : [[[NSWorkspace sharedWorkspace] iconForFile:item.path] copy];
    if (image == nil) {
      return nil;
    }
    [image setSize:NSMakeSize(size, size)];
    [cache setObject:image forKey:key];
  }
  return image;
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
  NSImage *bare = BareIconForItem(item, size, preview);
  if (item.label == GWLabelNone || bare == nil) {
    return bare;
  }
  /* The picture with its label dot, made once.  The key holds the label, and the entry the bare
   * picture it was made from, so a picture that changed (a thumbnail arriving) is composed
   * again. */
  static NSCache *marked;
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

/* A name broken onto at most two lines (S-VIEW-024): after the last space,
 * hyphen or underscore that keeps the first line within width, else as
 * many characters as fit; a cut second line ends in an ellipsis. */
static NSArray *PlateLines(NSString *name, NSDictionary *attributes, CGFloat width, CGFloat *widest)
{
  CGFloat whole = [name sizeWithAttributes:attributes].width;
  if (whole <= width) {
    /* The common case is measured once only. */
    *widest = whole;
    return @[ name ];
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
  NSString *rest = [name substringFromIndex:cut];
  if ([rest sizeWithAttributes:attributes].width > width) {
    NSString *ellipsis = [NSString stringWithFormat:@"%C", (unichar)0x2026];
    while ([rest length] > 1 &&
           [[rest stringByAppendingString:ellipsis] sizeWithAttributes:attributes].width > width) {
      rest = [rest substringToIndex:[rest length] - 1];
    }
    /* No space stands before the ellipsis. */
    rest = [[rest stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
        stringByAppendingString:ellipsis];
  }
  *widest =
      MAX([first sizeWithAttributes:attributes].width, [rest sizeWithAttributes:attributes].width);
  return @[ first, rest ];
}

/* A name plate as measured: its lines and the width of the widest. */
@interface GWPlate : NSObject {
@public
  NSArray *_lines;
  CGFloat _width;
}
@end

@implementation GWPlate
@end

@implementation GWIconLayout {
  GWIconGrid *_grid;
  NSArray *_items;
  NSMutableDictionary *_places; /* identity -> NSValue, as shown */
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
  NSDictionary *_textAttributes;
  NSMutableDictionary *_expected; /* name -> NSValue */
  NSMutableSet *_promoted;        /* names whose stored place came from _expected */
  NSSize _visible;
  NSRect _band;
  NSPoint _pressPoint;
  BOOL _pressOnItem;
  BOOL _dragStarted;
  NSPoint _dragOrigin;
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
    _places = [NSMutableDictionary dictionary];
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
  }
  return self;
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

/* The scroll view does not always pass a resize on to its document view,
 * so the view follows the frame of its own holder (S-VIEW-040, Q-A-0240).
 * A change the viewer already tiled for is not laid out again. */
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
  /* Below the icon a long name may widen its plate to twice the cell, the title margins
   * included (S-VIEW-025, S-VIEW-023); packing stays at the cell width. */
  CGFloat padding = 2 * GWPlateTitleMargin;
  return _labelOnRight ? MAX(_iconSize * 2, 120) - padding : 2 * _grid.cellWidth - padding;
}

/* The pitch holds the icon, a two-line plate and the info line at every
 * text size (S-VIEW-002). */
- (void)updateGrid
{
  CGFloat lines = 2 + (_showItemInfo ? 1 : 0);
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
  if (_platesTextSize != _textSize || _platesWidth != width) {
    [_plates removeAllObjects];
    _platesTextSize = _textSize;
    _platesWidth = width;
  }
  NSString *name = item.displayName;
  GWPlate *plate = [_plates objectForKey:name];
  if (plate == nil) {
    NSDictionary *attributes = [self textAttributes];
    plate = [[GWPlate alloc] init];
    plate->_lines = PlateLines(name, attributes, width, &plate->_width);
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

- (void)tileForVisibleSize:(NSSize)size
{
  _visible = size;
  [self reloadItems];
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
  _items = [_collection.items copy] ?: @[];
  /* Requests from before the reload are stale; the folder follows in bulk (S-CORE-027). */
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  for (GWItem *item in _items) {
    [[GWDecorationQueue sharedQueue] requestItem:item forClient:self urgent:NO];
  }
  [self updateGrid];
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
  NSMutableArray *wanted = [NSMutableArray arrayWithCapacity:[_items count]];
  for (GWItem *item in _items) {
    NSValue *stored = [_storedPlaces objectForKey:item.name];
    [wanted addObject:(stored != nil ? [self usablePlaceForStored:stored] : nil) ?: [NSNull null]];
  }
  NSArray *places = [_grid placesForStoredPlaces:wanted];
  [_places removeAllObjects];
  NSSize content = NSMakeSize(_visible.width, _visible.height);
  for (NSUInteger i = 0; i < [_items count]; i++) {
    GWItem *item = [_items objectAtIndex:i];
    [_places setObject:[places objectAtIndex:i] forKey:item.identity];
    NSRect whole = [self rectOfPart:GWItemPartWhole forItem:item];
    content.width = MAX(content.width, NSMaxX(whole) + Margin);
    content.height = MAX(content.height, NSMaxY(whole) + Margin);
  }
  /* An icon view that can never need a horizontal scroller shows none
   * (S-VIEW-342): only icons placed by hand widen it. */
  [self setFrameSize:NSMakeSize(GWDocumentExtent(content.width, _visible.width),
                                GWDocumentExtent(content.height, _visible.height))];
  [self setNeedsDisplay:YES];
}

- (void)refreshSelection
{
  [self setNeedsDisplay:YES];
}

- (NSDictionary *)shownPlaces
{
  NSMutableDictionary *shown = [NSMutableDictionary dictionary];
  for (GWItem *item in _items) {
    NSValue *place = [_places objectForKey:item.identity];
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
  NSValue *place = [_places objectForKey:item.identity];
  if (place == nil) {
    return NSZeroRect;
  }
  NSPoint c = [place pointValue];
  NSRect icon = NSMakeRect(c.x - _iconSize / 2, c.y - _iconSize / 2, _iconSize, _iconSize);
  if (part == GWItemPartIcon) {
    return icon;
  }
  GWPlate *plate = [self plateFor:item];
  CGFloat width = ceil(plate->_width) + 2 * GWPlateTitleMargin;
  CGFloat height = [plate->_lines count] * [self lineHeight] +
                   ([self infoLineFor:item] != nil ? [self lineHeight] : 0);
  NSRect label = _labelOnRight ? NSMakeRect(NSMaxX(icon) + 4, c.y - height / 2, width, height)
                               : NSMakeRect(c.x - width / 2,
                                            NSMaxY(icon) + (_wideCells ? WidePlateGap : PlateGap),
                                            width, height);
  if (part == GWItemPartLabel) {
    return label;
  }
  return NSUnionRect(icon, label);
}

- (GWItem *)itemAtPoint:(NSPoint)point
{
  for (GWItem *item in [_items reverseObjectEnumerator]) {
    if (NSPointInRect(point, [self rectOfPart:GWItemPartIcon forItem:item]) ||
        NSPointInRect(point, [self rectOfPart:GWItemPartLabel forItem:item])) {
      return item;
    }
  }
  return nil;
}

- (NSArray *)itemsInRect:(NSRect)rect
{
  NSMutableArray *found = [NSMutableArray array];
  for (GWItem *item in _items) {
    if (NSIntersectsRect(rect, [self rectOfPart:GWItemPartIcon forItem:item]) ||
        NSIntersectsRect(rect, [self rectOfPart:GWItemPartLabel forItem:item])) {
      [found addObject:item];
    }
  }
  return found;
}

- (NSArray *)displayedItems
{
  /* Reading order: top row first, left to right; places on one row may
   * differ by a few points. */
  return [_items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
    NSPoint pa = [[self->_places objectForKey:a.identity] pointValue];
    NSPoint pb = [[self->_places objectForKey:b.identity] pointValue];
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
  NSShadow *nameShadow = nil;
  if (_lightNames) {
    nameShadow = [[NSShadow alloc] init];
    [nameShadow setShadowColor:[NSColor colorWithCalibratedWhite:0 alpha:0.8]];
    [nameShadow setShadowOffset:NSMakeSize(1, -1)];
    [nameShadow setShadowBlurRadius:2];
  }
  for (GWItem *item in _items) {
    NSRect whole = [self rectOfPart:GWItemPartWhole forItem:item];
    if (!NSIntersectsRect(whole, dirty) || [_flyingPaths containsObject:item.path]) {
      continue;
    }
    BOOL selected = [_collection isSelected:item];
    /* A cut item is drawn dimmed (S-CORE-031). */
    CGFloat fraction = item.cut ? 0.4 : 1.0;
    NSRect icon = [self rectOfPart:GWItemPartIcon forItem:item];
    if (selected) {
      [[NSColor colorWithCalibratedWhite:0 alpha:0.15] set];
      NSRectFillUsingOperation(NSInsetRect(icon, -3, -3), NSCompositeSourceOver);
    }
    GWDrawImageUpright(GWIconForItemInLayout(self, item, _iconSize, _showsIconPreview), icon,
                       fraction);
    [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                inIconRect:icon
                                                   flipped:[self isFlipped]];
    NSRect plate = [self rectOfPart:GWItemPartLabel forItem:item];
    NSColor *text = _lightNames ? [NSColor whiteColor] : [NSColor textColor];
    if (selected) {
      /* An inactive window keeps its selection in grey (S-CORE-054). */
      [(active ? [NSColor selectedTextBackgroundColor] : [NSColor lightGrayColor]) set];
      [[NSBezierPath bezierPathWithRoundedRect:plate xRadius:4 yRadius:4] fill];
      text = active ? [NSColor selectedTextColor] : [NSColor textColor];
    }
    if (item.cut) {
      text = [text colorWithAlphaComponent:0.4];
    }
    NSDictionary *attributes = @{
      NSFontAttributeName : [[self textAttributes] objectForKey:NSFontAttributeName],
      NSForegroundColorAttributeName : text,
      NSParagraphStyleAttributeName : centred
    };
    CGFloat y = NSMinY(plate);
    NSMutableArray *lines = [[self plateFor:item]->_lines mutableCopy];
    NSString *info = [self infoLineFor:item];
    if (info != nil) {
      [lines addObject:info];
    }
    [NSGraphicsContext saveGraphicsState];
    if (_lightNames && !selected) {
      [nameShadow set];
    }
    for (NSString *line in lines) {
      NSRect row = NSMakeRect(NSMinX(plate), y, NSWidth(plate), [self lineHeight]);
      [line drawInRect:GWPlateTitleRect(row) withAttributes:attributes];
      y += [self lineHeight];
    }
    [NSGraphicsContext restoreGraphicsState];
  }
  if (!NSIsEmptyRect(_band)) {
    [[NSColor colorWithCalibratedRed:0.3 green:0.5 blue:0.9 alpha:0.2] set];
    NSRectFillUsingOperation(_band, NSCompositeSourceOver);
    [[NSColor colorWithCalibratedRed:0.3 green:0.5 blue:0.9 alpha:0.8] set];
    NSFrameRect(_band);
  }
}

#pragma mark - Pointer

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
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

- (void)beginDragFrom:(NSEvent *)event
{
  _dragOrigin = _pressPoint;
  GWItem *first = [[_collection selectedItems] firstObject];
  NSRect icon = [self rectOfPart:GWItemPartIcon forItem:first];
  [_collection beginDragFromView:self event:event imageAt:NSMakePoint(NSMinX(icon), NSMaxY(icon))];
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
  return NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink;
}

/* A drag of icons onto the background of their own window moves them
 * there and runs no file operation (S-CORE-087). */
- (BOOL)isMoveInside:(id<NSDraggingInfo>)info point:(NSPoint)point
{
  return [info draggingSource] == self &&
         [[_collection destinationAtPoint:point]
             isEqualToString:[_collection.owner collectionFolderPath]];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  if ([self isMoveInside:info point:point]) {
    [_collection noteDragOver:info atPoint:point];
    return NSDragOperationMove;
  }
  return [_collection operationForDrag:info atPoint:point];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [self draggingUpdated:info];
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
    NSPoint p = [[_places objectForKey:item.identity] pointValue];
    NSRect icon = NSMakeRect(p.x - _iconSize / 2, p.y - _iconSize / 2, _iconSize, _iconSize);
    group = NSIsEmptyRect(group) ? icon : NSUnionRect(group, icon);
  }
  offset = GWClampedGroupOffset(group, [self bounds], offset);
  NSMutableDictionary *stored = [[self shownPlaces] mutableCopy];
  for (GWItem *item in items) {
    NSPoint p = [[_places objectForKey:item.identity] pointValue];
    p.x += offset.width;
    p.y += offset.height;
    [stored setObject:[NSValue valueWithPoint:p] forKey:item.name];
  }
  _storedPlaces = [stored copy];
  [self reloadItems];
  [_delegate iconLayoutDidMoveItems];
}

@end
