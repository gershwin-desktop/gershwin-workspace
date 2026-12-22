/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWColumnLayout.h"
#import "GWExtensionsManager.h"
#import "GWImageDrawing.h"
#import "GWItemCollectionController.h"
#import "GWLookInsidePreview.h"

static const CGFloat ListIconSize = 16;
/* As far as the pointer goes with the button down before a press on an item
 * becomes a drag, as in the icon and list views. */
static const CGFloat DragThreshold = 3;

@implementation GWColumnLayout {
  /* Per column: path, items (nil for a preview), the previewed item. */
  NSMutableArray *_paths;
  NSMutableArray *_listings;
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
  return GWSortedItems([GWFolderModel modelForPath:folder].items, (GWSortKey)_sortKey, YES);
}

- (NSArray *)currentItems
{
  return GWSortedItems(_collection.items ?: @[], (GWSortKey)_sortKey, YES);
}

- (void)dealloc
{
  [[GWDecorationQueue sharedQueue] cancelClient:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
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
    if (only.kind == GWItemKindFolder) {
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
  [self placePreviewView];
  NSUInteger rows = 0;
  for (id listing in _listings) {
    if ([listing isKindOfClass:[NSArray class]]) {
      rows = MAX(rows, [listing count]);
    }
  }
  NSSize visible = GWRoomForDocument(self, rows * [self rowHeight], 0, 0);
  [self setFrameSize:NSMakeSize(GWDocumentExtent([_paths count] * _columnWidth, visible.width),
                                GWDocumentExtent(rows * [self rowHeight], visible.height))];
  [self setNeedsDisplay:YES];
  /* The deepest column is scrolled into view whole (S-VIEW-202). */
  NSRect last =
      NSMakeRect(([_paths count] - 1) * _columnWidth, NSMinY([self visibleRect]), _columnWidth, 1);
  [self scrollRectToVisible:last];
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
      @"frame" : [NSValue
          valueWithRect:NSMakeRect(i * _columnWidth, 0, _columnWidth, NSHeight([self bounds]))]
    }];
  }
  return columns;
}

- (NSRect)rectOfRow:(NSUInteger)row column:(NSUInteger)column
{
  return NSMakeRect(column * _columnWidth, row * [self rowHeight], _columnWidth - 1,
                    [self rowHeight]);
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
  NSUInteger row = [[[self displayedItems] valueForKey:@"identity"] indexOfObject:item.identity];
  for (NSUInteger c = 0; row == NSNotFound && c < [_listings count]; c++) {
    id listing = [_listings objectAtIndex:c];
    if ([listing isKindOfClass:[NSArray class]]) {
      row = [[listing valueForKey:@"path"] indexOfObject:item.path];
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
  NSInteger row = (NSInteger)floor(point.y / [self rowHeight]);
  NSArray *items = [self displayedItems];
  return row >= 0 && row < (NSInteger)[items count] ? [items objectAtIndex:(NSUInteger)row] : nil;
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
      [self drawPreviewInColumn:c attributes:plain];
      continue;
    }
    /* Earlier columns highlight the folder the next column shows. */
    NSString *next = c + 1 < [_paths count] ? [_paths objectAtIndex:c + 1] : nil;
    NSUInteger row = 0;
    for (GWItem *item in listing) {
      NSRect r = [self rectOfRow:row++ column:c];
      if (!NSIntersectsRect(r, dirty)) {
        continue;
      }
      BOOL highlighted = c == _current ? [_collection isSelected:item]
                                       : (c < _current && [item.path isEqualToString:next]);
      NSDictionary *attributes = plain;
      if (highlighted) {
        [GWSelectionColor(active && c == _current) set];
        NSRectFill(r);
        if (active && c == _current) {
          attributes = @{
            NSFontAttributeName : [NSFont systemFontOfSize:_textSize],
            NSForegroundColorAttributeName : GWSelectionTextColor(YES)
          };
        }
      }
      if (_showsIcons) {
        NSRect icon = NSMakeRect(NSMinX(r) + 3, NSMinY(r) + 1, iconSpace, iconSpace);
        GWDrawImageUpright(GWIconForItemInLayout(self, item, iconSpace, _showsIconPreview), icon,
                           item.cut ? 0.4 : 1.0);
        [[GWExtensionsManager sharedManager] drawBadgesForPath:item.path
                                                    inIconRect:icon
                                                       flipped:[self isFlipped]];
      }
      [item.displayName drawInRect:NSMakeRect(NSMinX(r) + iconSpace + 7, NSMinY(r) + 2,
                                              _columnWidth - iconSpace - 28, NSHeight(r))
                    withAttributes:attributes];
      if (item.kind == GWItemKindFolder) {
        GWDrawDisclosureTriangle(NO, NSMakeRect(NSMaxX(r) - 18, NSMinY(r), 12, NSHeight(r)),
                                 highlighted && active && c == _current
                                     ? [NSColor selectedTextColor]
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

- (NSArray *)previewLines
{
  GWItem *item = _previewed;
  return item == nil ? @[] : @[
    item.displayName ?: @"", item.kindDescription ?: @"", GWSizeText(item.spaceTaken),
    [@"Created " stringByAppendingString:GWDateText(item.creationDate, YES)],
    [@"Modified " stringByAppendingString:GWDateText(item.modificationDate, YES)]
  ];
}

/* The picture or large icon, then Name, Kind, Size, Created and Modified
 * (S-VIEW-214). */
- (void)drawPreviewInColumn:(NSUInteger)column attributes:(NSDictionary *)attributes
{
  GWItem *item = _previewed;
  CGFloat x = column * _columnWidth;
  CGFloat size = 128;
  CGFloat y = 16 + size + 10;
  if (_previewView != nil) {
    y = NSMaxY([self pictureRect]) + 6;
  }
  else {
    GWDrawImageUpright(GWIconForItem(item, size),
                       NSMakeRect(x + (_columnWidth - size) / 2, 16, size, size), 1.0);
  }
  for (NSString *line in [self previewLines]) {
    [line drawInRect:NSMakeRect(x + 8, y, _columnWidth - 16, 16) withAttributes:attributes];
    y += 17;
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
  NSInteger row = (NSInteger)floor(point.y / [self rowHeight]);
  GWItem *item =
      row >= 0 && row < (NSInteger)[listing count] ? [listing objectAtIndex:(NSUInteger)row] : nil;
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
    if (only.kind == GWItemKindFolder) {
      NSArray *inside = [self itemsOfFolder:only.path];
      [_delegate columnLayout:self showFolder:only.path selecting:[[inside firstObject] name]];
    }
    return;
  }
  if (![_collection handleKeyDown:event]) {
    [super keyDown:event];
  }
}

@end
