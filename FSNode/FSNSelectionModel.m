/*
 * FSNSelectionModel.m - which items of a file view are selected, and how
 * clicks, bands and keys change that.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNSelectionModel.h"
#import "FSNNameCompare.h"

const NSTimeInterval FSNTypeSelectTimeout = 1.0;

/* How a band combines with what was selected when it began. */
enum {
  FSNBandReplace = 0,
  FSNBandToggle,
  FSNBandUnion
};

@interface FSNSelectionModel (Private)
- (NSUInteger)indexOfItem:(id)item;
- (void)indexItems;
- (void)selectItems:(NSArray *)items;
- (void)toggleItem:(id)item;
- (id)firstSelectedItem;
- (id)lastSelectedItem;
- (void)setAnchor:(id)anchor;
- (void)setCursor:(id)cursor;
- (void)setShiftRange:(NSArray *)range;
- (NSArray *)itemsFrom:(id)a to:(id)b;
- (void)applyRangeTo:(id)item;
- (NSArray *)itemsInNameOrder;
- (id)itemFrom:(id)item inDirection:(FSNSelectionDirection)direction;
@end

@implementation FSNSelectionModel

- (void)dealloc
{
  RELEASE(_items);
  if (_itemIndexes != NULL)
    {
      NSFreeMapTable(_itemIndexes);
    }
  RELEASE(_selection);
  RELEASE(_anchor);
  RELEASE(_cursor);
  RELEASE(_shiftRange);
  RELEASE(_pendingReduce);
  RELEASE(_bandBase);
  RELEASE(_typeBuffer);
  [super dealloc];
}

- (id)initWithStyle:(FSNSelectionStyle)style
{
  self = [super init];
  if (self)
    {
      _style = style;
      _items = [NSArray new];
      _selection = [NSMutableIndexSet new];
      [self indexItems];
    }
  return self;
}

- (FSNSelectionStyle)style
{
  return _style;
}

- (void)setStyle:(FSNSelectionStyle)style
{
  _style = style;
  [self setShiftRange: nil];
}

- (void)setDelegate:(id<FSNSelectionModelDelegate>)delegate
{
  _delegate = delegate;
}

- (id<FSNSelectionModelDelegate>)delegate
{
  return _delegate;
}

- (void)setItems:(NSArray *)items
{
  NSArray *selected;
  NSArray *bandBase;
  NSUInteger i;
  BOOL same = ([items count] == [_items count]);

  /* Views hand their items over before every event; the same items in the
     same order must not lose the Shift range. */
  for (i = 0; same && i < [items count]; i++)
    same = ([items objectAtIndex: i] == [_items objectAtIndex: i]);
  if (same)
    return;

  selected = [self selectedItems];
  bandBase = (_bandBase != nil) ? [_items objectsAtIndexes: _bandBase] : nil;

  ASSIGNCOPY(_items, (items != nil) ? items : [NSArray array]);
  [self indexItems];

  /* Positions mean nothing in the new order: carry the items over. */
  [_selection removeAllIndexes];
  [self selectItems: selected];
  if (bandBase != nil)
    {
      NSMutableIndexSet *base = [NSMutableIndexSet indexSet];

      for (i = 0; i < [bandBase count]; i++)
        {
          NSUInteger at = [self indexOfItem: [bandBase objectAtIndex: i]];

          if (at != NSNotFound)
            {
              [base addIndex: at];
            }
        }
      ASSIGNCOPY(_bandBase, base);
    }

  if (_anchor && [self indexOfItem: _anchor] == NSNotFound)
    [self setAnchor: nil];
  if (_cursor && [self indexOfItem: _cursor] == NSNotFound)
    [self setCursor: nil];
  if (_pendingReduce && [self indexOfItem: _pendingReduce] == NSNotFound)
    DESTROY(_pendingReduce);
  /* A range computed over the old order means nothing in the new one. */
  [self setShiftRange: nil];
}

- (NSArray *)items
{
  return _items;
}

- (void)setSelectedItems:(NSArray *)items
{
  NSUInteger i;
  BOOL same = YES;

  /* Views hand their selection over before every event; when it is what
     the model already has, the Shift range must survive it. */
  for (i = 0; same && i < [items count]; i++)
    same = [self isItemSelected: [items objectAtIndex: i]];
  if (same && [items count] == [_selection count])
    return;

  [_selection removeAllIndexes];
  [self selectItems: items];
  /* A selection made elsewhere is not the result of the last Shift-click,
     so that range must not be taken out of it again. */
  [self setShiftRange: nil];
}

