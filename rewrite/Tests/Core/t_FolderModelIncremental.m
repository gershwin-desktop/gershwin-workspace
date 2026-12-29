/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A change in a large folder costs what changed, not the folder
 * (S-CORE-140): a report that names entries is answered by looking at those
 * entries alone and placing them by the order; a batch says where its items
 * went and came so a view can change its rows without reading the folder
 * again; the items that did not change stay the objects they were; and
 * reports that keep coming are gathered. */

#import "CoreTestSupport.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>

static FakeChangeSource *source;

static void Settle(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
  SpinRunLoop(0.12);
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
}

static void Fire(NSString *folder, NSArray *names)
{
  [source fire:(names != nil ? [NSSet setWithArray:names] : nil) forPath:folder];
}

static NSString *NameAt(NSUInteger i)
{
  return [NSString stringWithFormat:@"file%05lu.dat", (unsigned long)i];
}

/* What a view does with a batch: its rows after the batch, made from its
 * rows before by the batch alone. */
static NSArray *RowsAfter(GWFolderChange *change)
{
  NSMutableArray *rows = [NSMutableArray arrayWithArray:change.previousItems];
  [rows removeObjectsAtIndexes:change.removedIndexes];
  NSMutableDictionary *successors = [NSMutableDictionary dictionary];
  for (GWItem *item in change.changedItems) {
    [successors setObject:item forKey:item.identity];
  }
  [successors addEntriesFromDictionary:change.renamedItems];
  for (NSUInteger i = 0; i < [rows count]; i++) {
    GWItem *next = [successors objectForKey:[[rows objectAtIndex:i] identity]];
    if (next != nil) {
      [rows replaceObjectAtIndex:i withObject:next];
    }
  }
  [rows insertObjects:change.insertedItems atIndexes:change.insertedIndexes];
  return rows;
}

