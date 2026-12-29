/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A big folder shows its first screen before it is listed whole
 * (S-CORE-141): the first items of the order by name are found without
 * testing or sorting the rest, the model hands them out while it goes on
 * listing, and the rest follows as one batch of insertions.  A listing
 * reads no attributes of its entries unless something orders the folder by
 * them (S-CORE-140).  The counts, not the time, are what the tests hold
 * to. */

#import "CoreTestSupport.h"
#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItemPrivate.h"
#import "GWSettings.h"
#import "GWSort.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* Writes the flag word of the information attribute; NO where the platform
 * or the file system has no extended attributes. */
static BOOL WriteFlags(NSString *path, unsigned flags)
{
#if defined(__linux__)
  unsigned char info[32] = { 0 };
  info[8] = (unsigned char)(flags >> 8);
  info[9] = (unsigned char)(flags & 0xff);
  return setxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", info, sizeof(info),
                  0) == 0;
#else
  return NO;
#endif
}

enum { FlagInvisible = 0x4000, FlagExtensionHidden = 0x0010 };

/* What an observer is told, with the model as it was each time. */
@interface Batches : NSObject <GWFolderModelObserver> {
@public
  NSMutableArray *_changes;
  NSMutableArray *_items;
  NSMutableArray *_partial;
  NSMutableArray *_listing;
}
@end

@implementation Batches

- (instancetype)init
{
  self = [super init];
  _changes = [[NSMutableArray alloc] init];
  _items = [[NSMutableArray alloc] init];
  _partial = [[NSMutableArray alloc] init];
  _listing = [[NSMutableArray alloc] init];
  return self;
}

- (void)dealloc
{
  [_changes release];
  [_items release];
  [_partial release];
  [_listing release];
  [super dealloc];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  [_changes addObject:change];
  [_items addObject:model.items];
  [_partial addObject:@(model.partial)];
  [_listing addObject:@(model.listing)];
}

@end

static void Settle(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20.0];
  SpinRunLoop(0.05);
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
}

static NSArray *Shown(NSArray *entries, GWHiddenPolicy *policy)
{
  NSMutableArray *shown = [NSMutableArray array];
  for (GWItem *item in entries) {
    if ([policy showsItem:item folderHiddenNames:nil]) {
      [shown addObject:item];
    }
  }
  return shown;
}

static BOOL IsStartOf(NSArray *first, NSArray *whole)
{
  if ([first count] > [whole count]) {
    return NO;
  }
  for (NSUInteger i = 0; i < [first count]; i++) {
    if ([first objectAtIndex:i] != [whole objectAtIndex:i]) {
      return NO;
    }
  }
  return YES;
}

static NSArray *RowsAfter(GWFolderChange *change)
{
  NSMutableArray *rows = [NSMutableArray arrayWithArray:change.previousItems];
  [rows removeObjectsAtIndexes:change.removedIndexes];
  [rows insertObjects:change.insertedItems atIndexes:change.insertedIndexes];
  return rows;
}