- (NSArray *)selectedItems
{
  return [_items objectsAtIndexes: _selection];
}

- (NSIndexSet *)selectedIndexes
{
  return AUTORELEASE([_selection copy]);
}

- (BOOL)isItemSelected:(id)item
{
  NSUInteger at = [self indexOfItem: item];

  return (at != NSNotFound && [_selection containsIndex: at]);
}

- (id)anchor
{
  return _anchor;
}

- (id)cursor
{
  return _cursor;
}

- (void)selectOnly:(id)item
{
  NSUInteger at = [self indexOfItem: item];

  [_selection removeAllIndexes];
  if (at != NSNotFound)
    {
      [_selection addIndex: at];
    }
  [self setAnchor: item];
  [self setCursor: item];
  [self setShiftRange: nil];
}

#pragma mark - Mouse

- (void)mouseDownOnItem:(id)item modifiers:(unsigned)modifiers
{
  DESTROY(_pendingReduce);

  if (item == nil || [self indexOfItem: item] == NSNotFound)
    return;

  if (modifiers & FSNSelectionModifierControl)
    return;

  if (modifiers & FSNSelectionModifierCommand)
    {
      [self toggleItem: item];
      /* Even a Command-click that deselects moves the anchor there: the
         reference's next Shift range starts from it. */
      [self setAnchor: item];
      [self setCursor: item];
      [self setShiftRange: nil];
      return;
    }

  if (modifiers & FSNSelectionModifierShift)
    {
      if (_style == FSNSelectionStyleIcon)
        {
          [self toggleItem: item];
          [self setAnchor: item];
          [self setCursor: item];
        }
      else
        {
          [self applyRangeTo: item];
        }
      return;
    }

  /* Option-click is a plain click. */
  if ([self isItemSelected: item] && [_selection count] > 1)
    {
      /* Keep the whole selection so it can be dragged; a list gives it up
         when the button comes up without a drag. */
      if (_style == FSNSelectionStyleList)
        ASSIGN(_pendingReduce, item);
      [self setAnchor: item];
      [self setCursor: item];
      [self setShiftRange: nil];
      return;
    }

  [self selectOnly: item];
}

- (void)mouseUpOnItem:(id)item dragged:(BOOL)dragged
{
  if (_pendingReduce != nil && _pendingReduce == item && dragged == NO)
    [self selectOnly: item];
  DESTROY(_pendingReduce);
}

- (void)mouseDownOnEmptySpaceWithModifiers:(unsigned)modifiers
{
  DESTROY(_pendingReduce);
  if (modifiers & (FSNSelectionModifierShift | FSNSelectionModifierCommand))
    return;
  [self deselectAllItems];
}

- (void)beginBandWithModifiers:(unsigned)modifiers
{
  ASSIGNCOPY(_bandBase, _selection);

  if ((modifiers & (FSNSelectionModifierShift | FSNSelectionModifierCommand)) == 0)
    _bandMode = FSNBandReplace;
  else if (_style == FSNSelectionStyleIcon)
    _bandMode = FSNBandToggle;
  else
    _bandMode = FSNBandUnion;
  [self setShiftRange: nil];
}

- (void)updateBandWithItems:(NSArray *)items
{
  NSMutableIndexSet *sel;
  NSUInteger i;

  if (_bandBase == nil)
    return;

  sel = [NSMutableIndexSet indexSet];
  if (_bandMode != FSNBandReplace)
    [sel addIndexes: _bandBase];

  for (i = 0; i < [items count]; i++)
    {
      NSUInteger at = [self indexOfItem: [items objectAtIndex: i]];

      if (at == NSNotFound)
        continue;
      if ([sel containsIndex: at] == NO)
        [sel addIndex: at];
      else if (_bandMode == FSNBandToggle && [_bandBase containsIndex: at])
        [sel removeIndex: at];
    }

  [_selection removeAllIndexes];
  [_selection addIndexes: sel];
}