static BOOL SameObjects(NSArray *a, NSArray *b)
{
  if ([a count] != [b count]) {
    return NO;
  }
  for (NSUInteger i = 0; i < [a count]; i++) {
    if ([a objectAtIndex:i] != [b objectAtIndex:i]) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  @autoreleasepool {
    source = [[FakeChangeSource alloc] init];
    [GWFolderModel setChangeSource:source];
    NSString *folder = MakeTempFolder();
    const NSUInteger count = 10000;
    for (NSUInteger i = 0; i < count; i++) {
      WriteFile(folder, NameAt(i * 2), 0);
    }
    GWFolderModel *model = [GWFolderModel modelForPath:folder];
    RecordingObserver *observer = [[RecordingObserver alloc] init];
    [model addObserver:observer];
    Settle();
    GWFolderChange *change;

    START_SET("S-CORE-140 a named entry is looked at alone")
    PASS([model.items count] == count, "ten thousand items are listed")
    NSArray *before = model.items;
    NSUInteger listings = [GWFolderModel listingCount];
    NSUInteger updates = [GWFolderModel namedUpdateCount];
    NSUInteger comparisons = [GWFolderModel placementComparisonCount];
    WriteFile(folder, NameAt(5001), 0);
    Fire(folder, @[ NameAt(5001) ]);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings &&
             [GWFolderModel namedUpdateCount] == updates + 1,
         "the folder is not read again for one new file that the report names")
    PASS([model.items count] == count + 1 && [change.insertedItems count] == 1 &&
             [[[change.insertedItems lastObject] name] isEqual:NameAt(5001)],
         "the new item is published as inserted")
    comparisons = [GWFolderModel placementComparisonCount] - comparisons;
    PASS(comparisons < 64, "it is placed by the order: %lu comparisons among 10000 items",
         (unsigned long)comparisons)
    PASS([change.insertedIndexes count] == 1 && [change.insertedIndexes firstIndex] == 2501 &&
             [[[model.items objectAtIndex:2501] name] isEqual:NameAt(5001)],
         "the batch says where it went")
    PASS(change.previousItems == before || SameObjects(change.previousItems, before),
         "and what the items were before")
    PASS(!change.orderChanged && [change.removedIndexes count] == 0, "nothing else moved")
    PASS(SameObjects(RowsAfter(change), model.items),
         "a view gets the model's items by applying the batch to its rows")
    NSMutableArray *withoutNew = [NSMutableArray arrayWithArray:model.items];
    [withoutNew removeObjectAtIndex:2501];
    PASS(SameObjects(withoutNew, before), "every other item is the object it was")

    comparisons = [GWFolderModel placementComparisonCount];
    GWItem *found = [model.items objectAtIndex:7777];
    PASS([model indexOfItemWithIdentity:found.identity] == 7777 &&
             [model itemWithIdentity:found.identity] == found &&
             [model itemNamed:found.name] == found,
         "S-CORE-048 an item is found by identity and by name")
    comparisons = [GWFolderModel placementComparisonCount] - comparisons;
    PASS(comparisons < 40, "its position by the order, not by a search (%lu comparisons)",
         (unsigned long)comparisons)

    before = model.items;
    [[NSFileManager defaultManager]
        removeItemAtPath:[folder stringByAppendingPathComponent:NameAt(40)]
                   error:NULL];
    Fire(folder, @[ NameAt(40) ]);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings && [change.removedItems count] == 1 &&
             [change.removedIndexes firstIndex] == 20 && [model itemNamed:NameAt(40)] == nil,
         "a removed entry that is named goes the same way, with its old place")
    PASS(change.previousItems == before || SameObjects(change.previousItems, before),
         "the batch holds the items from before the removal")
    PASS(SameObjects(RowsAfter(change), model.items), "and applies to a view's rows")

    GWItem *old = [model itemNamed:NameAt(60)];
    NSUInteger place = [model indexOfItemWithIdentity:old.identity];
    WriteFile(folder, NameAt(60), 100);
    Fire(folder, @[ NameAt(60) ]);
    Settle();
    change = [observer.batches lastObject];
    PASS([change.changedItems count] == 1 && [change.changedItems lastObject] != old &&
             [model itemNamed:NameAt(60)].size == 100 && !change.orderChanged &&
             [model indexOfItemWithIdentity:old.identity] == place,
         "a changed entry is a new item at the old place")
    PASS(SameObjects(RowsAfter(change), model.items), "which a view puts in the old one's row")

    old = [model itemNamed:NameAt(80)];
    rename([[folder stringByAppendingPathComponent:NameAt(80)] fileSystemRepresentation],
           [[folder stringByAppendingPathComponent:@"zz-renamed.dat"] fileSystemRepresentation]);
    Fire(folder, @[ NameAt(80), @"zz-renamed.dat" ]);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings &&
             [[change.renamedItems objectForKey:old.identity] name] != nil &&
             [[[change.renamedItems objectForKey:old.identity] name] isEqual:@"zz-renamed.dat"] &&
             [change.insertedItems count] == 0 && [change.removedItems count] == 0,
         "a rename whose two names are reported is one rename, without a listing")
    PASS(change.orderChanged && [[[model.items lastObject] name] isEqual:@"zz-renamed.dat"],
         "and the batch says that the item moved in the order")

    old = [model itemNamed:NameAt(100)];
    rename([[folder stringByAppendingPathComponent:NameAt(100)] fileSystemRepresentation],
           [[folder stringByAppendingPathComponent:@"zz-second.dat"] fileSystemRepresentation]);
    Fire(folder, @[ @"zz-second.dat" ]);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings + 1 &&
             [[[change.renamedItems objectForKey:old.identity] name] isEqual:@"zz-second.dat"] &&
             [model itemNamed:NameAt(100)] == nil,
         "a rename of which only the new name is reported is found by reading the folder")
    END_SET("S-CORE-140 a named entry is looked at alone")

    START_SET("S-CORE-140 a whole comparison keeps what did not change")
    NSArray *before = model.items;
    NSUInteger listings = [GWFolderModel listingCount];
    NSUInteger batches = [observer.batches count];
    WriteFile(folder, NameAt(9001), 0);
    WriteFile(folder, NameAt(9003), 0);
    [[NSFileManager defaultManager]
        removeItemAtPath:[folder stringByAppendingPathComponent:NameAt(120)]
                   error:NULL];
    Fire(folder, nil);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings + 1 && [observer.batches count] == batches + 1,
         "a report that names nothing reads the folder once and publishes one batch")
    PASS([change.insertedItems count] == 2 && [change.removedItems count] == 1 &&
             [change.changedItems count] == 0 && !change.orderChanged,
         "with what came and went")
    PASS(SameObjects(RowsAfter(change), model.items), "which applies to a view's rows")
    NSMutableArray *kept = [NSMutableArray arrayWithArray:before];
    [kept removeObjectsAtIndexes:change.removedIndexes];
    NSMutableArray *now = [NSMutableArray arrayWithArray:model.items];
    [now removeObjectsAtIndexes:change.insertedIndexes];
    PASS(SameObjects(kept, now), "the 9999 other items are the objects they were")
    batches = [observer.batches count];
    Fire(folder, nil);
    Settle();
    PASS([observer.batches count] == batches, "a comparison that finds nothing publishes nothing")
    for (GWItem *item in model.items) {
      [item loadDecoration];
    }
    Fire(folder, nil);
    Settle();
    PASS([observer.batches count] == batches,
         "nor does one of items that were read in full meanwhile (%lu changed)",
         (unsigned long)[[[observer.batches lastObject] changedItems] count])

    before = model.items;
    model.sortKey = GWSortBySize;
    change = [observer.batches lastObject];
    PASS(change.orderChanged && [change.insertedItems count] == 0 &&
             SameObjects(change.previousItems, before) && [model.items count] == [before count] &&
             [[[model.items objectAtIndex:0] name] isEqual:NameAt(60)],
         "another order is a batch that says the order changed")
    GWItem *found = [model.items objectAtIndex:4321];
    PASS([model indexOfItemWithIdentity:found.identity] == 4321, "items are found in the new order")
    WriteFile(folder, NameAt(200), 5000);
    Fire(folder, @[ NameAt(200) ]);
    Settle();
    change = [observer.batches lastObject];
    PASS(change.orderChanged && [[[model.items objectAtIndex:0] name] isEqual:NameAt(200)],
         "a changed item that moves in the order says so")
    model.sortKey = GWSortByName;
    END_SET("S-CORE-140 a whole comparison keeps what did not change")

    START_SET("S-CORE-035 reports that keep coming are gathered")
    NSUInteger updates = [GWFolderModel namedUpdateCount] + [GWFolderModel listingCount];
    NSUInteger batches = [observer.batches count];
    for (NSUInteger i = 0; i < 20; i++) {
      NSString *name = [NSString stringWithFormat:@"burst%02lu.dat", (unsigned long)i];
      WriteFile(folder, name, 0);
      Fire(folder, @[ name ]);
      SpinRunLoop(0.005);
    }
    Settle();
    NSUInteger looks = [GWFolderModel namedUpdateCount] + [GWFolderModel listingCount] - updates;
    PASS([model itemNamed:@"burst00.dat"] != nil && [model itemNamed:@"burst19.dat"] != nil,
         "all twenty new files are shown")
    PASS(looks < 10 && [observer.batches count] - batches < 10,
         "twenty reports within a fifth of a second are %lu looks and %lu batches",
         (unsigned long)looks, (unsigned long)([observer.batches count] - batches))
    NSUInteger listings = [GWFolderModel listingCount];
    NSMutableArray *many = [NSMutableArray array];
    for (NSUInteger i = 0; i < 1500; i++) {
      NSString *name = [NSString stringWithFormat:@"many%04lu.dat", (unsigned long)i];
      WriteFile(folder, name, 0);
      [many addObject:name];
    }
    Fire(folder, many);
    Settle();
    change = [observer.batches lastObject];
    PASS([GWFolderModel listingCount] == listings + 1 && [change.insertedItems count] == 1500 &&
             SameObjects(RowsAfter(change), model.items),
         "a report of more than a thousand names is one reading of the folder off the main thread")
    listings = [GWFolderModel listingCount];
    [@"file00002.dat\n" writeToFile:[folder stringByAppendingPathComponent:@".hidden"]
                         atomically:NO
                           encoding:NSUTF8StringEncoding
                              error:NULL];
    Fire(folder, @[ @".hidden" ]);
    Settle();
    PASS([GWFolderModel listingCount] == listings + 1 && [model itemNamed:NameAt(2)] == nil,
         "S-CORE-009 the folder's list of hidden names is read with the folder")
    END_SET("S-CORE-035 reports that keep coming are gathered")

    [model removeObserver:observer];
    RemoveFolder(folder);
  }
  return 0;
}
