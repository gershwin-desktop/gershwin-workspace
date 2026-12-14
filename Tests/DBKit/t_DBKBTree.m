/* t_DBKBTree.m - a DBKBTree on disk under random inserts and deletes keeps
 * its keys sorted, finds exactly the keys it holds, and gives back the same
 * keys after it is closed and opened again.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "Testing.h"
#import <Foundation/Foundation.h>

#import <DBKit/DBKBTree.h>
#import <DBKit/DBKBTreeNode.h>

/* Keys are unsigned longs, stored as a count followed by the values. */
@interface NumberKeys : NSObject <DBKBTreeDelegate>
@end

@implementation NumberKeys

- (unsigned long)nodesize
{
  return 512;
}

- (NSArray *)keysFromData:(NSData *)data withLength:(unsigned *)dlen
{
  NSMutableArray *keys = [NSMutableArray array];
  unsigned count;
  unsigned i;
  NSUInteger offset = sizeof(unsigned);

  [data getBytes:&count range:NSMakeRange(0, sizeof(unsigned))];
  for (i = 0; i < count; i++) {
    unsigned long key;

    [data getBytes:&key range:NSMakeRange(offset, sizeof(key))];
    [keys addObject:[NSNumber numberWithUnsignedLong:key]];
    offset += sizeof(key);
  }
  *dlen = offset;
  return keys;
}

- (NSData *)dataFromKeys:(NSArray *)keys
{
  NSMutableData *data = [NSMutableData data];
  unsigned count = [keys count];
  NSNumber *key;

  [data appendBytes:&count length:sizeof(count)];
  for (key in keys) {
    unsigned long value = [key unsignedLongValue];

    [data appendBytes:&value length:sizeof(value)];
  }
  return data;
}

- (NSComparisonResult)compareNodeKey:(id)akey withKey:(id)bkey
{
  return [(NSNumber *)akey compare:(NSNumber *)bkey];
}

@end

/* Appends the keys under node in order. */
static void collectKeys(DBKBTreeNode *node, NSMutableArray *out)
{
  NSArray *keys;
  NSUInteger i;

  if ([node isLoaded] == NO) {
    [node loadNodeData];
  }
  keys = [node keys];
  for (i = 0; i <= [keys count]; i++) {
    if ([node isLeaf] == NO) {
      collectKeys([[node subnodes] objectAtIndex:i], out);
    }
    if (i < [keys count]) {
      [out addObject:[keys objectAtIndex:i]];
    }
  }
}

static NSArray *treeKeys(DBKBTree *tree)
{
  NSMutableArray *keys = [NSMutableArray array];

  collectKeys([tree root], keys);
  return keys;
}

static NSArray *sortedKeys(NSSet *model)
{
  return [[model allObjects] sortedArrayUsingSelector:@selector(compare:)];
}

/* YES when the tree finds every key of the model and none of the others
   up to limit. */
static BOOL findsExactly(DBKBTree *tree, NSSet *model, unsigned long limit)
{
  BOOL exact = YES;
  unsigned long k;

  [tree begin];
  for (k = 0; k < limit && exact; k++) {
    NSNumber *key = [NSNumber numberWithUnsignedLong:k];
    NSUInteger index;
    BOOL found = ([tree nodeOfKey:key getIndex:&index] != nil);

    exact = (found == [model containsObject:key]);
  }
  [tree end];
  return exact;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_DBKBTree.%d", getpid()]];
  NumberKeys *delegate = [NumberKeys new];
  NSMutableSet *model = [NSMutableSet set];
  const unsigned long limit = 2000;
  DBKBTree *tree;
  int i;

  srandom(1);
  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  tree = [[DBKBTree alloc] initWithPath:path order:3 delegate:delegate];

  [tree begin];
  for (i = 0; i < 3000; i++) {
    NSNumber *key = [NSNumber numberWithUnsignedLong:random() % limit];

    [tree insertKey:key];
    [model addObject:key];
  }
  [tree end];
  PASS([treeKeys(tree) isEqual:sortedKeys(model)], "inserted keys come back sorted, once each");
  PASS(findsExactly(tree, model, limit), "the tree finds exactly the inserted keys");

  [tree begin];
  for (i = 0; i < 2500; i++) {
    NSNumber *key = [NSNumber numberWithUnsignedLong:random() % limit];

    [tree deleteKey:key];
    [model removeObject:key];
  }
  [tree end];
  PASS([treeKeys(tree) isEqual:sortedKeys(model)], "after deletes the remaining keys stay sorted");
  PASS(findsExactly(tree, model, limit), "the tree finds exactly the keys not deleted");

  [tree release];
  tree = [[DBKBTree alloc] initWithPath:path order:3 delegate:delegate];
  PASS([treeKeys(tree) isEqual:sortedKeys(model)], "a reopened tree holds the same keys");

  [tree begin];
  for (i = 0; i < 3000; i++) {
    NSNumber *key = [NSNumber numberWithUnsignedLong:random() % limit];

    [tree deleteKey:key];
    [model removeObject:key];
  }
  [tree end];
  PASS([treeKeys(tree) isEqual:sortedKeys(model)], "deleting nearly everything keeps the order");

  [tree release];
  [delegate release];
  [[NSFileManager defaultManager] removeFileAtPath:path handler:nil];
  [pool release];
  return 0;
}
