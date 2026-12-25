/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSelection.h"
#import "GWItem.h"

@implementation GWSelection {
  NSArray *_ordered;        /* every identity, in model order */
  NSDictionary *_positions; /* identity -> NSNumber index: constant time lookup */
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
    _ordered = @[];
    _positions = @{};
    _selected = [NSMutableSet set];
  }
  return self;
}

#pragma mark - Reading

- (NSArray *)identities
{
  NSMutableArray *result = [NSMutableArray arrayWithCapacity:[_selected count]];
  for (GWItemIdentity *identity in _ordered) {
    if ([_selected containsObject:identity]) {
      [result addObject:identity];
    }
  }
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
  NSNumber *position = identity != nil ? [_positions objectForKey:identity] : nil;
  return position != nil ? [position integerValue] : -1;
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
  if (identities == _ordered || [identities isEqualToArray:_ordered]) {
    return;
  }
  NSMutableDictionary *positions = [NSMutableDictionary dictionaryWithCapacity:[identities count]];
  [identities enumerateObjectsUsingBlock:^(id identity, NSUInteger index, BOOL *stop) {
    [positions setObject:@(index) forKey:identity];
  }];
  _ordered = [identities copy];
  _positions = positions;
  /* A file added, a new sort or an opened folder moves the rows; the anchor
   * and the cursor stay with their items, as a row index would point at
   * another item now and a Shift range from it would take in rows the user
   * never meant (S-CORE-053).  Without its anchor the range is forgotten. */
  if (_anchor != nil && [positions objectForKey:_anchor] == nil) {
    _anchor = nil;
    _range = nil;
  }
  if (_cursor != nil && [positions objectForKey:_cursor] == nil) {
    _cursor = nil;
  }
  NSMutableSet *kept = [NSMutableSet setWithCapacity:[_selected count]];
  for (GWItemIdentity *identity in _selected) {
    if ([positions objectForKey:identity] != nil) {
      [kept addObject:identity];
    }
  }
  [self replaceSelectionWith:kept];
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
    NSArray *current = [self identities];
    start = [current count] > 0 ? [self positionOf:[current objectAtIndex:0]] : end;
  }
  if (_anchor == nil) {
    _anchor = [_ordered objectAtIndex:(NSUInteger)start];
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
  NSRange range = NSMakeRange((NSUInteger)MIN(first, last), (NSUInteger)labs(last - first) + 1);
  return [NSSet setWithArray:[_ordered subarrayWithRange:range]];
}

- (void)moveCursorTo:(GWItemIdentity *)identity
{
  if ([self positionOf:identity] >= 0) {
    _cursor = identity;
  }
}

- (void)selectAll
{
  [self replaceSelectionWith:[NSSet setWithArray:_ordered]];
}

- (void)clear
{
  _anchor = _cursor = nil;
  _range = nil;
  [self replaceSelectionWith:[NSSet set]];
}

- (void)setSelectedIdentities:(NSArray *)identities
{
  NSMutableSet *known = [NSMutableSet setWithCapacity:[identities count]];
  for (GWItemIdentity *identity in identities) {
    if ([self positionOf:identity] >= 0) {
      [known addObject:identity];
    }
  }
  /* Set from outside: the Shift range starts afresh (S-CORE-053). */
  _anchor = _cursor = nil;
  _range = nil;
  [self replaceSelectionWith:known];
}

@end
