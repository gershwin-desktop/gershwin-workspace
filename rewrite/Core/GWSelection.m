/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSelection.h"
#import "GWItem.h"

/* An order handed over as an array (-setOrderedIdentities:).  The table of
 * places is made when a place is first asked for. */
@interface GWArraySelectionOrder : NSObject <GWSelectionOrder>
- (instancetype)initWithIdentities:(NSArray *)identities;
@property (nonatomic, readonly) NSArray *identities;
@end

@implementation GWArraySelectionOrder {
  NSDictionary *_positions;
}

- (instancetype)initWithIdentities:(NSArray *)identities
{
  self = [super init];
  if (self != nil) {
    _identities = [identities copy];
  }
  return self;
}

- (NSUInteger)selectionOrderCount
{
  return [_identities count];
}

- (GWItemIdentity *)selectionOrderIdentityAtIndex:(NSUInteger)index
{
  return [_identities objectAtIndex:index];
}

- (NSUInteger)selectionOrderIndexOfIdentity:(GWItemIdentity *)identity
{
  if (_positions == nil) {
    NSMutableDictionary *positions =
        [NSMutableDictionary dictionaryWithCapacity:[_identities count]];
    [_identities enumerateObjectsUsingBlock:^(id each, NSUInteger index, BOOL *stop) {
      [positions setObject:@(index) forKey:each];
    }];
    _positions = positions;
  }
  NSNumber *position = [_positions objectForKey:identity];
  return position != nil ? [position unsignedIntegerValue] : NSNotFound;
}

@end

@implementation GWSelection {
  /* The order as an array, when it was handed over as one. */
  GWArraySelectionOrder *_ownOrder;
  NSMutableSet *_selected;
  /* The items the last Shift range covered, which the next one from the
   * same anchor replaces.  Kept by identity, not by position, so a range
   * means the same items after the rows moved (S-CORE-053). */
  NSSet *_range;
  NSInteger _gestureDepth;
  BOOL _dirty;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _selected = [NSMutableSet set];
  }
  return self;
}

#pragma mark - Reading

- (NSIndexSet *)indexes
{
  id<GWSelectionOrder> order = _order;
  NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
  if ([_selected count] == 0) {
    return indexes;
  }
  if ([self coversOrder]) {
    [indexes addIndexesInRange:NSMakeRange(0, [order selectionOrderCount])];
    return indexes;
  }
  for (GWItemIdentity *identity in _selected) {
    NSUInteger index = [order selectionOrderIndexOfIdentity:identity];
    if (index != NSNotFound) {
      [indexes addIndex:index];
    }
  }
  return indexes;
}

- (BOOL)coversOrder
{
  NSUInteger count = [_selected count];
  return count > 0 && count == [_order selectionOrderCount];
}

- (NSArray *)identities
{
  id<GWSelectionOrder> order = _order;
  NSMutableArray *result = [NSMutableArray arrayWithCapacity:[_selected count]];
  [[self indexes] enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
    [result addObject:[order selectionOrderIdentityAtIndex:index]];
  }];
  return result;
}

- (BOOL)containsIdentity:(GWItemIdentity *)identity
{
  return [_selected containsObject:identity];
}

- (NSUInteger)count
{
  return [_selected count];
}

- (NSInteger)positionOf:(GWItemIdentity *)identity
{
  NSUInteger index = identity != nil ? [_order selectionOrderIndexOfIdentity:identity] : NSNotFound;
  return index != NSNotFound ? (NSInteger)index : -1;
}

#pragma mark - Reporting

/* Replaces the selected set and reports once the gesture is over. */
- (void)replaceSelectionWith:(NSSet *)identities
{
  if ([identities isEqualToSet:_selected]) {
    return;
  }
  _selected = [identities mutableCopy];
  _dirty = YES;
  [self reportIfSettled];
}

- (void)reportIfSettled
{
  if (_gestureDepth > 0 || !_dirty) {
    return;
  }
  _dirty = NO;
  [self.observer selectionDidChange:self];
}

- (void)beginGesture
{
  _gestureDepth++;
}

- (void)endGesture
{
  if (_gestureDepth > 0) {
    _gestureDepth--;
  }
  [self reportIfSettled];
}

#pragma mark - Order

- (void)setOrderedIdentities:(NSArray *)identities
{
  if (_ownOrder != nil && _order == _ownOrder &&
      (identities == _ownOrder.identities || [identities isEqualToArray:_ownOrder.identities])) {
    return;
  }
  _ownOrder = [[GWArraySelectionOrder alloc] initWithIdentities:identities];
  _order = _ownOrder;
  [self orderDidChange];
}

- (void)setOrder:(id<GWSelectionOrder>)order
{
  _order = order;
  if (order != _ownOrder) {
    _ownOrder = nil;
  }
}