- (void)endBand
{
  DESTROY(_bandBase);
  /* The next arrow key starts from what the band left selected. */
  if ([_selection count] > 0)
    {
      [self setCursor: [self lastSelectedItem]];
      if (_anchor == nil || [self isItemSelected: _anchor] == NO)
        [self setAnchor: [self firstSelectedItem]];
    }
}

#pragma mark - Keys

- (BOOL)moveInDirection:(FSNSelectionDirection)direction extend:(BOOL)extend
{
  id from = _cursor;
  id target;

  if ([_items count] == 0)
    return NO;

  if (from == nil && [_selection count] > 0)
    {
      from = (direction == FSNSelectionDirectionUp || direction == FSNSelectionDirectionLeft)
        ? [self firstSelectedItem] : [self lastSelectedItem];
    }

  if (from == nil)
    {
      /* An icon view starts at the top-left icon whichever arrow it is,
         as the classic desktop does; a list starts at the first row with
         Down and at the last one with Up. */
      if (_style == FSNSelectionStyleIcon || direction != FSNSelectionDirectionUp)
        {
          target = [_items objectAtIndex: 0];
        }
      else
        {
          target = [_items lastObject];
        }
      [self selectOnly: target];
      return YES;
    }

  target = [self itemFrom: from inDirection: direction];

  if (target == nil)
    {
      /* At an edge a plain arrow still collapses a multiple selection
         onto the item it would move from. */
      if (extend == NO && ([_selection count] != 1 || [self isItemSelected: from] == NO))
        {
          [self selectOnly: from];
          return YES;
        }
      return NO;
    }

  if (extend == NO)
    {
      [self selectOnly: target];
      return YES;
    }

  if (_style == FSNSelectionStyleIcon)
    {
      /* An icon view only ever adds the item moved to. */
      if ([self isItemSelected: target] == NO)
        {
          [self toggleItem: target];
        }
      [self setCursor: target];
      return YES;
    }

  if (_anchor == nil)
    [self setAnchor: from];
  if (_shiftRange == nil && [self isItemSelected: from])
    {
      /* The range we are about to replace starts as what the anchor
         already covers, so moving back gives the rows up again. */
      [self setShiftRange: [self itemsFrom: _anchor to: from]];
    }
  [self applyRangeTo: target];
  return YES;
}

- (BOOL)moveVerticallyUp:(BOOL)up toEnd:(BOOL)toEnd extend:(BOOL)extend
{
  if (toEnd == NO)
    {
      return [self moveInDirection: up ? FSNSelectionDirectionUp : FSNSelectionDirectionDown
                            extend: extend];
    }
  if ([_items count] == 0)
    {
      return NO;
    }
  [self selectOnly: up ? [_items objectAtIndex: 0] : [_items lastObject]];
  return YES;
}

- (BOOL)typeSelect:(NSString *)characters atTime:(NSTimeInterval)time
{
  NSArray *ordered;
  NSString *prefix;
  NSUInteger i;
  id found = nil;

  if ([characters length] == 0 || [_items count] == 0)
    return NO;

  if ([self isTypingAtTime: time])
    {
      prefix = [_typeBuffer stringByAppendingString: characters];
    }
  else if ([characters hasPrefix: @" "])
    {
      /* No name starts with the space bar: it looks inside instead. */
      return NO;
    }
  else
    {
      prefix = characters;
    }
  ASSIGN(_typeBuffer, prefix);
  _lastTypeTime = time;

  ordered = [self itemsInNameOrder];

  for (i = 0; i < [ordered count]; i++)
    {
      id item = [ordered objectAtIndex: i];
      NSString *name = [_delegate selectionModel: self nameOfItem: item];

      if ([name rangeOfString: prefix
                      options: (NSCaseInsensitiveSearch | NSAnchoredSearch)].location == 0)
        {
          found = item;
          break;
        }
      /* Without a match the reference lands on the name that would follow
         the typed text. */
      if (FSNCompareNames(name, prefix) == NSOrderedDescending)
        {
          found = item;
          break;
        }
    }

  if (found == nil)
    found = [ordered lastObject];

  [self selectOnly: found];
  return YES;
}

- (BOOL)isTypingAtTime:(NSTimeInterval)time
{
  return (_typeBuffer != nil && (time - _lastTypeTime) < FSNTypeSelectTimeout);
}

- (void)resetTypeSelect
{
  DESTROY(_typeBuffer);
  _lastTypeTime = 0;
}

