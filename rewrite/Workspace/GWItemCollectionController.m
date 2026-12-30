/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWItemCollectionController.h"
#import "GWAlert.h"
#import "GWDragEscape.h"
#import "GWDragPicture.h"
#import "GWImageWriteOperation.h" /* (T-035) */
#import "GWInteractionRules.h"
#import "GWLocalization.h"
#import "GWOpenAnimation.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWSpringLoader.h"

#include <sys/stat.h>
#include <unistd.h>

NSString *const GWItemCollectionSelectionDidChangeNotification =
    @"GWItemCollectionSelectionDidChangeNotification";

/* The one rename session of the application (S-CORE-076). */
static __weak GWItemCollectionController *RenamingCollection;

@interface GWItemCollectionController () <NSTextFieldDelegate>
@end

/* The window's field editor names the field it edits for without keeping
 * it, and the toolkit takes the editor back only from a field whose editor
 * has the keyboard.  Taken back here whoever has the keyboard, the editor
 * never names a field that is gone: the next field to edit would ask it. */
static void GiveBackFieldEditor(NSTextField *field, NSWindow *window)
{
  [field abortEditing];
  NSText *editor = [window fieldEditor:NO forObject:field];
  if ([editor delegate] == (id)field) {
    [editor setDelegate:nil];
  }
}

/* The field a name is edited in gives the field editor back when it leaves
 * its window, alone or with a view it is in. */
@interface GWNameField : NSTextField
@end
@implementation GWNameField
- (void)viewWillMoveToWindow:(NSWindow *)window
{
  if (window == nil) {
    GiveBackFieldEditor(self, [self window]);
  }
  [super viewWillMoveToWindow:window];
}
@end

/* The drag of our own items under way: where the dragged icons sit relative
 * to the pressed one. */
static NSDictionary *DragOffsets;
/* The view showing a drop target highlight, so a drag that ends elsewhere
 * can clear it. */
static __weak GWItemCollectionController *Highlighting;

BOOL GWOpenAnimated(GWItemCollectionController *collection, NSArray *paths, BOOL (^open)(void))
{
  if (collection == nil) {
    return open();
  }
  return [collection openItems:[collection shownItemsAtPaths:paths] by:open];
}

@implementation GWItemCollectionController {
  GWTypeSelect *_typeSelect;
  /* The model whose items the collection shows as they are, so its tables
   * answer for an identity or a name; nil when the items are other ones or
   * in another order. */
  GWFolderModel *_itemsModel;
  /* The place of every shown item by identity, made when one is first
   * asked for and no model answers; dropped when the items change. */
  NSDictionary *_placesByIdentity;
  /* The selected items in display order and the items in name order, each
   * made when first asked for and kept until it no longer holds. */
  NSArray *_selectedItems;
  NSArray *_nameOrder;
  /* The names shown differ in order from the names kept (the Desktop's
   * disks): _nameOrder is then in the order of the names shown. */
  BOOL _nameOrderIsShown;
  GWItem *_pressItem;
  NSInteger _pressClicks;
  NSUInteger _pressModifiers;
  BOOL _banding;
  NSPoint _bandStart;
  NSArray *_bandBase;
  NSEvent *_activatingEvent; /* the press that brought its window forward */
  NSEvent *_dragEvent;       /* the last drag of the band */
  NSTimer *_scrollTimer;
  NSTextField *_editor;
  GWItem *_renamed;
  /* The press may start a rename once the double-click interval has passed
   * (T-034, S-CORE-063, S-CORE-075). */
  BOOL _pressRenames;
  /* The item a slow second click renames once the double-click time is
   * over; a cancel must name it, as the request was made with it. */
  GWItemIdentity *_renameAfterClick;
  NSPoint _pressPoint;
  /* The names a drop brought here, selected as they appear (S-CORE-091). */
  NSMutableSet *_arriving;
  NSDictionary *_dropOffsets;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _selection = [[GWSelection alloc] init];
    _selection.observer = self;
    _selection.order = self;
    _typeSelect = [[GWTypeSelect alloc] init];
    _items = @[];
  }
  return self;
}

#pragma mark - Items and selection

/* The rows the layout shows for the items, nil when they are the items.
 * The selection's order is the order of the rows on screen: a list sorts
 * by its own column and shows the rows of expanded folders, and a Shift
 * range in the folder's order would take in rows that are not between
 * the clicked ones.  Asked of the layout now rather than at its next
 * reload, so the selected rows of expanded folders are not lost in
 * between (S-CORE-053, S-VIEW-124). */
- (NSArray *)rowsOfLayout
{
  NSArray *rows = [_layout respondsToSelector:@selector(rowsShowingItems:)]
                      ? [_layout rowsShowingItems:_items]
                      : nil;
  return rows == nil || rows == _items || [rows isEqualToArray:_items] ? nil : [rows copy];
}

- (void)forgetOrder
{
  _placesByIdentity = nil;
  _selectedItems = nil;
  _nameOrder = nil;
}

- (void)setItems:(NSArray *)items
{
  [self setItems:items ofModel:nil change:nil];
}

- (void)setItems:(NSArray *)items ofModel:(GWFolderModel *)model change:(GWFolderChange *)change
{
  BOOL hadRows = _shownItems != nil;
  _items = [items copy];
  _itemsModel = model;
  _shownItems = [self rowsOfLayout];
  [self forgetOrder];
  if (change != nil && change.previousItems != nil && !hadRows && _shownItems == nil) {
    /* What went leaves the selection; nothing else is looked up.  An entry
     * renamed on a file system that knows it only by its name is another
     * entry to the selection. */
    NSMutableArray *gone = [[change.removedItems valueForKey:@"identity"] mutableCopy];
    [change.renamedItems enumerateKeysAndObjectsUsingBlock:^(id old, GWItem *item, BOOL *stop) {
      if (![old isEqual:item.identity]) {
        [gone addObject:old];
      }
    }];
    [_selection orderDidChangeRemoving:gone];
    if (_renamed != nil && [gone containsObject:_renamed.identity]) {
      [self endRename:NO];
    }
    [self selectArrivalsAmong:change.insertedItems];
    return;
  }
  [_selection orderDidChange];
  if (_renamed != nil && [self placeOfIdentity:_renamed.identity among:_items] == NSNotFound) {
    [self endRename:NO];
  }
  [self selectArrivalsAmong:_items];
}

- (void)forgetItems
{
  _selection.observer = nil;
  _items = @[];
  _shownItems = nil;
  _itemsModel = nil;
  [self forgetOrder];
  [_selection orderDidChange];
  [_selection clear];
  _renamed = nil;
  _pressItem = nil;
  _bandBase = nil;
  _arriving = nil;
}

/* The rows of expanded folders take part in the selection like the
 * folder's own items, in the order the list shows them (S-VIEW-124). */
- (void)setShownItems:(NSArray *)shownItems
{
  _shownItems = [shownItems copy];
  [self forgetOrder];
  [_selection orderDidChange];
  [self selectArrivalsAmong:_items];
}

/* Dropped items are selected in the folder they land in as the model reports
 * them; a press or a key of the user ends that.  candidates are the items
 * that may be new. */
- (void)selectArrivalsAmong:(NSArray *)candidates
{
  if ([_arriving count] == 0) {
    return;
  }
  /* They land in the window's folder: a row of the same name in an
   * expanded folder is another file. */
  BOOL arrived = NO;
  for (GWItem *item in candidates) {
    arrived = arrived || [_arriving containsObject:item.name];
  }
  if (!arrived) {
    return;
  }
  NSMutableArray *present = [NSMutableArray array];
  if (_itemsModel != nil) {
    for (NSString *name in _arriving) {
      GWItem *item = [_itemsModel itemNamed:name];
      if (item != nil) {
        [present addObject:item];
      }
    }
  }
  else {
    for (GWItem *item in _items) {
      if ([_arriving containsObject:item.name]) {
        [present addObject:item];
      }
    }
  }
  [self selectItems:present];
  if ([present count] == [_arriving count]) {
    _arriving = nil;
  }
}

