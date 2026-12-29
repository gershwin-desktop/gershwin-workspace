/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderModel.h"

@implementation GWFolderChange

- (instancetype)initWithInserted:(NSArray *)inserted
                         removed:(NSArray *)removed
                         changed:(NSArray *)changed
                         renamed:(NSDictionary *)renamed
                    orderChanged:(BOOL)orderChanged
{
  return [self initWithInserted:inserted
                        removed:removed
                        changed:changed
                        renamed:renamed
                   orderChanged:orderChanged
                  previousItems:nil
                 removedIndexes:nil
                insertedIndexes:nil];
}

- (instancetype)initWithInserted:(NSArray *)inserted
                         removed:(NSArray *)removed
                         changed:(NSArray *)changed
                         renamed:(NSDictionary *)renamed
                    orderChanged:(BOOL)orderChanged
                   previousItems:(NSArray *)previousItems
                  removedIndexes:(NSIndexSet *)removedIndexes
                 insertedIndexes:(NSIndexSet *)insertedIndexes
{
  self = [super init];
  if (self != nil) {
    _insertedItems = [inserted copy] ?: @[];
    _removedItems = [removed copy] ?: @[];
    _changedItems = [changed copy] ?: @[];
    _renamedItems = [renamed copy] ?: @{};
    _orderChanged = orderChanged;
    _previousItems = [previousItems copy];
    _removedIndexes = [removedIndexes copy] ?: [NSIndexSet indexSet];
    _insertedIndexes = [insertedIndexes copy] ?: [NSIndexSet indexSet];
  }
  return self;
}

- (BOOL)isEmpty
{
  return [_insertedItems count] == 0 && [_removedItems count] == 0 && [_changedItems count] == 0 &&
         [_renamedItems count] == 0 && !_orderChanged;
}

@end