- (BOOL)selectNextInNameOrder:(BOOL)forward
{
  NSArray *ordered = [self itemsInNameOrder];
  NSUInteger count = [ordered count];
  id from = _cursor;
  NSUInteger at;

  if (count == 0)
    return NO;

  if (from == nil && [_selection count] > 0)
    from = [self lastSelectedItem];

  if (from == nil)
    {
      [self selectOnly: forward ? [ordered objectAtIndex: 0] : [ordered lastObject]];
      return YES;
    }

  at = [ordered indexOfObjectIdenticalTo: from];
  if (forward && at + 1 < count)
    at++;
  else if (forward == NO && at > 0)
    at--;
  [self selectOnly: [ordered objectAtIndex: at]];
  return YES;
}

- (BOOL)selectAllItems
{
  if ([_selection count] == [_items count])
    return NO;
  [_selection addIndexesInRange: NSMakeRange(0, [_items count])];
  [self setShiftRange: nil];
  return YES;
}

- (BOOL)deselectAllItems
{
  BOOL changed = ([_selection count] > 0);

  [_selection removeAllIndexes];
  [self setAnchor: nil];
  [self setCursor: nil];
  [self setShiftRange: nil];
  return changed;
}

#pragma mark - Geometry

+ (NSUInteger)indexOfNeighborOfRect:(NSUInteger)index
                            inRects:(const NSRect *)rects
                              count:(NSUInteger)count
                          direction:(FSNSelectionDirection)direction
                            flipped:(BOOL)flipped
{
  NSRect from;
  NSUInteger best = NSNotFound;
  CGFloat bestDistance = 0;
  BOOL bestInLine = NO;
  NSUInteger i;
  BOOL horizontal = (direction == FSNSelectionDirectionLeft
                     || direction == FSNSelectionDirectionRight);
  /* +1 when the neighbor must lie toward larger coordinates. */
  int sign;

  if (index >= count)
    return NSNotFound;

  if (horizontal)
    sign = (direction == FSNSelectionDirectionRight) ? 1 : -1;
  else
    sign = ((direction == FSNSelectionDirectionDown) == flipped) ? 1 : -1;

  from = rects[index];

  for (i = 0; i < count; i++)
    {
      NSRect r = rects[i];
      CGFloat delta, across, distance;
      BOOL inLine;

      if (i == index)
        {
          continue;
        }

      if (horizontal)
        {
          inLine = (NSMaxY(r) > NSMinY(from) && NSMinY(r) < NSMaxY(from));
          delta = NSMidX(r) - NSMidX(from);
          across = fabs(NSMidY(r) - NSMidY(from));
        }
      else
        {
          inLine = (NSMaxX(r) > NSMinX(from) && NSMinX(r) < NSMaxX(from));
          delta = NSMidY(r) - NSMidY(from);
          across = fabs(NSMidX(r) - NSMidX(from));
        }
      delta *= sign;

      if (delta <= 0)
        {
          continue;
        }

      if (inLine)
        {
          distance = delta;
        }
      else if (across <= delta)
        {
          /* Icons placed by hand rarely line up: one within 45 degrees of
             the arrow still counts, after every lined-up one, and the more
             off course the further. A grid's next row never qualifies
             sideways, so moving never wraps. */
          distance = delta + 2 * across;
        }
      else
        {
          continue;
        }

      if (best == NSNotFound || (inLine && bestInLine == NO)
          || (inLine == bestInLine && distance < bestDistance))
        {
          best = i;
          bestDistance = distance;
          bestInLine = inLine;
        }
    }

  return best;
}

@end

@implementation FSNSelectionModel (Private)

- (NSUInteger)indexOfItem:(id)item
{
  /* The table holds position + 1, so an item it does not know reads 0. */
  uintptr_t stored = (item != nil) ? (uintptr_t)NSMapGet(_itemIndexes, item) : 0;

  return (stored == 0) ? NSNotFound : (NSUInteger)(stored - 1);
}

- (void)indexItems
{
  NSUInteger count = [_items count];
  NSUInteger i;

  if (_itemIndexes != NULL)
    {
      NSFreeMapTable(_itemIndexes);
    }
  /* Keyed by pointer: two items with equal names are still two items. */
  _itemIndexes = NSCreateMapTable(NSNonOwnedPointerMapKeyCallBacks,
                                  NSIntegerMapValueCallBacks, count);
  for (i = count; i > 0; i--)
    {
      /* Backwards, so an item listed twice reads as its first position. */
      NSMapInsert(_itemIndexes, [_items objectAtIndex: i - 1], (void *)(uintptr_t)i);
    }
}