- (NSArray *)allShownItems
{
  return _shownItems ?: _items;
}

#pragma mark - Places

/* Whether the model's own tables answer for what is shown. */
- (BOOL)modelAnswers
{
  return _itemsModel != nil && _shownItems == nil && _itemsModel.items == _items;
}

- (NSUInteger)placeOfIdentity:(GWItemIdentity *)identity
{
  if (identity == nil) {
    return NSNotFound;
  }
  if ([self modelAnswers]) {
    return [_itemsModel indexOfItemWithIdentity:identity];
  }
  if (_placesByIdentity == nil) {
    NSArray *shown = [self allShownItems];
    NSMutableDictionary *places = [NSMutableDictionary dictionaryWithCapacity:[shown count]];
    NSUInteger place = [shown count];
    /* The first of equal identities, as a search from the top finds it. */
    for (GWItem *item in [shown reverseObjectEnumerator]) {
      [places setObject:@(--place) forKey:item.identity];
    }
    _placesByIdentity = places;
  }
  NSNumber *place = [_placesByIdentity objectForKey:identity];
  return place != nil ? [place unsignedIntegerValue] : NSNotFound;
}

/* The same among the folder's own items only. */
- (NSUInteger)placeOfIdentity:(GWItemIdentity *)identity among:(NSArray *)items
{
  NSUInteger place = [self placeOfIdentity:identity];
  if (place == NSNotFound || _shownItems == nil) {
    return place;
  }
  return [items indexOfObjectIdenticalTo:[_shownItems objectAtIndex:place]];
}

- (NSUInteger)selectionOrderCount
{
  return [[self allShownItems] count];
}

- (GWItemIdentity *)selectionOrderIdentityAtIndex:(NSUInteger)index
{
  return [[[self allShownItems] objectAtIndex:index] identity];
}

- (NSUInteger)selectionOrderIndexOfIdentity:(GWItemIdentity *)identity
{
  return [self placeOfIdentity:identity];
}

- (NSArray *)selectedItems
{
  if (_selectedItems == nil) {
    if ([_selection count] == 0) {
      _selectedItems = @[];
    }
    else if ([_selection coversOrder]) {
      _selectedItems = [self allShownItems];
    }
    else {
      _selectedItems = [[self allShownItems] objectsAtIndexes:[_selection indexes]];
    }
  }
  return _selectedItems;
}

- (NSUInteger)selectedCount
{
  return [_selection count];
}

- (NSString *)pathOfOnlySelectedFolder
{
  /* Asked on every event: the item answers, not the file system. */
  GWItem *item = [_selection count] == 1 ? [[self selectedItems] firstObject] : nil;
  return item.leadsToFolder ? item.path : nil;
}

- (NSArray *)selectedItemsUpTo:(NSUInteger)limit
{
  /* Menus are validated on every event and most commands only ask whether
   * anything (or exactly one thing) is selected: the selected items are
   * worked out once per selection, not per question. */
  NSArray *selected = [self selectedItems];
  return [selected count] <= limit ? selected : [selected subarrayWithRange:NSMakeRange(0, limit)];
}

- (BOOL)hasSelectedItems
{
  return [_selection count] > 0;
}

- (GWItem *)firstSelectedItemPassing:(BOOL (^)(GWItem *item))test
{
  /* A menu check that asks about the selected items one by one must not
   * cost more with a bigger selection: it ends at the first that answers. */
  for (GWItem *item in [self selectedItems]) {
    if (test(item)) {
      return item;
    }
  }
  return nil;
}

- (BOOL)isSelected:(GWItem *)item
{
  return [_selection count] > 0 && [_selection containsIdentity:item.identity];
}

- (GWItem *)itemNamed:(NSString *)name
{
  /* The folder's own items first, then the rows of expanded folders. */
  if (_itemsModel != nil && _itemsModel.items == _items) {
    GWItem *item = [_itemsModel itemNamed:name];
    if (item != nil) {
      return item;
    }
  }
  for (NSArray *list in @[ _items, _shownItems ?: @[] ]) {
    for (GWItem *item in list) {
      if ([item.name isEqualToString:name] || [item.displayName isEqualToString:name]) {
        return item;
      }
    }
  }
  return nil;
}

- (NSArray *)itemsNamed:(NSArray *)names missing:(NSString **)missing
{
  /* The same answer as -itemNamed: for each name, from one pass over the
   * items: selecting the ten thousand results of a copy must not look
   * through ten thousand items for each.  A few names are each looked up. */
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:[names count]];
  if ([names count] <= 4) {
    for (NSString *name in names) {
      GWItem *item = [self itemNamed:name];
      if (item == nil) {
        if (missing != NULL) {
          *missing = name;
        }
        return nil;
      }
      [items addObject:item];
    }
    return items;
  }
  NSMutableDictionary *found = [NSMutableDictionary dictionary];
  for (NSArray *list in @[ _items, _shownItems ?: @[] ]) {
    for (GWItem *item in list) {
      NSString *name = item.name, *shown = item.displayName;
      if ([found objectForKey:name] == nil) {
        [found setObject:item forKey:name];
      }
      if (shown != name && [found objectForKey:shown] == nil) {
        [found setObject:item forKey:shown];
      }
    }
  }
  for (NSString *name in names) {
    GWItem *item = [found objectForKey:name];
    if (item == nil) {
      if (missing != NULL) {
        *missing = name;
      }
      return nil;
    }
    [items addObject:item];
  }
  return items;
}

- (GWItem *)itemWithIdentity:(GWItemIdentity *)identity
{
  NSUInteger place = [self placeOfIdentity:identity];
  return place != NSNotFound ? [[self allShownItems] objectAtIndex:place] : nil;
}

- (void)selectItems:(NSArray *)items
{
  [_selection setSelectedIdentities:[items valueForKey:@"identity"]];
}

- (void)selectionDidChange:(GWSelection *)selection
{
  _selectedItems = nil;
  /* A selection change ends a rename in progress (S-CORE-052). */
  if (_renamed != nil && !([_selection count] == 1 && [self isSelected:_renamed])) {
    [self endRename:YES];
  }
  [_layout refreshSelection];
  [_owner collectionSelectionDidChange];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWItemCollectionSelectionDidChangeNotification
                    object:self];
}

#pragma mark - Pointer

- (void)pressAt:(NSPoint)point clickCount:(NSInteger)clicks modifiers:(NSUInteger)modifiers
{
  /* A second press within the interval is a double click, never a rename
   * (T-034, S-CORE-063). */
  [self cancelRenameAfterClick];
  [self stopBandScrolling];
  if (_renamed != nil) {
    [self endRename:YES];
  }
  _pressPoint = point;
  _arriving = nil;
  GWItem *item = [_layout itemAtPoint:point];
  if (modifiers & NSControlKeyMask) {
    /* Control leaves the selection to the menu (S-CORE-059). */
    _pressItem = nil;
    _pressRenames = NO;
    _banding = NO;
    return;
  }
  /* Only a single click on the name of the only selected item, with no
   * modifier but Option, renames; the name is hit in the item's own part
   * rectangle (T-034, S-CORE-064, S-CORE-075). */
  _pressRenames = item != nil && clicks == 1 && ![self isActivatingPress] &&
                  (modifiers & (NSCommandKeyMask | NSShiftKeyMask)) == 0 &&
                  [_selection count] == 1 && [self isSelected:item] &&
                  NSPointInRect(point, [_layout rectOfPart:GWItemPartLabel forItem:item]);
  _pressItem = item;
  _pressClicks = clicks;
  _pressModifiers = modifiers;
  _banding = NO;
  if (item != nil) {
    if (modifiers & NSCommandKeyMask) {
      [_selection toggle:item.identity];
    }
    else if (modifiers & NSShiftKeyMask) {
      if ([_layout extendsRanges]) {
        [_selection extendTo:item.identity];
      }
      else {
        [_selection toggle:item.identity];
      }
    }
    else if (![self isSelected:item]) {
      /* A press on a selected item keeps the selection, so it can be
       * dragged as a whole (S-CORE-060). */
      [_selection selectOnly:item.identity];
    }
    return;
  }
  BOOL keep = (modifiers & (NSShiftKeyMask | NSCommandKeyMask)) != 0;
  if (!keep) {
    [_selection clear];
  }
  _banding = YES;
  _bandStart = point;
  _bandBase = [_selection.identities copy];
}

