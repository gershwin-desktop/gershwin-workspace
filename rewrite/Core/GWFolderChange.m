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
  self = [super init];
  if (self != nil) {
    _insertedItems = [inserted copy] ?: @[];
    _removedItems = [removed copy] ?: @[];
    _changedItems = [changed copy] ?: @[];
    _renamedItems = [renamed copy] ?: @{};
    _orderChanged = orderChanged;
  }
  return self;
}

- (BOOL)isEmpty
{
  return [_insertedItems count] == 0 && [_removedItems count] == 0 && [_changedItems count] == 0 &&
         [_renamedItems count] == 0 && !_orderChanged;
}

@end