/* A file added, a new sort or an opened folder moves the rows; the anchor
 * and the cursor stay with their items, as a row index would point at
 * another item now and a Shift range from it would take in rows the user
 * never meant (S-CORE-053).  Without its anchor the range is forgotten. */
- (void)orderDidChange
{
  if (_anchor != nil && [self positionOf:_anchor] < 0) {
    _anchor = nil;
    _range = nil;
  }
  if (_cursor != nil && [self positionOf:_cursor] < 0) {
    _cursor = nil;
  }
  if ([_selected count] == 0) {
    return;
  }
  NSMutableSet *kept = [NSMutableSet setWithCapacity:[_selected count]];
  for (GWItemIdentity *identity in _selected) {
    if ([self positionOf:identity] >= 0) {
      [kept addObject:identity];
    }
  }
  [self replaceSelectionWith:kept];
}

- (void)orderDidChangeRemoving:(NSArray *)identities
{
  BOOL changed = NO;
  for (GWItemIdentity *identity in identities) {
    if (_anchor != nil && [identity isEqual:_anchor]) {
      _anchor = nil;
      _range = nil;
    }
    if (_cursor != nil && [identity isEqual:_cursor]) {
      _cursor = nil;
    }
    if ([_selected containsObject:identity]) {
      [_selected removeObject:identity];
      changed = YES;
    }
  }
  if (changed) {
    _dirty = YES;
    [self reportIfSettled];
  }
}

#pragma mark - Gestures

- (void)selectOnly:(GWItemIdentity *)identity
{
  if ([self positionOf:identity] < 0) {
    return;
  }
  _anchor = _cursor = identity;
  _range = nil;
  [self replaceSelectionWith:[NSSet setWithObject:identity]];
}

- (void)toggle:(GWItemIdentity *)identity
{
  if ([self positionOf:identity] < 0) {
    return;
  }
  /* In place: toggling thousands of items one by one must stay linear. */
  if ([_selected containsObject:identity]) {
    [_selected removeObject:identity];
  }
  else {
    [_selected addObject:identity];
  }
  _anchor = _cursor = identity;
  _range = nil;
  _dirty = YES;
  [self reportIfSettled];
}

- (void)extendTo:(GWItemIdentity *)identity
{
  NSInteger end = [self positionOf:identity];
  if (end < 0) {
    return;
  }
  NSInteger start = [self positionOf:_anchor];
  if (start < 0) {
    start = [self positionOf:_cursor];
  }
  if (start < 0) {
    /* No range yet: start at the first selected item, else here. */
    NSUInteger first = [[self indexes] firstIndex];
    start = first != NSNotFound ? (NSInteger)first : end;
  }
  if (_anchor == nil) {
    _anchor = [_order selectionOrderIdentityAtIndex:(NSUInteger)start];
  }
  /* The new range takes the place of the last one from this anchor; what
   * was selected apart from it stays (S-CORE-058). */
  NSSet *range = [self identitiesFrom:start to:end];
  NSMutableSet *selected = [_selected mutableCopy];
  if (_range != nil) {
    [selected minusSet:_range];
  }
  [selected unionSet:range];
  _range = range;
  _cursor = identity;
  [self replaceSelectionWith:selected];
}

- (NSSet *)identitiesFrom:(NSInteger)first to:(NSInteger)last
{
  id<GWSelectionOrder> order = _order;
  NSUInteger low = (NSUInteger)MIN(first, last), high = (NSUInteger)MAX(first, last);
  NSMutableSet *range = [NSMutableSet setWithCapacity:high - low + 1];
  for (NSUInteger index = low; index <= high; index++) {
    [range addObject:[order selectionOrderIdentityAtIndex:index]];
  }
  return range;
}

- (void)moveCursorTo:(GWItemIdentity *)identity
{
  if ([self positionOf:identity] >= 0) {
    _cursor = identity;
  }
}

- (void)selectAll
{
  NSUInteger count = [_order selectionOrderCount];
  [self replaceSelectionWith:count > 0 ? [self identitiesFrom:0 to:(NSInteger)count - 1]
                                       : [NSSet set]];
}

- (void)clear
{
  _anchor = _cursor = nil;
  _range = nil;
  [self replaceSelectionWith:[NSSet set]];
}

- (void)setSelectedIdentities:(NSArray *)identities
{
  NSMutableArray *known = [NSMutableArray arrayWithCapacity:[identities count]];
  for (GWItemIdentity *identity in identities) {
    if ([self positionOf:identity] >= 0) {
      [known addObject:identity];
    }
  }
  [self setSelectedShownIdentities:known];
}

- (void)setSelectedShownIdentities:(NSArray *)identities
{
  /* Set from outside: the Shift range starts afresh (S-CORE-053). */
  _anchor = _cursor = nil;
  _range = nil;
  [self replaceSelectionWith:[NSSet setWithArray:identities]];
}

@end