- (BOOL)dragTo:(NSPoint)point
{
  if (!_banding) {
    return _pressItem == nil;
  }
  /* A drag straight up or down has no width, and an empty rectangle
   * intersects nothing: the band is at least a point each way. */
  NSRect band =
      NSMakeRect(MIN(point.x, _bandStart.x), MIN(point.y, _bandStart.y),
                 MAX(1, fabs(point.x - _bandStart.x)), MAX(1, fabs(point.y - _bandStart.y)));
  NSArray *touched = [[_layout itemsInRect:band] valueForKey:@"identity"];
  NSMutableArray *chosen = [NSMutableArray arrayWithArray:touched];
  if (_pressModifiers & (NSShiftKeyMask | NSCommandKeyMask)) {
    NSSet *under = [NSSet setWithArray:touched];
    if ([_layout extendsRanges]) {
      /* A list adds what the band covers. */
      for (GWItemIdentity *identity in _bandBase) {
        if (![under containsObject:identity]) {
          [chosen addObject:identity];
        }
      }
    }
    else {
      /* An icon view toggles it against the selection at the start (S-CORE-061). */
      NSSet *base = [NSSet setWithArray:_bandBase];
      chosen = [NSMutableArray array];
      for (GWItemIdentity *identity in _bandBase) {
        if (![under containsObject:identity]) {
          [chosen addObject:identity];
        }
      }
      for (GWItemIdentity *identity in touched) {
        if (![base containsObject:identity]) {
          [chosen addObject:identity];
        }
      }
    }
  }
  [_selection beginGesture];
  [_selection setSelectedIdentities:chosen];
  [_selection endGesture];
  if ([(id)_layout respondsToSelector:@selector(setBandRect:)]) {
    [(id)_layout setBandRect:band];
  }
  return YES;
}

- (void)sweepFrom:(GWItem *)anchor to:(GWItem *)item
{
  [_selection beginGesture];
  [_selection selectOnly:anchor.identity];
  [_selection extendTo:item.identity];
  [_selection endGesture];
}

- (void)noteActivatingEvent:(NSEvent *)event
{
  _activatingEvent = event;
}

/* The click that brings a window forward selects, and no more (S-CORE-075). */
- (BOOL)isActivatingPress
{
  return _activatingEvent != nil && [NSApp currentEvent] == _activatingEvent;
}

/* The band follows the pointer, and keeps following it while it rests
 * outside what the view shows: no drag events arrive then, so a timer
 * scrolls (S-CORE-061). */
- (void)dragBandWithEvent:(NSEvent *)event inView:(NSView *)view
{
  _dragEvent = event;
  [self dragTo:[view convertPoint:[event locationInWindow] fromView:nil]];
  [view autoscroll:event];
  if (_banding && _scrollTimer == nil) {
    _scrollTimer = [NSTimer scheduledTimerWithTimeInterval:0.05
                                                    target:self
                                                  selector:@selector(scrollBand:)
                                                  userInfo:view
                                                   repeats:YES];
  }
}

- (void)scrollBand:(NSTimer *)timer
{
  NSView *view = [timer userInfo];
  if (!_banding || [view window] == nil) {
    [self stopBandScrolling];
    return;
  }
  if ([view autoscroll:_dragEvent]) {
    [self dragTo:[view convertPoint:[_dragEvent locationInWindow] fromView:nil]];
  }
}

- (void)stopBandScrolling
{
  [_scrollTimer invalidate];
  _scrollTimer = nil;
  _dragEvent = nil;
}

- (void)releaseAt:(NSPoint)point
{
  [self stopBandScrolling];
  if (_banding) {
    /* The final position counts even when the button came up first. */
    [self dragTo:point];
    _banding = NO;
    if ([(id)_layout respondsToSelector:@selector(setBandRect:)]) {
      [(id)_layout setBandRect:NSZeroRect];
    }
    return;
  }
  GWItem *item = _pressItem;
  _pressItem = nil;
  if (item == nil) {
    return;
  }
  /* A list shrinks a multiple selection to the item clicked once the
   * button comes up without a drag; an icon view does not (S-CORE-060).
   * A click on the only selected row makes it the anchor too, wherever a
   * Command-click had left it (S-CORE-056). */
  if ([_layout extendsRanges] && (_pressModifiers & (NSShiftKeyMask | NSCommandKeyMask)) == 0) {
    [_selection selectOnly:item.identity];
  }
  if (_pressRenames && [_layout itemAtPoint:point] == item) {
    _pressRenames = NO;
    _renameAfterClick = item.identity;
    [self performSelector:@selector(renameAfterClick:)
               withObject:_renameAfterClick
               afterDelay:GWRenameClickDelay([NSEvent doubleClickInterval])];
    return;
  }
  if (_pressClicks >= 2 && [_layout itemAtPoint:point] == item) {
    [self openItems:[self selectedItems]];
  }
}

- (BOOL)openItems:(NSArray *)items
{
  id<GWCollectionOwner> owner = _owner;
  return [self openItems:items
                      by:^BOOL {
                        return [owner collectionOpenItems:items];
                      }];
}

- (NSArray *)shownItemsAtPaths:(NSArray *)paths
{
  /* The entries of the shown folder are known by their names: only paths
   * of other folders (the rows of expanded folders, search results) make
   * every shown item tell its path. */
  if ([self modelAnswers]) {
    NSMutableIndexSet *places = [NSMutableIndexSet indexSet];
    NSString *folder = _itemsModel.path;
    for (NSString *path in paths) {
      GWItem *item = [[path stringByDeletingLastPathComponent] isEqualToString:folder]
                         ? [_itemsModel itemNamed:[path lastPathComponent]]
                         : nil;
      NSUInteger place = item != nil ? [self placeOfIdentity:item.identity] : NSNotFound;
      if (place != NSNotFound) {
        [places addIndex:place];
      }
    }
    return [_items objectsAtIndexes:places];
  }
  NSSet *wanted = [NSSet setWithArray:paths];
  NSMutableArray *found = [NSMutableArray array];
  for (GWItem *item in [self allShownItems]) {
    if ([wanted containsObject:item.path]) {
      [found addObject:item];
    }
  }
  return found;
}

- (BOOL)openItems:(NSArray *)items by:(BOOL (^)(void))open
{
  /* Each item opened grows from its own icon (T-034, S-PLAT-311), however
   * the open was asked for.  The pictures and places are taken now, before
   * the open can change what the window shows, and play only once the open
   * is committed.  An application or other package opens like a document,
   * not in a window of ours, so it is no folder here. */
  NSMutableArray *plays = [NSMutableArray array];
  for (GWItem *item in items) {
    BOOL folder = item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path];
    NSRect rect = [_layout rectOfPart:GWItemPartIcon forItem:item];
    NSImage *icon = NSIsEmptyRect(rect) ? nil : GWIconForItem(item, 64);
    if (icon != nil) {
      [plays addObject:@[ @(folder), icon, [NSValue valueWithRect:rect] ]];
    }
  }
  BOOL committed = open();
  for (NSArray *play in plays) {
    if (GWOpenAnimationPlays([[play objectAtIndex:0] boolValue], committed)) {
      GWAnimateOpening([play objectAtIndex:1], [[play objectAtIndex:2] rectValue],
                       [_layout documentView]);
    }
  }
  return committed;
}

