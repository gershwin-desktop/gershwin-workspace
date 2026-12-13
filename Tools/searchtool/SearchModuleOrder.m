/*
 * SearchModuleOrder.m - the order the search tool asks its modules in.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "SearchModuleOrder.h"
#import "FinderModulesProtocol.h"

static NSInteger costOfModule(id module)
{
  if ([module respondsToSelector:@selector(readsFileContents)] &&
      [module readsFileContents]) {
    return 2;
  }
  return [module metadataModule] ? 1 : 0;
}

NSArray *GWSearchModulesCheapestFirst(NSArray *modules)
{
  return [modules sortedArrayWithOptions:NSSortStable
                         usingComparator:^NSComparisonResult(id a, id b) {
                           NSInteger ca = costOfModule(a);
                           NSInteger cb = costOfModule(b);

                           return (ca == cb) ? NSOrderedSame
                                             : (ca < cb ? NSOrderedAscending : NSOrderedDescending);
                         }];
}