- (void)selectItems:(NSArray *)items
{
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSUInteger at = [self indexOfItem: [items objectAtIndex: i]];

      if (at != NSNotFound)
        {
          [_selection addIndex: at];
        }
    }
}

- (void)toggleItem:(id)item
{
  NSUInteger at = [self indexOfItem: item];

  if (at == NSNotFound)
    {
      return;
    }
  if ([_selection containsIndex: at])
    {
      [_selection removeIndex: at];
    }
  else
    {
      [_selection addIndex: at];
    }
}

- (id)firstSelectedItem
{
  return ([_selection count] > 0) ? [_items objectAtIndex: [_selection firstIndex]] : nil;
}

- (id)lastSelectedItem
{
  return ([_selection count] > 0) ? [_items objectAtIndex: [_selection lastIndex]] : nil;
}

- (void)setAnchor:(id)anchor
{
  ASSIGN(_anchor, anchor);
}

- (void)setCursor:(id)cursor
{
  ASSIGN(_cursor, cursor);
}

- (void)setShiftRange:(NSArray *)range
{
  ASSIGN(_shiftRange, range);
}

- (NSArray *)itemsFrom:(id)a to:(id)b
{
  NSUInteger ia = [self indexOfItem: a];
  NSUInteger ib = [self indexOfItem: b];
  NSUInteger lo, hi;

  if (ia == NSNotFound || ib == NSNotFound)
    return [NSArray array];
  lo = MIN(ia, ib);
  hi = MAX(ia, ib);
  return [_items subarrayWithRange: NSMakeRange(lo, hi - lo + 1)];
}

/* Shift in a list: the range from the anchor to "item" replaces the range
   the previous Shift step added; everything else stays selected. */
- (void)applyRangeTo:(id)item
{
  NSArray *range;
  NSUInteger i;

  if (_anchor == nil || [self indexOfItem: _anchor] == NSNotFound)
    [self setAnchor: [_items objectAtIndex: 0]];

  range = [self itemsFrom: _anchor to: item];

  for (i = 0; i < [_shiftRange count]; i++)
    {
      NSUInteger at = [self indexOfItem: [_shiftRange objectAtIndex: i]];

      if (at != NSNotFound)
        {
          [_selection removeIndex: at];
        }
    }
  [self selectItems: range];
  [self setShiftRange: range];
  [self setCursor: item];
}

- (NSArray *)itemsInNameOrder
{
  NSMutableArray *pairs = [NSMutableArray arrayWithCapacity: [_items count]];
  NSMutableArray *ordered = [NSMutableArray arrayWithCapacity: [_items count]];
  NSUInteger i;

  for (i = 0; i < [_items count]; i++)
    {
      id item = [_items objectAtIndex: i];
      NSString *name = [_delegate selectionModel: self nameOfItem: item];

      [pairs addObject: [NSArray arrayWithObjects: (name ? name : @""), item, nil]];
    }
  /* The order the views sort by name in, so Tab never jumps around. */
  [pairs sortUsingComparator: ^NSComparisonResult(id a, id b) {
    return FSNCompareNames([a objectAtIndex: 0], [b objectAtIndex: 0]);
  }];
  for (i = 0; i < [pairs count]; i++)
    [ordered addObject: [[pairs objectAtIndex: i] objectAtIndex: 1]];
  return ordered;
}

- (id)itemFrom:(id)item inDirection:(FSNSelectionDirection)direction
{
  NSUInteger at;

  if ([_delegate respondsToSelector: @selector(selectionModel:itemFrom:inDirection:)])
    return [_delegate selectionModel: self itemFrom: item inDirection: direction];

  at = [self indexOfItem: item];
  if (at == NSNotFound)
    return nil;
  if (direction == FSNSelectionDirectionUp || direction == FSNSelectionDirectionLeft)
    return (at > 0) ? [_items objectAtIndex: at - 1] : nil;
  return (at + 1 < [_items count]) ? [_items objectAtIndex: at + 1] : nil;
}

@end