- (NSMenu *)contextMenuAt:(NSPoint)point
{
  GWItem *item = [_layout itemAtPoint:point];
  if (item == nil) {
    /* The empty-space menu, and the selection goes as a click there
     * would take it (S-VIEW-043). */
    [_selection clear];
    return [_owner collectionMenuForItems:nil];
  }
  if (![self isSelected:item]) {
    [_selection selectOnly:item.identity];
  }
  return [_owner collectionMenuForItems:[self selectedItems]];
}

#pragma mark - Keyboard

- (GWItem *)cursorItem
{
  GWItem *cursor = [self itemWithIdentity:_selection.cursor];
  if (cursor != nil && [self isSelected:cursor]) {
    return cursor;
  }
  return [[self selectedItems] lastObject];
}

- (void)moveInDirection:(GWDirection)direction extend:(BOOL)extend plain:(BOOL)plain
{
  GWItem *from = [self cursorItem];
  /* A list's Left and Right open and close folders, whatever the modifiers
   * (S-CORE-067). */
  if ((direction == GWDirectionLeft || direction == GWDirectionRight) && from != nil &&
      [_layout respondsToSelector:@selector(disclosureTargetForKey:onItem:plain:)]) {
    GWItem *step = [_layout disclosureTargetForKey:direction onItem:from plain:plain];
    if (step != nil) {
      [_selection selectOnly:step.identity];
      [_layout scrollItemToVisible:step];
    }
    return;
  }
  GWItem *target = [_layout itemInDirection:direction from:from];
  if (target == nil) {
    /* At the edge a plain arrow collapses a multiple selection (S-CORE-066). */
    if (!extend && from != nil && [_selection count] > 1) {
      [_selection selectOnly:from.identity];
    }
    return;
  }
  if (extend && [_layout extendsRanges]) {
    [_selection extendTo:target.identity];
  }
  else if (extend) {
    /* Onto a selected icon only the cursor moves on (S-CORE-067). */
    if ([self isSelected:target]) {
      [_selection moveCursorTo:target.identity];
    }
    else {
      [_selection toggle:target.identity];
    }
  }
  else {
    [_selection selectOnly:target.identity];
  }
  [_layout scrollItemToVisible:target];
}

- (NSArray *)itemsInNameOrder
{
  if (_nameOrder == nil) {
    /* A folder listed by name is in that order already (S-CORE-050). */
    BOOL listed = _itemsModel != nil && _itemsModel.items == _items &&
                  _itemsModel.sortKey == GWSortByName && _itemsModel.ascending;
    _nameOrder = listed ? _items : GWSortedItems(_items, GWSortByName, YES);
    _nameOrderIsShown = NO;
    if (!listed) {
      /* Items that are no folder's listing may show another name than
       * they keep, a disk on the Desktop for one: where that changes the
       * order, the order is that of the names shown (S-CORE-068). */
      NSString *last = nil;
      for (GWItem *item in _nameOrder) {
        NSString *shown = item.displayName;
        if (last != nil && GWCompareNames(last, shown) == NSOrderedDescending) {
          _nameOrderIsShown = YES;
          break;
        }
        last = shown;
      }
      if (_nameOrderIsShown) {
        _nameOrder = [_items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
          return GWCompareNames(a.displayName, b.displayName);
        }];
      }
    }
  }
  return _nameOrder;
}

/* The first name shown that starts with typed, else the first that sorts
 * after it, else the last (S-CORE-072); for the few items whose shown
 * names are not in the order of their own. */
- (NSUInteger)indexOfTypedName:(NSString *)typed inShownOrder:(NSArray *)ordered
{
  NSUInteger after = NSNotFound;
  NSUInteger index = 0;
  for (GWItem *item in ordered) {
    NSString *name = item.displayName;
    if ([name length] >= [typed length] &&
        [name compare:typed options:NSCaseInsensitiveSearch
                range:NSMakeRange(0, [typed length])] == NSOrderedSame) {
      return index;
    }
    if (after == NSNotFound && GWCompareNames(name, typed) == NSOrderedDescending) {
      after = index;
    }
    index++;
  }
  if ([ordered count] == 0) {
    return NSNotFound;
  }
  return after != NSNotFound ? after : [ordered count] - 1;
}

- (void)stepInNameOrder:(NSInteger)step
{
  NSArray *ordered = [self itemsInNameOrder];
  GWItem *from = [self cursorItem];
  NSUInteger place = NSNotFound;
  if (from != nil) {
    place = _nameOrderIsShown ? [ordered indexOfObjectIdenticalTo:from]
                              : GWIndexOfItemInSortedItems(ordered, from, GWSortByName, YES);
  }
  /* A row of an expanded folder is no item of the folder's own: from it
   * the step forward reaches the first item. */
  NSInteger before = place != NSNotFound ? (NSInteger)place : -1;
  NSInteger index = from != nil ? before + step : (step > 0 ? 0 : (NSInteger)[ordered count] - 1);
  if (index >= 0 && index < (NSInteger)[ordered count]) {
    GWItem *target = [ordered objectAtIndex:(NSUInteger)index];
    [_selection selectOnly:target.identity];
    [_layout scrollItemToVisible:target];
  }
}

- (void)scrollPage:(unichar)key
{
  NSView *document = [_layout documentView];
  NSClipView *clip = (NSClipView *)[document superview];
  if (![clip isKindOfClass:[NSClipView class]]) {
    return;
  }
  NSRect visible = [clip documentVisibleRect];
  NSPoint origin = visible.origin;
  CGFloat page = NSHeight(visible) - 20;
  CGFloat bottom = MAX(0, NSHeight([document frame]) - NSHeight(visible));
  switch (key) {
    case NSPageUpFunctionKey:
      origin.y -= page;
      break;
    case NSPageDownFunctionKey:
      origin.y += page;
      break;
    case NSHomeFunctionKey:
      origin.y = 0;
      break;
    default:
      origin.y = bottom;
      break;
  }
  origin.y = MIN(MAX(origin.y, 0), bottom);
  if (![document isFlipped]) {
    origin.y = bottom - origin.y;
  }
  [clip scrollToPoint:origin];
  [(NSScrollView *)[clip superview] reflectScrolledClipView:clip];
}

/* Command keys that do what a menu item does but that the menu, with one key
 * per item, cannot take: the forward Delete key besides Backspace
 * (S-OPS-402), and Left and Right besides the brackets (S-VIEW-373). */
- (SEL)commandOfKey:(NSString *)characters modifiers:(NSUInteger)modifiers
{
  /* Option-Return and Control-Return are File > Open, which puts each
   * selected folder in a window of its own, as the old application does
   * (S-CORE-070); a bare Return renames instead. */
  if (([characters isEqualToString:@"\r"] || [characters isEqualToString:@"\x03"]) &&
      (modifiers & (NSCommandKeyMask | NSShiftKeyMask)) == 0 &&
      (modifiers & (NSAlternateKeyMask | NSControlKeyMask)) != 0) {
    return NSSelectorFromString(@"openSelection:");
  }
  if ((modifiers & NSCommandKeyMask) == 0 || (modifiers & NSControlKeyMask) != 0 ||
      [characters length] != 1) {
    return NULL;
  }
  BOOL shift = (modifiers & NSShiftKeyMask) != 0;
  BOOL option = (modifiers & NSAlternateKeyMask) != 0;
  switch ([characters characterAtIndex:0]) {
    case NSDeleteFunctionKey:
      return shift ? NSSelectorFromString(@"emptyTrash:")
                   : NSSelectorFromString(option ? @"deleteImmediately:" : @"moveToTrash:");
    case NSLeftArrowFunctionKey:
      return shift || option ? NULL : NSSelectorFromString(@"goBack:");
    case NSRightArrowFunctionKey:
      return shift || option ? NULL : NSSelectorFromString(@"goForward:");
    default:
      return NULL;
  }
}

