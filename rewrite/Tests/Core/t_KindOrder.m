/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* An order by kind opens no file (S-CORE-132): a listed file that nothing
 * read goes by what the listing knows of it; the kind shown is what the
 * file says once it was read; and an item whose file says another kind
 * than its order went by is replaced in its model, so it moves to where
 * its kind belongs.  Pinned by counting the item's trips to the files. */

#import "CoreTestSupport.h"
#import "GWFolderListing.h"
#import "GWItemPrivate.h"
#import "GWSort.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>

/* The header of a fixed-address program, which is all its role is read from. */
static void WriteProgram(NSString *folder, NSString *name, mode_t mode)
{
  NSMutableData *image = [NSMutableData dataWithLength:128];
  unsigned char *b = [image mutableBytes];
  memcpy(b, "\177ELF", 4);
  b[4] = 2;  /* 64 bit */
  b[5] = 1;  /* little end first */
  b[16] = 2; /* a program */
  NSString *path = [folder stringByAppendingPathComponent:name];
  [image writeToFile:path atomically:NO];
  chmod([path fileSystemRepresentation], mode);
}

static GWItem *Named(NSArray *items, NSString *name)
{
  for (GWItem *item in items) {
    if ([item.name isEqualToString:name]) {
      return item;
    }
  }
  return nil;
}