int main(void)
{
  @autoreleasepool {
    FakeChangeSource *source = [[[FakeChangeSource alloc] init] autorelease];
    [GWFolderModel setChangeSource:source];
    [[GWSettings sharedSettings] setHideDotFiles:YES];
    [[GWSettings sharedSettings] setDefaultSortKey:GWSortByName];
    GWHiddenPolicy *policy = [[[GWHiddenPolicy alloc] initWithHideDotFiles:YES
                                                               hiddenPaths:nil] autorelease];
    NSString *root = MakeTempFolder();
    NSArray *whole = nil;

    /* Names whose shown form (an extension that is not shown) comes before
     * names that sort ahead of the whole name: the cases the bound of the
     * first screen has to get right. */
    NSString *mixed = [root stringByAppendingPathComponent:@"mixed"];
    MakeFolder(root, @"mixed");
    NSArray *shapes =
        @[ @"n%03u", @"n%03u.txt", @"n%03u x", @"n%03u-x", @"N%03u.A.b", @"n%03u0", @"n%03u.dat" ];
    const NSUInteger mixedCount = 5600;
    unsigned seed = 12345;
    BOOL flagged = YES;
    NSMutableSet *invisible = [NSMutableSet set];
    for (NSUInteger i = 0; i < mixedCount; i++) {
      seed = seed * 1103515245u + 12345u;
      unsigned number = (unsigned)(i / [shapes count]);
      NSString *name =
          [NSString stringWithFormat:[shapes objectAtIndex:i % [shapes count]], number];
      WriteFile(mixed, name, 0);
      NSString *path = [mixed stringByAppendingPathComponent:name];
      if ((seed >> 16) % 5 == 0 && flagged) {
        flagged = WriteFlags(path, FlagExtensionHidden);
      }
      else if ((seed >> 16) % 13 == 0 && flagged) {
        flagged = WriteFlags(path, FlagInvisible);
        if (flagged) {
          [invisible addObject:name];
        }
      }
    }
    WriteFile(mixed, @".dotfile", 0);
    WriteFile(mixed, @"\u00e4rger.txt", 0);
    WriteFile(mixed, @"~home.txt", 0);

    START_SET("S-CORE-141 the first items by name are found without sorting the folder")
    NSArray *entries = [GWFolderListing itemsInFolder:mixed];
    /* Kept past the pool of this set. */
    whole = [GWSortedItems(Shown(entries, policy), GWSortByName, YES) retain];
    NSArray *fresh = [GWFolderListing itemsInFolder:mixed];
    NSArray *wholeFresh = GWSortedItems(Shown(fresh, policy), GWSortByName, YES);
    NSMutableDictionary *place = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < [whole count]; i++) {
      [place setObject:@(i) forKey:[[whole objectAtIndex:i] name]];
    }
    entries = [GWFolderListing itemsInFolder:mixed];
    GWItemReads = (GWItemReadCounts){ 0 };
    NSArray *first = GWFirstItemsByName(entries, 300, ^BOOL(GWItem *item) {
      return [policy showsItem:item folderHiddenNames:nil];
    });
    unsigned long read = GWItemReads.flags;
    BOOL start = [first count] > 0;
    for (NSUInteger i = 0; i < [first count]; i++) {
      start =
          start && [[place objectForKey:[[first objectAtIndex:i] name]] unsignedIntegerValue] == i;
    }
    PASS([wholeFresh count] == [whole count], "(two listings show the same)");
    PASS(start, "they are the start of the order all the items sort into");
    PASS([first count] >= 250 && [first count] < 600, "about as many as wanted (%lu for 300)",
         (unsigned long)[first count]);
    PASS(read < 1200, "only the entries that can be among them are tested (%lu of %lu)", read,
         (unsigned long)[entries count]);
    BOOL none = YES;
    for (GWItem *item in first) {
      none = none && ![invisible containsObject:item.name] && ![item.name hasPrefix:@"."];
    }
    PASS(none, "no hidden entry is among them");
    PASS(GWFirstItemsByName([entries subarrayWithRange:NSMakeRange(0, 1000)], 300, nil) == nil,
         "a folder of few entries is sorted whole instead");
    END_SET("S-CORE-141 the first items by name are found without sorting the folder")

    START_SET("S-CORE-141 a big folder is published in two batches")
    [GWFolderModel setListingWait:0 firstScreenPause:0.4];
    Batches *seen = [[[Batches alloc] init] autorelease];
    GWFolderModel *model = [GWFolderModel modelShownForPath:mixed];
    [model addObserver:seen];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while ([seen->_changes count] == 0 && [limit timeIntervalSinceNow] > 0) {
      SpinRunLoop(0.01);
    }
    PASS([seen->_changes count] == 1 && [[seen->_partial objectAtIndex:0] boolValue] &&
             [[seen->_listing objectAtIndex:0] boolValue] && model.partial && model.listing,
         "the first screen comes while the folder is still being listed");
    NSArray *firstItems = [seen->_items count] > 0 ? [seen->_items objectAtIndex:0] : @[];
    GWFolderChange *firstChange =
        [seen->_changes count] > 0 ? [seen->_changes objectAtIndex:0] : nil;
    PASS([firstItems count] >= 900 && [firstItems count] < 1400 &&
             [firstChange.previousItems count] == 0 &&
             [firstChange.insertedItems count] == [firstItems count] &&
             [firstChange.insertedIndexes count] == [firstItems count],
         "as the first listing of a folder: more items than a window shows, all inserted");
    PASS([GWFolderModel itemsArePartial:firstItems] &&
             [GWFolderModel items:firstItems areOrderedByKey:GWSortByName ascending:YES] &&
             ![GWFolderModel items:firstItems areOrderedByKey:GWSortByKind ascending:YES] &&
             ![GWFolderModel itemsArePartial:[[firstItems mutableCopy] autorelease]],
         "the array itself says that it is a start, and in which order");
    PASS([model itemNamed:[[firstItems lastObject] name]] == [firstItems lastObject] &&
             [model indexOfItemWithIdentity:[[firstItems lastObject] identity]] ==
                 [firstItems count] - 1,
         "its items are found by name and identity");
    PASS([GWFolderModel isLoading], "a test driver still waits for the rest");
    Settle();
    PASS([seen->_changes count] == 2 && ![[seen->_partial lastObject] boolValue] &&
             ![[seen->_listing lastObject] boolValue] && !model.partial && !model.listing,
         "the rest comes as one more batch");
    GWFolderChange *rest = [seen->_changes lastObject];
    PASS([model.items count] == [whole count] && IsStartOf(firstItems, model.items),
         "the first items are the start of all, the same objects");
    BOOL sameOrder = [model.items count] == [whole count];
    for (NSUInteger i = 0; sameOrder && i < [whole count]; i++) {
      sameOrder = [[[model.items objectAtIndex:i] name] isEqual:[[whole objectAtIndex:i] name]];
    }
    PASS(sameOrder, "all in the order a listing in one go gives");
    NSArray *rows = RowsAfter(rest);
    BOOL applied = [rows count] == [model.items count] && !rest.orderChanged &&
                   [rest.removedItems count] == 0 && rest.previousItems == firstItems;
    for (NSUInteger i = 0; applied && i < [rows count]; i++) {
      applied = [rows objectAtIndex:i] == [model.items objectAtIndex:i];
    }
    PASS(applied, "the batch inserts the rest into the rows of the first screen");
    PASS(![GWFolderModel itemsArePartial:model.items] && [GWFolderModel items:model.items
                                                              areOrderedByKey:GWSortByName
                                                                    ascending:YES],
         "and the whole array says that it is whole");
    GWItem *late = [model.items lastObject];
    PASS([model itemNamed:late.name] == late &&
             [model indexOfItemWithIdentity:late.identity] == [model.items count] - 1,
         "the items that came with the rest are found by name and identity");
    [model removeObserver:seen];
    END_SET("S-CORE-141 a big folder is published in two batches")

    START_SET("S-CORE-141 one batch where a first screen gains nothing")
    /* A listing that lands while the window still waits for it. */
    [GWFolderModel setListingWait:10 firstScreenPause:0];
    Batches *seen = [[[Batches alloc] init] autorelease];
    /* Under another name each time: a model for the folder is still about. */
    NSString *again = [root stringByAppendingPathComponent:@"again"];
    [[NSFileManager defaultManager] moveItemAtPath:mixed toPath:again error:NULL];
    GWFolderModel *model = [GWFolderModel modelShownForPath:again];
    PASS(!model.partial && !model.listing && [model.items count] == [whole count] &&
             ![GWFolderModel itemsArePartial:model.items],
         "a folder that is listed before the window goes on is there whole");
    [model addObserver:seen];
    Settle();
    [model removeObserver:seen];
    PASS([seen->_changes count] == 0, "and no batch follows");

    /* Another order than by name: its first screen needs every item. */
    [GWFolderModel setListingWait:0 firstScreenPause:0.2];
    [[GWSettings sharedSettings] setDefaultSortKey:GWSortByKind];
    NSString *other = [root stringByAppendingPathComponent:@"other"];
    [[NSFileManager defaultManager] moveItemAtPath:again toPath:other error:NULL];
    seen = [[[Batches alloc] init] autorelease];
    model = [GWFolderModel modelShownForPath:other];
    [model addObserver:seen];
    Settle();
    PASS([seen->_changes count] == 1 && ![[seen->_partial objectAtIndex:0] boolValue] &&
             [model.items count] == [whole count],
         "a folder kept in another order comes in one batch");
    [model removeObserver:seen];
    [[GWSettings sharedSettings] setDefaultSortKey:GWSortByName];
    [GWFolderModel setListingWait:0.05 firstScreenPause:0];
    END_SET("S-CORE-141 one batch where a first screen gains nothing")

    START_SET("S-CORE-140 a listing reads no attributes unless the folder is ordered by them")
    enum { Files = 300 };
    NSString *plain = [root stringByAppendingPathComponent:@"plain"];
    NSString *dated = [root stringByAppendingPathComponent:@"dated"];
    NSString *grown = [root stringByAppendingPathComponent:@"grown"];
    MakeFolder(root, @"plain");
    MakeFolder(root, @"dated");
    MakeFolder(root, @"grown");
    for (int i = 0; i < Files; i++) {
      WriteFile(plain, [NSString stringWithFormat:@"file%03d.txt", i], 1);
      WriteFile(grown, [NSString stringWithFormat:@"file%03d.txt", i], 1);
      WriteFile(dated, [NSString stringWithFormat:@"file%03d.txt", i], 1);
    }
    GWItemReads = (GWItemReadCounts){ 0 };
    Batches *seen = [[[Batches alloc] init] autorelease];
    GWFolderModel *model = [GWFolderModel modelShownForPath:plain];
    [model addObserver:seen];
    Settle();
    PASS([model.items count] == Files && GWItemReads.attributes == 0,
         "the first listing of a folder reads no attributes (%lu)", GWItemReads.attributes);
    PASS(GWItemReads.flags == Files, "and the flags of each entry once, for the hidden test");
    PASS(!GWFolderHasAttributeOrder(plain), "(nothing orders the folder by them)");
    GWItemReads = (GWItemReadCounts){ 0 };
    (void)GWSortedItems(model.items, GWSortByDateModified, YES);
    PASS(GWItemReads.attributes == Files && GWFolderHasAttributeOrder(plain),
         "a sort by date reads them, and notes the folder");
    [model removeObserver:seen];

    PASS(GWSortKeyNeedsAttributes(GWSortBySize) && GWSortKeyNeedsAttributes(GWSortByDateCreated) &&
             !GWSortKeyNeedsAttributes(GWSortByName) && !GWSortKeyNeedsAttributes(GWSortByKind) &&
             !GWSortKeyNeedsAttributes(GWSortByLabel),
         "dates, size and owner are what a listing does not read");
    GWNoteAttributeOrderInFolder(dated);
    GWItemReads = (GWItemReadCounts){ 0 };
    seen = [[[Batches alloc] init] autorelease];
    model = [GWFolderModel modelShownForPath:dated];
    [model addObserver:seen];
    Settle();
    unsigned long listed = GWItemReads.attributes;
    PASS([model.items count] == Files && listed == Files,
         "a folder some view orders by them has them read with the listing (%lu)", listed);
    (void)GWSortedItems(model.items, GWSortBySize, YES);
    PASS(GWItemReads.attributes == listed, "so the sort that follows reads nothing");

    /* The few items that come into a folder already shown. */
    model = [GWFolderModel modelShownForPath:grown];
    seen = [[[Batches alloc] init] autorelease];
    [model addObserver:seen];
    Settle();
    GWItemReads = (GWItemReadCounts){ 0 };
    WriteFile(grown, @"new1.txt", 1);
    WriteFile(grown, @"new2.txt", 1);
    [source fire:nil forPath:grown];
    Settle();
    PASS([model.items count] == Files + 2 && GWItemReads.attributes == 2,
         "of the items that come later, theirs alone are read, off the main thread (%lu)",
         GWItemReads.attributes);
    [model removeObserver:seen];
    END_SET("S-CORE-140 a listing reads no attributes unless the folder is ordered by them")

    START_SET("S-CORE-130 the hidden test makes no path")
    NSString *plain = [root stringByAppendingPathComponent:@"plain"];
    NSString *target = [plain stringByAppendingPathComponent:@"file007.txt"];
    GWHiddenPolicy *paths = [[[GWHiddenPolicy alloc]
        initWithHideDotFiles:YES
                 hiddenPaths:@[ target, @"/elsewhere/file008.txt" ]] autorelease];
    NSArray *entries = [GWFolderListing itemsInFolder:plain];
    GWItemReads = (GWItemReadCounts){ 0 };
    NSArray *shown = Shown(entries, paths);
    PASS([shown count] == [entries count] - 1, "a hidden path hides its item");
    PASS(GWItemReads.paths <= 2,
         "and only the items that bear the name of one are asked for their path (%lu)",
         GWItemReads.paths);
    END_SET("S-CORE-130 the hidden test makes no path")

    START_SET("S-CORE-130 a file system without attributes is asked once")
#if defined(__linux__)
    /* The process file system keeps no extended attributes. */
    NSString *folder = @"/proc/sys/kernel";
    NSArray *entries = [GWFolderListing itemsInFolder:folder];
    if ([entries count] < 20) {
      SKIP("no process file system to list here")
    }
    GWItemReads = (GWItemReadCounts){ 0 };
    for (GWItem *item in entries) {
      (void)item.invisible;
    }
    PASS(GWItemReads.flags == [entries count], "every entry has its flags");
    PASS(GWItemReads.attributeCalls <= 2,
         "but once the file system said it keeps none the others are not asked (%lu calls)",
         GWItemReads.attributeCalls);
    PASS(![[entries objectAtIndex:5] invisible] && [[entries objectAtIndex:5] label] == GWLabelNone,
         "their flags are those of an entry without information");
#else
    SKIP("the test names a Linux file system")
#endif
    END_SET("S-CORE-130 a file system without attributes is asked once")

    [whole release];
    RemoveFolder(root);
    [GWFolderModel setChangeSource:nil];
  }
  return 0;
}