- (BOOL)handleKeyDown:(NSEvent *)event
{
  _arriving = nil;
  /* Typing cancels a rename the click would start (T-034). */
  [self cancelRenameAfterClick];
  NSUInteger modifiers = [event modifierFlags];
  NSString *characters = [event characters];
  /* Escape that reaches the items while a name is edited (the name field
   * has no editor yet when its window was not key) still cancels (T-034,
   * S-CORE-078). */
  if (_renamed != nil && [characters isEqualToString:@"\033"]) {
    [self endRename:NO];
    return YES;
  }
  /* Command-Down opens the selection like a double click; with Shift it is
   * Open, which puts a folder in a window of its own (S-CORE-070). */
  if ((modifiers & NSCommandKeyMask) != 0 && (modifiers & NSControlKeyMask) == 0 &&
      _renamed == nil && [characters length] > 0 &&
      [characters characterAtIndex:0] == NSDownArrowFunctionKey) {
    if ((modifiers & NSShiftKeyMask) != 0) {
      [NSApp sendAction:@selector(openSelection:) to:nil from:self];
    }
    else if ([_selection count] > 0) {
      [self openItems:[self selectedItems]];
    }
    return YES;
  }
  SEL command = _renamed == nil ? [self commandOfKey:characters modifiers:modifiers] : NULL;
  if (command != NULL) {
    [NSApp sendAction:command to:nil from:self];
    return YES;
  }
  if ((modifiers & (NSCommandKeyMask | NSControlKeyMask)) != 0 || [characters length] == 0 ||
      _renamed != nil) {
    return NO;
  }
  unichar key = [characters characterAtIndex:0];
  BOOL shift = (modifiers & NSShiftKeyMask) != 0;
  BOOL plain = (modifiers & (NSShiftKeyMask | NSAlternateKeyMask)) == 0;
  switch (key) {
    case ' ':
      /* (T-035) Option-Space goes straight to full screen; Space with any
       * other modifier is not ours (S-LOOK-002). */
      if (modifiers & NSAlternateKeyMask) {
        [NSApp sendAction:NSSelectorFromString(@"lookInsideFullScreen:") to:nil from:self];
        return YES;
      }
      if (shift) {
        return NO;
      }
      /* Inside a typed run a space is part of the name (S-CORE-073). */
      if ([_typeSelect isTypingAtTime:[NSDate timeIntervalSinceReferenceDate]]) {
        break;
      }
      /* Space toggles Look Inside, from any window (S-LOOK-001). */
      [NSApp sendAction:NSSelectorFromString(@"lookInside:") to:nil from:self];
      return YES;
    case 0x1b:
      /* Escape first ends a pending Cut, else drops the selection (S-CORE-099). */
      if ([[[GWCutSet sharedCutSet] paths] count] > 0) {
        [[GWCutSet sharedCutSet] clear];
      }
      else if (![_layout respondsToSelector:@selector(escapeKeepsSelection)] ||
               ![_layout escapeKeepsSelection]) {
        [_selection clear];
        [_typeSelect reset];
      }
      return YES;
    case '\r':
    case 0x03:
      /* Only a bare Return renames; with Shift it does nothing, with
       * Option it opened above (S-CORE-070). */
      if ((modifiers & (NSShiftKeyMask | NSAlternateKeyMask)) == 0 && [_selection count] == 1) {
        [self beginRenameOfItem:[[self selectedItems] firstObject]];
      }
      return YES;
    case '\t':
      [self stepInNameOrder:shift ? -1 : 1];
      return YES;
    case 0x19: /* back tab */
      [self stepInNameOrder:-1];
      return YES;
    case NSLeftArrowFunctionKey:
      [self moveInDirection:GWDirectionLeft extend:shift plain:plain];
      return YES;
    case NSRightArrowFunctionKey:
      [self moveInDirection:GWDirectionRight extend:shift plain:plain];
      return YES;
    case NSUpArrowFunctionKey:
    case NSDownArrowFunctionKey:
      /* Option jumps to the first or last row of a list or column
       * (S-CORE-066); icons ignore it. */
      if ((modifiers & NSAlternateKeyMask) != 0 && [_layout extendsRanges]) {
        NSArray *rows = [_layout displayedItems];
        GWItem *end = key == NSUpArrowFunctionKey ? [rows firstObject] : [rows lastObject];
        if (end != nil) {
          [_selection selectOnly:end.identity];
          [_layout scrollItemToVisible:end];
        }
        return YES;
      }
      [self moveInDirection:key == NSUpArrowFunctionKey ? GWDirectionUp : GWDirectionDown
                     extend:shift
                      plain:plain];
      return YES;
    case NSPageUpFunctionKey:
    case NSPageDownFunctionKey:
    case NSHomeFunctionKey:
    case NSEndFunctionKey:
      /* These scroll and leave the selection alone (S-CORE-069). */
      [self scrollPage:key];
      return YES;
    default:
      break;
  }
  /* The item is found in the names as they are ordered already: a key
   * sorts nothing and walks nothing (S-CORE-151). */
  NSString *typed = [_typeSelect textAfterTyping:characters
                                          atTime:[NSDate timeIntervalSinceReferenceDate]];
  if (typed == nil) {
    return NO;
  }
  NSArray *ordered = [self itemsInNameOrder];
  NSUInteger index = _nameOrderIsShown ? [self indexOfTypedName:typed inShownOrder:ordered]
                                       : GWIndexOfTypedNameInItems(ordered, typed);
  if (index == NSNotFound) {
    return NO;
  }
  GWItem *target = [ordered objectAtIndex:index];
  [_selection selectOnly:target.identity];
  [_layout scrollItemToVisible:target];
  return YES;
}

#pragma mark - Rename

- (BOOL)isRenaming
{
  return _renamed != nil;
}

- (GWItem *)renamedItem
{
  return _renamed;
}

/* T-034: the click's rename, if nothing changed the selection meanwhile. */
- (void)renameAfterClick:(GWItemIdentity *)identity
{
  _renameAfterClick = nil;
  GWItem *item = [self itemWithIdentity:identity];
  if (item != nil && _renamed == nil && [_selection count] == 1 && [self isSelected:item]) {
    /* The name field edits only in the key window. */
    [[[_layout documentView] window] makeKeyWindow];
    [self beginRenameOfItem:item];
  }
}

- (void)cancelRenameAfterClick
{
  if (_renameAfterClick == nil) {
    return;
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(renameAfterClick:)
                                             object:_renameAfterClick];
  _renameAfterClick = nil;
}

