/* FSNListRowModel.m - the rows of a list view with folders expanded inline.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import "FSNListRowModel.h"
#include <math.h>

/* Measured on the reference list view (16 point icons, 19 point rows). */
#define DISCLOSURE_COLUMN_WIDTH (26.0)
#define INDENT_PER_LEVEL (21.0)
#define DISCLOSURE_X (8.0)
#define DISCLOSURE_SIZE (9.0)
#define ICON_TEXT_GAP (7.0)

CGFloat FSNListIconXForDepth (NSUInteger depth)
{
  return DISCLOSURE_COLUMN_WIDTH + INDENT_PER_LEVEL * depth;
}

CGFloat FSNListTextXForDepth (NSUInteger depth, CGFloat iconSize)
{
  return FSNListIconXForDepth (depth) + iconSize + ICON_TEXT_GAP;
}

NSRect FSNListDisclosureRectForDepth (NSUInteger depth, CGFloat rowHeight)
{
  /* The reference puts the triangle a point above the row's middle, level
   * with the middle of the lower case letters rather than of the row. */
  CGFloat y = floor ((rowHeight - DISCLOSURE_SIZE) / 2.0) - 1.0;

  return NSMakeRect (DISCLOSURE_X + INDENT_PER_LEVEL * depth, y,
                     DISCLOSURE_SIZE, DISCLOSURE_SIZE);
}

NSRect FSNListDisclosureHitRectForDepth (NSUInteger depth, CGFloat rowHeight)
{
  /* The triangle alone is a small target; the whole space in front of the
   * icon belongs to it. */
  return NSMakeRect (INDENT_PER_LEVEL * depth, 0,
                     DISCLOSURE_COLUMN_WIDTH - 1.0, rowHeight);
}


@implementation FSNListRowModel

- (id)initWithKeyOfItem:(NSString *(^)(id item))block
{
  self = [super init];
  if (self)
    {
      keyOfItem = [block copy];
      children = [NSMutableDictionary new];
      parents = [NSMutableDictionary new];
      itemsByKey = [NSMutableDictionary new];
      expanded = [NSMutableSet new];
      rows = [NSMutableArray new];
      depths = [NSMutableArray new];
      rowIndex = [NSMutableDictionary new];
    }
  return self;
}

- (void)dealloc
{
  [keyOfItem release];
  [rootKey release];
  [children release];
  [parents release];
  [itemsByKey release];
  [expanded release];
  [rows release];
  [depths release];
  [rowIndex release];
  [super dealloc];
}

- (void)resetWithRootKey:(NSString *)key keepExpanded:(BOOL)keep
{
  if (keep == NO)
    {
      [expanded removeAllObjects];
    }
  [children removeAllObjects];
  [parents removeAllObjects];
  [itemsByKey removeAllObjects];
  [rows removeAllObjects];
  [depths removeAllObjects];
  [rowIndex removeAllObjects];
  [rootKey release];
  rootKey = [key copy];
}

- (NSString *)rootKey
{
  return rootKey;
}

- (void)forgetKey:(NSString *)key
{
  [self forgetChildrenOfKey: key];
  [parents removeObjectForKey: key];
  [itemsByKey removeObjectForKey: key];
  [expanded removeObject: key];
}

- (void)forgetChildrenOfKey:(NSString *)key
{
  NSArray *kids = [children objectForKey: key];
  NSUInteger i;

  for (i = 0; i < [kids count]; i++)
    {
      [self forgetKey: keyOfItem ([kids objectAtIndex: i])];
    }
  [children removeObjectForKey: key];
}

- (void)setChildren:(NSArray *)newItems ofKey:(NSString *)key
{
  NSArray *old = [children objectForKey: key];
  NSMutableSet *kept = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [newItems count]; i++)
    {
      id item = [newItems objectAtIndex: i];
      NSString *itemKey = keyOfItem (item);

      [kept addObject: itemKey];
      [parents setObject: key forKey: itemKey];
      [itemsByKey setObject: item forKey: itemKey];
    }
  /* What is not listed any more takes its own items with it. */
  for (i = 0; i < [old count]; i++)
    {
      NSString *itemKey = keyOfItem ([old objectAtIndex: i]);

      if ([kept containsObject: itemKey] == NO)
        {
          [self forgetKey: itemKey];
        }
    }
  [children setObject: [NSMutableArray arrayWithArray: newItems] forKey: key];
}

- (NSArray *)childrenOfKey:(NSString *)key
{
  return [children objectForKey: key];
}

/* The table of items by key answers whether an item is there; its place
 * among its siblings is found by identity, without asking every sibling for
 * its key.  With every search result a sibling of all the others, asking
 * took 20 s to add 40000 of them. */
- (void)addChild:(id)item toKey:(NSString *)key
{
  NSMutableArray *kids = [children objectForKey: key];
  NSString *itemKey = keyOfItem (item);
  id old = [itemsByKey objectForKey: itemKey];
  NSUInteger index = NSNotFound;

  if (kids == nil)
    {
      kids = [NSMutableArray array];
      [children setObject: kids forKey: key];
    }
  if (old != nil && [[parents objectForKey: itemKey] isEqual: key])
    {
      index = [kids indexOfObjectIdenticalTo: old];
    }
  if (index != NSNotFound)
    {
      [kids replaceObjectAtIndex: index withObject: item];
    }
  else
    {
      [kids addObject: item];
    }
  [parents setObject: key forKey: itemKey];
  [itemsByKey setObject: item forKey: itemKey];
}

- (id)removeItemWithKey:(NSString *)key
{
  NSArray *removed = [self removeItemsWithKeys: [NSArray arrayWithObject: key]];

  return [removed count] > 0 ? [removed objectAtIndex: 0] : nil;
}