static void Settle(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
  SpinRunLoop(0.12);
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    for (NSUInteger i = 0; i < 40; i++) {
      WriteFile(folder, [NSString stringWithFormat:@"data%02lu", (unsigned long)i], 100);
    }
    WriteFile(folder, @"notes.txt", 100);
    WriteFile(folder, @"script", 100);
    chmod([[folder stringByAppendingPathComponent:@"script"] fileSystemRepresentation], 0755);
    WriteFile(folder, @"libz.so.1.2", 100);
    WriteProgram(folder, @"tool", 0755);
    WriteProgram(folder, @"zeta", 0644);

    NSArray *items = nil, *sorted = nil;
    GWItem *quiet = nil, *tool = nil, *script = nil;

    START_SET("an order by kind opens no file")
    GWItemReads = (GWItemReadCounts){ 0 };
    /* Kept past the set's pool. */
    items = [[GWFolderListing itemsInFolder:folder] retain];
    sorted = [GWSortedItems(items, GWSortByKind, YES) retain];
    PASS(GWItemReads.headers == 0 && GWItemReads.classic == 0,
         "no file is opened for the order (%lu headers)", GWItemReads.headers)
    PASS(GWItemReads.attributes == [items count] - 2,
         "a file no name explains is asked for its permissions, once (%lu)", GWItemReads.attributes)
    quiet = Named(items, @"zeta");
    tool = Named(items, @"tool");
    script = Named(items, @"script");
    PASS([sorted indexOfObjectIdenticalTo:tool] > [sorted indexOfObjectIdenticalTo:quiet] + 1 &&
             [sorted indexOfObjectIdenticalTo:script] + 1 == [sorted indexOfObjectIdenticalTo:tool],
         "files that may run stand together, after the documents")
    PASS_EQUAL(Named(items, @"data00").listedKindDescription, @"Document",
               "a row not read yet shows what the listing knows")
    PASS_EQUAL(Named(items, @"libz.so.1.2").listedKindDescription, @"Shared Library",
               "a versioned library is known by its name")
    PASS(GWItemReads.headers == 0, "and showing that opens no file")
    END_SET("an order by kind opens no file")

    START_SET("the kind shown is what the file says")
    PASS_EQUAL(quiet.listedKindDescription, @"Document", "before it is read: by its permissions")
    PASS(![quiet kindIsOutdated], "nothing is known against that yet")
    [quiet loadDecoration];
    PASS_EQUAL(quiet.kindDescription, @"Executable", "a program without its bit, once read")
    PASS_EQUAL(quiet.listedKindDescription, @"Executable", "and the row shows the same")
    PASS([quiet kindIsOutdated], "its order went by another kind")
    [tool loadDecoration];
    PASS(![tool kindIsOutdated], "a file that is what the listing took it for is not outdated")
    PASS([sorted isEqual:GWSortedItems(items, GWSortByKind, YES)],
         "an order made again is the same: the kind an item is ordered by does not change")
    GWItem *settled = [quiet copyWithSettledKind];
    PASS(settled != quiet && [settled.identity isEqual:quiet.identity] &&
             settled.decorationLoaded && ![settled kindIsOutdated] && settled.size == quiet.size,
         "its replacement is the same entry, read, and not outdated")
    NSMutableArray *next = [items mutableCopy];
    [next replaceObjectAtIndex:[next indexOfObjectIdenticalTo:quiet] withObject:settled];
    NSArray *again = GWSortedItems(next, GWSortByKind, YES);
    PASS([again indexOfObjectIdenticalTo:settled] == [again indexOfObjectIdenticalTo:tool] + 1,
         "which is ordered among the files that may run")
    GWItem *alone = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"zeta"]];
    PASS_EQUAL(alone.kindDescription, @"Executable", "an item asked for alone is read at once")
    END_SET("the kind shown is what the file says")

    START_SET("a model moves the item whose kind was read")
    FakeChangeSource *source = [[FakeChangeSource alloc] init];
    [GWFolderModel setChangeSource:source];
    GWFolderModel *model = [GWFolderModel modelForPath:folder];
    Settle();
    RecordingObserver *observer = [[RecordingObserver alloc] init];
    [model addObserver:observer];
    GWItemReads = (GWItemReadCounts){ 0 };
    [model setSortKey:GWSortByKind];
    PASS(GWItemReads.headers == 0, "ordering the folder by kind opens no file")
    GWItem *before = [model itemNamed:@"zeta"];
    NSUInteger was = [model.items indexOfObjectIdenticalTo:before];
    NSUInteger batches = [observer.batches count];
    /* As the decoration queue does it, on another thread. */
    [NSThread detachNewThreadSelector:@selector(loadDecoration) toTarget:before withObject:nil];
    for (NSUInteger i = 0; i < 100 && [observer.batches count] == batches; i++) {
      SpinRunLoop(0.02);
    }
    GWFolderChange *change = [observer.batches lastObject];
    GWItem *after = [model itemNamed:@"zeta"];
    PASS([observer.batches count] == batches + 1 && [change.changedItems count] == 1 &&
             [change.changedItems lastObject] == after && after != before,
         "one batch replaces the item")
    PASS(change.orderChanged && [model.items indexOfObjectIdenticalTo:after] > was &&
             [model.items count] == [change.previousItems count],
         "and says that it moved (%d, from %lu to %lu, %lu of %lu)", (int)change.orderChanged,
         (unsigned long)was, (unsigned long)[model.items indexOfObjectIdenticalTo:after],
         (unsigned long)[model.items count], (unsigned long)[change.previousItems count])
    PASS([NamesOf(model.items) isEqual:NamesOf(GWSortedItems(model.items, GWSortByKind, YES))],
         "the folder is in the order of its kinds")
    PASS_EQUAL(after.kindDescription, @"Executable", "the item shows its kind")
    PASS([model indexOfItemWithIdentity:after.identity] ==
             [model.items indexOfObjectIdenticalTo:after],
         "and is found where it stands")
    batches = [observer.batches count];
    [[model itemNamed:@"tool"] loadDecoration];
    [[model itemNamed:@"data01"] loadDecoration];
    SpinRunLoop(0.2);
    PASS([observer.batches count] == batches,
         "items read as what they were taken for change nothing")
    [source fire:nil forPath:folder];
    Settle();
    PASS([model itemNamed:@"zeta"] == after && [observer.batches count] == batches,
         "a later listing keeps the replacement")
    END_SET("a model moves the item whose kind was read")

    RemoveFolder(folder);
  }
  return 0;
}