- (void)beginRenameOfItem:(GWItem *)item
{
  if (item == nil || item.nameLocked) {
    return;
  }
  /* The file rules are no rules of an item renamed its own way. */
  BOOL own = [item conformsToProtocol:@protocol(GWItemRenaming)];
  NSString *refusal = own ? nil : [[GWOperations sharedOperations] renameRefusalForPath:item.path];
  if (refusal != nil) {
    [self reportRenameRefusal:refusal];
    return;
  }
  [RenamingCollection endRename:YES];
  NSView *document = [_layout documentView];
  NSRect frame = NSInsetRect([_layout rectOfPart:GWItemPartLabel forItem:item], -2, -2);
  if (NSIsEmptyRect(frame)) {
    return;
  }
  BOOL placed = [_layout respondsToSelector:@selector(renameRectForItem:)];
  if (placed) {
    frame = [_layout renameRectForItem:item];
  }
  _renamed = item;
  RenamingCollection = self;
  NSTextField *editor = [[GWNameField alloc] initWithFrame:frame];
  _editor = editor;
  [editor setStringValue:item.displayName];
  [editor setDelegate:self];
  [editor setFont:placed ? [_layout renameFont] : [NSFont systemFontOfSize:12]];
  [document addSubview:editor];
  /* The view leaves the name undrawn under the field. */
  [_layout refreshSelection];
  /* Tab ends the edit like Return and the focus goes back to the items, so
   * the next Tab steps on from the renamed one (S-CORE-078). */
  [editor setNextKeyView:document];
  NSWindow *window = [document window];
  [window makeFirstResponder:editor];
  /* What gives up the keyboard may change the selection, which ends the
   * session while the field is still taking the keyboard: the field is out
   * of the window then, and gives back what it was handed all the same. */
  if (_editor != editor) {
    GiveBackFieldEditor(editor, window);
    if ([window firstResponder] == editor) {
      [window makeFirstResponder:document];
    }
    return;
  }
  /* The base name without its extension is selected, except for folders
   * and names whose extension is hidden (S-CORE-077). */
  NSText *text = [window fieldEditor:YES forObject:editor];
  NSString *shown = item.displayName;
  BOOL whole = item.kind == GWItemKindFolder || ![shown isEqualToString:item.name] ||
               [[shown pathExtension] length] == 0;
  [text setSelectedRange:NSMakeRange(0, whole ? [shown length]
                                              : [[shown stringByDeletingPathExtension] length])];
}

- (void)endRename:(BOOL)commit
{
  if (_renamed == nil) {
    return;
  }
  GWItem *item = _renamed;
  NSString *typed = [_editor stringValue];
  NSView *document = [_layout documentView];
  /* The session ends before the editor goes, so removing it is no second
   * change (S-CORE-083). */
  _renamed = nil;
  RenamingCollection = nil;
  /* The field may report the end of its editing from inside its own
   * method, which goes on after this one: the pending call keeps it until
   * the event is over. */
  [_editor performSelector:@selector(self) withObject:nil afterDelay:0];
  [_editor removeFromSuperview];
  _editor = nil;
  [_layout refreshSelection];
  [[document window] makeFirstResponder:document];
  if (!commit || [typed isEqualToString:item.displayName]) {
    return;
  }
  if ([item conformsToProtocol:@protocol(GWItemRenaming)]) {
    [(id<GWItemRenaming>)item renameTo:typed];
    return;
  }
  /* The name written back keeps a hidden extension (S-CORE-082). */
  NSString *name = typed;
  if (![item.displayName isEqualToString:item.name] && [[typed pathExtension] length] == 0) {
    name = [typed stringByAppendingPathExtension:[item.name pathExtension]];
  }
  /* A hidden name, a changed extension or a folder given one is asked
   * about after the current event, so the request that ended the edit is
   * answered first (T-034, S-CORE-081). */
  BOOL plainFolder = item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path];
  GWRenameQuestion questions = GWRenameQuestionsFor(item.name, name, plainFolder);
  if (questions != GWRenameQuestionNone) {
    [self performSelector:@selector(askAndRename:)
               withObject:@[ item.path, name, @(questions) ]
               afterDelay:0];
    return;
  }
  [self renamePath:item.path toName:name];
}

- (void)reportRenameRefusal:(NSString *)text
{
  /* As in the old application the sentence is the alert's title; advice after a
   * newline is its text (S-CORE-080). */
  NSRange split = [text rangeOfString:@"\n"];
  if (split.location == NSNotFound) {
    GWShowAlert(text, nil);
    return;
  }
  GWShowAlert([text substringToIndex:split.location], [text substringFromIndex:NSMaxRange(split)]);
}

- (void)renamePath:(NSString *)path toName:(NSString *)name
{
  GWItem *renamed = [[self shownItemsAtPaths:@[ path ]] lastObject];
  NSRect icon = renamed != nil ? [_layout rectOfPart:GWItemPartIcon forItem:renamed] : NSZeroRect;
  NSString *error = nil;
  if (![[GWOperations sharedOperations] renamePath:path toName:name error:&error]) {
    if (error != nil) {
      [self reportRenameRefusal:error];
    }
    return;
  }
  /* The icon keeps its place under the new name instead of falling into the
   * grid's name order (S-VIEW-035 b). */
  if (!NSIsEmptyRect(icon)) {
    [_owner collectionWillReceiveNames:@[ name ] atPoint:NSMakePoint(NSMidX(icon), NSMidY(icon))];
  }
}

/* T-034, S-CORE-081: each question in turn; Cancel stops the rename. */
- (void)askAndRename:(NSArray *)request
{
  NSString *path = [request objectAtIndex:0];
  NSString *name = [request objectAtIndex:1];
  GWRenameQuestion questions = [[request objectAtIndex:2] unsignedIntegerValue];
  NSString *oldName = [path lastPathComponent];
  const unichar open = 0x201C, close = 0x201D;
  NSString *title = GWLocalized(@"Rename", @"alert title");
  NSString *cancel = GWLocalized(@"Cancel", @"button");
  if ((questions & GWRenameQuestionHidden) &&
      GWRunAlert(title,
                 [NSString stringWithFormat:GWLocalized(@"Are you sure you want to use a name that "
                                                        @"begins with a dot? Such names are "
                                                        @"hidden, so %C%@%C will no longer be "
                                                        @"shown.",
                                                        @"rename question"),
                                            open, name, close],
                 @[ cancel, GWLocalized(@"Use Name", @"button") ], 0) != 1) {
    return;
  }
  if (questions & GWRenameQuestionExtension) {
    NSString *before = GWNameExtension(oldName);
    NSString *after = GWNameExtension(name);
    NSString *keep =
        [NSString stringWithFormat:GWLocalized(@"Keep .%@", @"button: keep the extension"), before];
    NSString *question =
        [after length] > 0
            ? [NSString stringWithFormat:GWLocalized(@"Are you sure you want to change the "
                                                     @"extension from %C.%@%C to %C.%@%C? The "
                                                     @"item may then open in a different "
                                                     @"application.",
                                                     @"rename question"),
                                         open, before, close, open, after, close]
            : [NSString stringWithFormat:GWLocalized(@"Are you sure you want to remove the "
                                                     @"extension %C.%@%C? The item may then "
                                                     @"open in a different application.",
                                                     @"rename question"),
                                         open, before, close];
    NSString *change =
        [after length] > 0
            ? [NSString
                  stringWithFormat:GWLocalized(@"Use .%@", @"button: use the new extension"), after]
            : GWLocalized(@"Remove", @"button");
    if (GWRunAlert(title, question, @[ keep, change ], 0) == 0) {
      name = GWNameWithExtension(name, before);
    }
  }
  if ((questions & GWRenameQuestionFolderExtension) &&
      GWRunAlert(title,
                 [NSString stringWithFormat:GWLocalized(@"Are you sure you want to add the "
                                                        @"extension %C.%@%C to the end of the "
                                                        @"name? The folder may then appear as "
                                                        @"a single file.",
                                                        @"rename question"),
                                            open, GWNameExtension(name), close],
                 @[ cancel, GWLocalized(@"Add", @"button") ], 0) != 1) {
    return;
  }
  if (![name isEqualToString:oldName]) {
    [self renamePath:path toName:name];
  }
}