- (NSArray *)removeItemsWithKeys:(NSArray *)keys
{
  NSMutableArray *removed = [NSMutableArray array];
  NSHashTable *gone = [NSHashTable hashTableWithOptions:
                                     NSPointerFunctionsObjectPointerPersonality];
  NSMutableSet *folders = [NSMutableSet set];
  NSUInteger i;

  for (i = 0; i < [keys count]; i++)
    {
      NSString *key = [keys objectAtIndex: i];
      id item = [itemsByKey objectForKey: key];

      if (item != nil && [gone containsObject: item] == NO)
        {
          [gone addObject: item];
          [removed addObject: item];
          [folders addObject: [parents objectForKey: key]];
          [self forgetKey: key];
        }
    }
  for (NSString *folder in folders)
    {
      NSMutableArray *kids = [children objectForKey: folder];
      NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];

      for (i = 0; i < [kids count]; i++)
        {
          if ([gone containsObject: [kids objectAtIndex: i]])
            {
              [indexes addIndex: i];
            }
        }
      [kids removeObjectsAtIndexes: indexes];
    }
  return removed;
}

- (id)itemWithKey:(NSString *)key
{
  return [itemsByKey objectForKey: key];
}

- (NSString *)parentKeyOfKey:(NSString *)key
{
  return [parents objectForKey: key];
}

- (void)setExpanded:(BOOL)flag forKey:(NSString *)key
{
  if (flag)
    {
      [expanded addObject: key];
    }
  else
    {
      [expanded removeObject: key];
    }
}

- (BOOL)isExpanded:(NSString *)key
{
  return [expanded containsObject: key];
}

- (void)collectVisibleExpandedUnder:(NSString *)key into:(NSMutableArray *)result
{
  NSArray *items = [children objectForKey: key];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSString *itemKey = keyOfItem ([items objectAtIndex: i]);

      if ([expanded containsObject: itemKey])
        {
          [result addObject: itemKey];
          [self collectVisibleExpandedUnder: itemKey into: result];
        }
    }
}

- (NSArray *)visibleExpandedKeys
{
  NSMutableArray *result = [NSMutableArray array];

  if (rootKey != nil)
    {
      [self collectVisibleExpandedUnder: rootKey into: result];
    }
  return result;
}

- (BOOL)expandRecursivelyFromKey:(NSString *)key
                    isExpandable:(BOOL (^)(id item))expandable
                    loadChildren:(NSArray *(^)(NSString *key))load
                         maxRows:(NSUInteger)maxRows
{
  NSMutableArray *queue = [NSMutableArray arrayWithObject: key];
  NSUInteger added = 0;

  /* Level by level, so what the limit leaves out is the deepest part. */
  while ([queue count] > 0)
    {
      NSString *folder = [[[queue objectAtIndex: 0] retain] autorelease];
      NSArray *items = load (folder);
      NSUInteger i;

      [queue removeObjectAtIndex: 0];
      if (items == nil)
        {
          [expanded removeObject: folder];
          continue;
        }
      [self setChildren: items ofKey: folder];
      [expanded addObject: folder];
      added += [items count];
      if (added > maxRows)
        {
          return NO;
        }
      for (i = 0; i < [items count]; i++)
        {
          id item = [items objectAtIndex: i];

          if (expandable (item))
            {
              [queue addObject: keyOfItem (item)];
            }
        }
    }
  return YES;
}

- (BOOL)isKey:(NSString *)key below:(NSString *)ancestor
{
  NSString *parent = [parents objectForKey: key];

  while (parent != nil)
    {
      if ([parent isEqual: ancestor])
        {
          return YES;
        }
      parent = [parents objectForKey: parent];
    }
  return NO;
}

- (void)collapseRecursivelyFromKey:(NSString *)key
{
  NSEnumerator *e = [[expanded allObjects] objectEnumerator];
  NSString *other;

  [expanded removeObject: key];
  while ((other = [e nextObject]) != nil)
    {
      if ([self isKey: other below: key])
        {
          [expanded removeObject: other];
        }
    }
}

- (void)sortUsingComparator:(NSComparator)cmp
{
  NSEnumerator *e = [children objectEnumerator];
  NSMutableArray *items;

  while ((items = [e nextObject]) != nil)
    {
      [items sortUsingComparator: cmp];
    }
}

- (void)appendRowsUnder:(NSString *)key depth:(NSUInteger)depth
{
  NSArray *items = [children objectForKey: key];
  NSNumber *depthNumber = [NSNumber numberWithUnsignedInteger: depth];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      id item = [items objectAtIndex: i];
      NSString *itemKey = keyOfItem (item);

      [rowIndex setObject: [NSNumber numberWithUnsignedInteger: [rows count]]
                   forKey: itemKey];
      [rows addObject: item];
      [depths addObject: depthNumber];
      if ([expanded containsObject: itemKey])
        {
          [self appendRowsUnder: itemKey depth: depth + 1];
        }
    }
}

- (void)rebuildRows
{
  [rows removeAllObjects];
  [depths removeAllObjects];
  [rowIndex removeAllObjects];
  if (rootKey != nil)
    {
      [self appendRowsUnder: rootKey depth: 0];
    }
}

- (NSArray *)rows
{
  return rows;
}

- (NSUInteger)depthOfRow:(NSUInteger)row
{
  return [[depths objectAtIndex: row] unsignedIntegerValue];
}

- (NSUInteger)rowOfKey:(NSString *)key
{
  NSNumber *row = [rowIndex objectForKey: key];

  return row ? [row unsignedIntegerValue] : NSNotFound;
}

@end