- (void)controlTextDidEndEditing:(NSNotification *)note
{
  [self endRename:YES];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command
{
  /* GNUstep binds Escape to complete:, other toolkits to cancelOperation:
   * (T-034, S-CORE-078). */
  if (sel_isEqual(command, @selector(cancelOperation:)) ||
      sel_isEqual(command, @selector(complete:))) {
    [self endRename:NO];
    return YES;
  }
  return NO;
}

#pragma mark - Drops

/* (T-035) Search results are no folder: nothing is dropped among them
 * (S-SRCH-006, S-SRCH-402). */
- (BOOL)refusesDrops
{
  id<GWCollectionOwner> owner = _owner;
  return [owner respondsToSelector:@selector(collectionRefusesDrops)] &&
         [owner collectionRefusesDrops];
}

- (NSDragOperation)operationForPaths:(NSArray *)paths
                     ontoDestination:(NSString *)destination
                           modifiers:(NSUInteger)modifiers
                              mounts:(NSArray *)mounts
{
  if ([self refusesDrops] || AnyPathIsBusy(paths) || [GWOperationQueue pathIsBusy:destination]) {
    return NSDragOperationNone;
  }
  /* A drop on the Trash moves the items into it whatever the keys
   * (S-OPS-402). */
  GWTrash *trash = [[[GWOperations sharedOperations] queue] trash];
  BOOL onTrash =
      [[destination stringByStandardizingPath] isEqual:[trash.path stringByStandardizingPath]];
  NSDragOperation operation = GWFolderDropOperation(paths, destination, modifiers, onTrash, mounts);
  /* A volume that takes no files still answers an image (S-ISO-005). */
  if (operation == NSDragOperationNone &&
      ![destination isEqualToString:[_owner collectionFolderPath]] &&
      GWDropWritesImage(paths, destination, modifiers, mounts)) {
    return NSDragOperationCopy;
  }
  return operation;
}

- (BOOL)writeImagePaths:(NSArray *)paths
        ontoDestination:(NSString *)destination
              modifiers:(NSUInteger)modifiers
{
  return ![destination isEqualToString:[_owner collectionFolderPath]] &&
         !(modifiers & (NSAlternateKeyMask | NSCommandKeyMask)) &&
         [GWImageWriter writeDroppedPaths:paths ontoVolume:destination];
}

- (BOOL)dropPaths:(NSArray *)paths
    ontoDestination:(NSString *)destination
          operation:(NSDragOperation)operation
            atPoint:(NSValue *)point
              error:(NSString **)error
{
  if (operation == NSDragOperationNone) {
    if (error != NULL) {
      *error = @"the destination refuses the drop";
    }
    return NO;
  }
  if (point != nil) {
    [self expectArrivalOfPaths:paths atPoint:[point pointValue]];
  }
  return [[GWOperations sharedOperations] transferPaths:paths
                                               toFolder:destination
                                              operation:operation
                                                  error:error];
}

/* The icons appear when the folder reports the names, where they were
 * dropped and in the formation they were dragged in (S-CORE-091,
 * S-VIEW-035 b). */
- (void)expectArrivalOfPaths:(NSArray *)paths atPoint:(NSPoint)point
{
  NSArray *names = [paths valueForKey:@"lastPathComponent"];
  _arriving = [NSMutableSet setWithArray:names];
  if ([_dropOffsets count] == 0) {
    [_owner collectionWillReceiveNames:names atPoint:point];
    return;
  }
  for (NSString *name in names) {
    NSSize offset = [[_dropOffsets objectForKey:name] sizeValue];
    [_owner
        collectionWillReceiveNames:@[ name ]
                           atPoint:NSMakePoint(point.x + offset.width, point.y + offset.height)];
  }
}

- (BOOL)dropLink:(NSString *)link
    ontoDestination:(NSString *)destination
            atPoint:(NSValue *)point
              error:(NSString **)error
{
  if ([self refusesDrops] || [GWLocationFile fileNameForURL:link] == nil ||
      !GWPathIsWritable(destination)) {
    if (error != NULL) {
      *error = @"only a link can be dropped into a writable folder";
    }
    return NO;
  }
  NSString *written = [GWLocationFile writeLocationForURL:link inFolder:destination error:error];
  if (written == nil) {
    return NO;
  }
  if (point != nil) {
    /* The file arrives through the folder's watch like any other. */
    [_owner collectionWillReceiveNames:@[ [written lastPathComponent] ]
                               atPoint:[point pointValue]];
  }
  return YES;
}

+ (NSArray *)dropTypes
{
  return @[ NSFilenamesPboardType, NSURLPboardType, NSStringPboardType ];
}

/* The link a drag from another program carries, when it carries no files. */
static NSString *DraggedLink(NSPasteboard *board)
{
  if ([[board types] containsObject:NSFilenamesPboardType]) {
    return nil;
  }
  NSString *link = nil;
  if ([[board types] containsObject:NSURLPboardType]) {
    link = [[NSURL URLFromPasteboard:board] absoluteString];
  }
  if (link == nil) {
    link = [board stringForType:NSStringPboardType];
  }
  return [GWLocationFile fileNameForURL:link] != nil ? link : nil;
}

/* Items of a running operation may not be dragged, nor dropped on
 * (S-OPS-007a). */
static BOOL AnyPathIsBusy(NSArray *paths)
{
  for (NSString *path in paths) {
    if ([GWOperationQueue pathIsBusy:path]) {
      return YES;
    }
  }
  return NO;
}

- (NSString *)destinationAtPoint:(NSPoint)point
{
  GWItem *item = [_layout itemAtPoint:point];
  if (item != nil && item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path]) {
    return item.path;
  }
  return [_owner collectionFolderPath];
}

#pragma mark - Drag and drop

- (void)beginDragFromView:(NSView *)view event:(NSEvent *)event imageAt:(NSPoint)point
{
  NSArray *selected = [self selectedItems];
  if ([selected count] == 0 || AnyPathIsBusy([selected valueForKey:@"path"])) {
    return;
  }
  NSPasteboard *board = [NSPasteboard pasteboardWithName:NSDragPboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:[selected valueForKey:@"path"] forType:NSFilenamesPboardType];
  /* Every dragged icon where it sits (T-034, S-CORE-085); the toolkit
   * badges the pointer with the operation the target answers (S-CORE-086). */
  NSPoint origin = point;
  NSImage *picture =
      view == [_layout documentView] ? GWDragPictureOfItems(selected, _layout, &origin) : nil;
  if (picture == nil) {
    origin = point;
  }
  else if (event != nil) {
    /* The toolkit keeps the picture at the offset it has from this event,
     * which is already past the drag threshold: shift the picture by as
     * much, so it is held where the items were grabbed (S-CORE-085). */
    NSPoint now = [view convertPoint:[event locationInWindow] fromView:nil];
    origin.x += now.x - _pressPoint.x;
    origin.y += now.y - _pressPoint.y;
  }
  DragOffsets = [self offsetsOfItems:selected];
  [[GWSpringLoader sharedLoader] dragBegan];
  GWDragImage(view, picture ?: GWIconForItem([selected firstObject], 32), origin, event, board,
              view);
  DragOffsets = nil;
  [Highlighting dragLeft];
  [[GWSpringLoader sharedLoader] dragEnded];
}

/* Each item's icon centre relative to the pressed item's, by name. */
- (NSDictionary *)offsetsOfItems:(NSArray *)items
{
  GWItem *pressed = [_layout itemAtPoint:_pressPoint] ?: [items firstObject];
  NSRect held = [_layout rectOfPart:GWItemPartIcon forItem:pressed];
  NSMutableDictionary *offsets = [NSMutableDictionary dictionary];
  for (GWItem *item in items) {
    NSRect rect = [_layout rectOfPart:GWItemPartIcon forItem:item];
    if (NSIsEmptyRect(rect) || NSIsEmptyRect(held)) {
      return nil;
    }
    [offsets setObject:[NSValue valueWithSize:NSMakeSize(NSMidX(rect) - NSMidX(held),
                                                         NSMidY(rect) - NSMidY(held))]
                forKey:item.name];
  }
  return offsets;
}

- (NSDragOperation)operationForMoveInside:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  [self noteDragOver:info atPoint:point];
  [self highlightItem:nil];
  return [self answer:NSDragOperationMove forDrag:info];
}

- (void)noteDragOver:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  [[GWSpringLoader sharedLoader]
      dragOverCollection:self
                    item:[_layout itemAtPoint:point]
                   paths:[[info draggingPasteboard] propertyListForType:NSFilenamesPboardType]];
}

/* What a drop of info onto destination runs. */
- (NSDragOperation)dropOperationForDrag:(id<NSDraggingInfo>)info onto:(NSString *)destination
{
  if (GWDragIsCancelled()) {
    return NSDragOperationNone;
  }
  if (DraggedLink([info draggingPasteboard]) != nil) {
    /* A link becomes a location file: a copy whatever the keys (S-CORE-088). */
    return GWPathIsWritable(destination) && ![self refusesDrops] ? NSDragOperationCopy
                                                                 : NSDragOperationNone;
  }
  NSArray *paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  return [self operationForPaths:paths
                 ontoDestination:destination
                       modifiers:GWModifiersOfDrag(info)
                          mounts:GWMountsOfDragSession([info draggingSequenceNumber])];
}

/* The toolkit's answer for operation, with the pointer showing the operation
 * itself: a move keeps the plain arrow (S-CORE-086). */
- (NSDragOperation)answer:(NSDragOperation)operation forDrag:(id<NSDraggingInfo>)info
{
  if ([info draggingSource] == nil || operation == NSDragOperationNone) {
    return operation;
  }
  if (operation == NSDragOperationMove) {
    [[NSCursor arrowCursor] set];
  }
  else if (operation & NSDragOperationLink) {
    [[NSCursor dragLinkCursor] set];
  }
  else {
    [[NSCursor dragCopyCursor] set];
  }
  return GWAnswerForDrag(info, operation);
}

- (void)highlightItem:(GWItem *)item
{
  if ([(id)_layout respondsToSelector:@selector(setDropTargetItem:)]) {
    [_layout setDropTargetItem:item];
  }
  Highlighting = item != nil ? self : nil;
}

- (void)dragLeft
{
  [self highlightItem:nil];
}

/* The application shown at point that the drag is over, nil when there is
 * none or it is itself dragged.  *takes says whether it takes the dragged
 * documents: a drop on it opens them there, as on its Dock tile, and one it
 * does not take is refused (S-CORE-088). */
- (GWItem *)applicationUnderDrag:(id<NSDraggingInfo>)info atPoint:(NSPoint)point takes:(BOOL *)takes
{
  GWItem *item = [_layout itemAtPoint:point];
  NSArray *paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  if (item == nil || item.kind != GWItemKindFolder ||
      ![[item.path pathExtension] isEqualToString:@"app"] || [paths containsObject:item.path]) {
    return nil;
  }
  *takes = !GWDragIsCancelled() && DraggedLink([info draggingPasteboard]) == nil &&
           GWApplicationTakesDroppedPaths(item.path, paths, GWModifiersOfDrag(info));
  return item;
}

- (NSDragOperation)operationForDrag:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  /* Spring-loading hears every update (T-034, S-CORE-093). */
  [self noteDragOver:info atPoint:point];
  BOOL takes = NO;
  GWItem *application = [self applicationUnderDrag:info atPoint:point takes:&takes];
  if (application != nil) {
    [self highlightItem:takes ? application : nil];
    return [self answer:takes ? NSDragOperationCopy : NSDragOperationNone forDrag:info];
  }
  NSString *destination = [self destinationAtPoint:point];
  NSDragOperation operation = [self dropOperationForDrag:info onto:destination];
  BOOL onFolder = ![destination isEqualToString:[_owner collectionFolderPath]];
  [self highlightItem:onFolder && operation != NSDragOperationNone ? [_layout itemAtPoint:point]
                                                                   : nil];
  return [self answer:operation forDrag:info];
}

- (NSDragOperation)operationForDrag:(id<NSDraggingInfo>)info ontoFolder:(NSString *)folder
{
  return [self answer:[self dropOperationForDrag:info onto:folder] forDrag:info];
}

- (BOOL)performDrag:(id<NSDraggingInfo>)info atPoint:(NSPoint)point
{
  /* This window stays, the others opened for the drag close (T-034, S-CORE-096). */
  [[GWSpringLoader sharedLoader] dropInCollection:self];
  [self highlightItem:nil];
  BOOL takes = NO;
  GWItem *application = [self applicationUnderDrag:info atPoint:point takes:&takes];
  if (application != nil) {
    if (!takes) {
      return NO;
    }
    /* Once the drag has ended, as any drop runs; the application's icon
     * grows as the documents open (S-PLAT-311). */
    [self performSelector:@selector(openDropOnApplication:)
               withObject:@[
                 application, [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType]
               ]
               afterDelay:0];
    return YES;
  }
  NSString *destination = [self destinationAtPoint:point];
  BOOL onBackground = [destination isEqualToString:[_owner collectionFolderPath]];
  return [self performDrag:info
                      onto:destination
                   atPoint:onBackground ? [NSValue valueWithPoint:point] : nil];
}

- (BOOL)performDrag:(id<NSDraggingInfo>)info ontoFolder:(NSString *)folder
{
  [[GWSpringLoader sharedLoader] dropInCollection:self];
  return [self performDrag:info onto:folder atPoint:nil];
}

/* Runs the drop of info onto destination; point is where new icons land,
 * nil for a folder that is not the window's own. */
- (BOOL)performDrag:(id<NSDraggingInfo>)info onto:(NSString *)destination atPoint:(NSValue *)point
{
  NSString *link = DraggedLink([info draggingPasteboard]);
  if (link != nil) {
    return !GWDragIsCancelled() && [self dropLink:link
                                       ontoDestination:destination
                                               atPoint:point
                                                 error:NULL];
  }
  NSArray *paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  /* Not as an update: that would start the rest time again, and the folder
   * dropped on would spring open after the drop. */
  NSDragOperation operation = [self dropOperationForDrag:info onto:destination];
  if (operation == NSDragOperationNone || [paths count] == 0) {
    return NO;
  }
  /* (T-035) S-ISO-005: one image dropped on a volume's icon is written to
   * its disk after the erase question; with Option it is copied. */
  if ([self writeImagePaths:paths ontoDestination:destination modifiers:GWModifiersOfDrag(info)]) {
    return YES;
  }
  _dropOffsets = [info draggingSource] != nil ? DragOffsets : nil;
  /* The drop runs once the drag has ended, so the drag picture is gone
   * before any question the drop raises (T-034, S-CORE-085). */
  [self performSelector:@selector(runDrop:)
             withObject:@[ paths, destination, @(operation), point ?: (id)[NSNull null] ]
             afterDelay:0];
  return YES;
}

- (void)openDropOnApplication:(NSArray *)drop
{
  GWItem *application = [drop objectAtIndex:0];
  NSArray *paths = [drop objectAtIndex:1];
  [self openItems:@[ application ]
               by:^BOOL {
                 return [GWOpenWith openPaths:paths withApplication:application.path];
               }];
}

- (void)runDrop:(NSArray *)drop
{
  id point = [drop objectAtIndex:3];
  [self dropPaths:[drop objectAtIndex:0]
      ontoDestination:[drop objectAtIndex:1]
            operation:[[drop objectAtIndex:2] unsignedIntegerValue]
              atPoint:point == [NSNull null] ? nil : point
                error:NULL];
  _dropOffsets = nil;
}

@end
