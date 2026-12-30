/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a listing, the hidden test and a sort may read, and that reading in
 * tiers changes no answer (S-CORE-130, S-CORE-131).  The item counts its
 * own trips to the file system, so the rules are pinned by counting and
 * not by a clock. */

#import "CoreTestSupport.h"
#import "GWAlias.h"
#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItemPrivate.h"
#import "GWSort.h"
#import "GWStallGuard.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static GWItem *Named(NSArray *items, NSString *name)
{
  for (GWItem *item in items) {
    if ([item.name isEqualToString:name]) {
      return item;
    }
  }
  return nil;
}

static unsigned long AllReads(void)
{
  return GWItemReads.flags + GWItemReads.sidecars + GWItemReads.attributes + GWItemReads.headers +
         GWItemReads.classic;
}

static NSString *KindOf(NSString *folder, NSString *name)
{
  WriteFile(folder, name, 4);
  return [[GWItem itemAtPath:[folder stringByAppendingPathComponent:name]] kindDescription];
}

@interface Decorator : NSObject
@property (nonatomic, retain) NSArray *items;
- (void)run;
@end

@implementation Decorator
- (void)run
{
  @autoreleasepool {
    for (GWItem *item in self.items) {
      [item loadDecoration];
      (void)item.kindDescription;
      (void)item.displayName;
    }
  }
}
- (void)dealloc
{
  [_items release];
  [super dealloc];
}
@end

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    NSArray *plain = @[ @"b.txt", @"A.TXT", @"c.png", @"notes.tar.gz", @"d10.log", @"d9.log" ];
    for (NSString *name in plain) {
      WriteFile(folder, name, 100);
    }
    WriteFile(folder, @"data.bin", 200); /* no name explains it */
    WriteFile(folder, @".profile", 1);
    MakeFolder(folder, @"Sub");
    NSUInteger shownCount = [plain count] + 2;
    GWHiddenPolicy *strict = [[GWHiddenPolicy alloc] initWithHideDotFiles:YES hiddenPaths:nil];
    GWHiddenPolicy *open = [[GWHiddenPolicy alloc] initWithHideDotFiles:NO hiddenPaths:nil];

    NSArray *items = nil;

    START_SET("a listing is one pass")
    GWItemReads = (GWItemReadCounts){ 0 };
    items = [GWFolderListing itemsInFolder:folder];
    PASS([items count] == shownCount + 1, "every entry is listed")
    PASS(AllReads() == 0, "and nothing is read of any entry")
    PASS(class_getInstanceSize([GWItem class]) <= 72,
         "an item nobody looked at is a few words (%lu bytes)",
         (unsigned long)class_getInstanceSize([GWItem class]))
    PASS([Named(items, @"Sub") kind] == GWItemKindFolder &&
             [Named(items, @"b.txt") kind] == GWItemKindFile,
         "the kinds come from the pass")
    PASS([[Named(items, @"b.txt") path] isEqual:[folder stringByAppendingPathComponent:@"b.txt"]],
         "the path is made when asked for")
    GWItem *same = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"b.txt"]];
    PASS([[Named(items, @"b.txt") identity] isEqual:same.identity],
         "and so is the identity, the same as the entry's own")
    PASS(AllReads() == 0, "neither reads")
    END_SET("a listing is one pass")

    START_SET("the hidden test reads the flags only")
    GWItemReads = (GWItemReadCounts){ 0 };
    items = [GWFolderListing itemsInFolder:folder];
    NSMutableArray *shown = [NSMutableArray array];
    for (GWItem *item in items) {
      if ([open showsItem:item folderHiddenNames:nil]) {
        [shown addObject:item];
      }
    }
    PASS([shown count] == shownCount + 1 && AllReads() == 0,
         "with dot files shown nothing is read at all")
    [shown removeAllObjects];
    for (GWItem *item in items) {
      if ([strict showsItem:item folderHiddenNames:nil]) {
        [shown addObject:item];
      }
    }
    PASS([shown count] == shownCount, "dot files are hidden by their name")
    PASS(GWItemReads.flags == shownCount, "one flags read per entry the name does not decide (%lu)",
         GWItemReads.flags)
    PASS(GWItemReads.sidecars == 0, "no sidecar is looked for where the listing saw none")
    PASS(GWItemReads.attributes == 0 && GWItemReads.headers == 0 && GWItemReads.classic == 0,
         "no entry is examined or opened")
    PASS(![Named(items, @"data.bin") decorationLoaded],
         "and the items are not decorated by the test")
    for (GWItem *item in items) {
      (void)[strict showsItem:item folderHiddenNames:nil];
      (void)item.label;
    }
    PASS(GWItemReads.flags == shownCount + 1, "the flags are read once per item")
    END_SET("the hidden test reads the flags only")

    START_SET("sorting reads what its key needs, once")
    GWItemReads = (GWItemReadCounts){ 0 };
    items = [GWFolderListing itemsInFolder:folder];
    NSArray *byName = GWSortedItems(items, GWSortByName, YES);
    PASS(([NamesOf(byName) isEqual:@[
           @".profile", @"A.TXT", @"b.txt", @"c.png", @"d9.log", @"d10.log", @"data.bin",
           @"notes.tar.gz", @"Sub"
         ]]),
         "name order")
    PASS(AllReads() == 0 && GWItemReads.folds == 0, "by name: nothing read, no name folded slowly")
    NSMutableArray *named = [NSMutableArray array];
    for (GWItem *item in items) {
      if (![item.name isEqual:@"data.bin"] && ![item.name isEqual:@".profile"]) {
        [named addObject:item];
      }
    }
    (void)GWSortedItems(named, GWSortByKind, YES);
    PASS(GWItemReads.attributes == 0 && GWItemReads.headers == 0 && GWItemReads.classic == 0,
         "by kind: a name with a known extension is not examined")
    (void)GWSortedItems(items, GWSortByKind, YES);
    PASS(GWItemReads.headers == 0 && GWItemReads.attributes == 2,
         "by kind: a file no name explains is asked for its permissions, never opened (S-CORE-132)")
    PASS(GWItemReads.classic == 0,
         "and with no information record anywhere it is not examined for a classic role")
    (void)GWSortedItems(items, GWSortByKind, NO);
    PASS(GWItemReads.headers == 0 && GWItemReads.attributes == 2, "a second sort reads nothing")
    (void)GWSortedItems(items, GWSortByDateModified, YES);
    (void)GWSortedItems(items, GWSortBySize, YES);
    (void)GWSortedItems(items, GWSortByOwner, NO);
    PASS(GWItemReads.attributes == [items count], "by date, size and owner: one lstat per item")
    END_SET("sorting reads what its key needs, once")

    START_SET("the fast sort gives the pairwise order")
    NSArray *odd = @[
      @"Zebra", @"zebra", @"éclair", @"eclair", @"file2", @"file10", @"file007", @"File8", @"1a",
      @"a1", @"_x", @"x.TXT", @"x.txt", @"ß", @"Ärger", @"a.app", @"名前", @"x.m", @"x.h"
    ];
    NSString *mixed = MakeTempFolder();
    for (NSUInteger i = 0; i < [odd count]; i++) {
      WriteFile(mixed, [odd objectAtIndex:i], (i * 37) % 11);
      if (i % 4 == 0) {
        WriteLabel([mixed stringByAppendingPathComponent:[odd objectAtIndex:i]], (int)(i % 7) + 1);
      }
    }
    MakeFolder(mixed, @"Folder");
    MakeFolder(mixed, @"folder2");
    BOOL same = YES;
    for (NSInteger key = GWSortByName; key <= GWSortByLabel; key++) {
      for (int ascending = 0; ascending < 2; ascending++) {
        NSArray *listed = [GWFolderListing itemsInFolder:mixed];
        NSArray *fast = GWSortedItems(listed, (GWSortKey)key, ascending);
        NSArray *slow =
            [listed sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
              return GWCompareItems(a, b, (GWSortKey)key, ascending);
            }];
        if (![NamesOf(fast) isEqual:NamesOf(slow)]) {
          same = NO;
          NSLog(@"key %d ascending %d: %@ against %@", (int)key, ascending, NamesOf(fast),
                NamesOf(slow));
        }
      }
    }
    PASS(same, "for every key and direction")
    RemoveFolder(mixed);
    END_SET("the fast sort gives the pairwise order")

    START_SET("name order without making anything")
    GWItemReads = (GWItemReadCounts){ 0 };
    PASS(GWCompareNames(@"File10", @"file2") == NSOrderedDescending &&
             GWCompareNames(@"abc", @"ABD") == NSOrderedAscending && GWItemReads.folds == 0,
         "ASCII names are compared in place")
    PASS(GWCompareNames(@"éa", @"eb") == NSOrderedAscending && GWItemReads.folds > 0,
         "other names go the toolkit's way, with the same rules")
    PASS([GWFoldedName(@"File10.TXT") isEqual:@"file10.txt"] && GWNameIsFolded(@"file10.txt") &&
             !GWNameIsFolded(@"File") && !GWNameIsFolded(@"é"),
         "folding ASCII is lowering it")
    GWItem *lower = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"b.txt"]];
    GWItem *upper = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"A.TXT"]];
    PASS([lower foldedDisplayName] == lower.displayName,
         "a name that is its own folded form keeps no second string")
    PASS([[upper foldedDisplayName] isEqual:[upper.displayName lowercaseString]] &&
             [upper foldedDisplayName] != upper.displayName &&
             [upper foldedDisplayName] == [upper foldedDisplayName],
         "another keeps its folded form")
    END_SET("name order without making anything")

    START_SET("the extension of a name")
    BOOL agrees = YES;
    for (NSString *name in @[
           @"a.b",
           @".a",
           @"..a",
           @"a.",
           @"a..",
           @"a.b.c",
           @"a. b",
           @".a.b",
           @"...",
           @".",
           @"a",
           @"",
           @" .a",
           @"a.é",
           @"~a.b",
           @"a.b~",
           @"Tool.app",
           @".app",
           @"x.tar.gz",
           @"a.b ",
           @"é.txt",
           @"ab",
           @"a.bcdefghijklmnopqrstuvwxyz",
           @"..",
           @". .",
           @"a.-",
           @"1.2.3"
         ]) {
      NSString *extension = [name pathExtension];
      NSUInteger start = GWExtensionStart(name);
      NSString *stripped = start > 0 ? [name substringToIndex:start] : name;
      NSString *expected = [extension length] > 0 ? [name stringByDeletingPathExtension] : name;
      if ((start > 0) != ([extension length] > 0) || ![stripped isEqual:expected]) {
        agrees = NO;
        NSLog(@"'%@': start %lu, the toolkit says '%@' and '%@'", name, (unsigned long)start,
              extension, expected);
      }
    }
    PASS(agrees, "is where the toolkit finds it")
    END_SET("the extension of a name")

    START_SET("kinds by name")
    PASS([KindOf(folder, @"k.tar.gz") isEqual:@"Compressed Archive"], "the longest pattern wins")
    PASS([KindOf(folder, @"K.TXT") isEqual:@"Plain Text Document"], "case is ignored")
    PASS([KindOf(folder, @".txt") isEqual:@"Document"],
         "a name that is only the suffix has no kind")
    PASS([KindOf(folder, @"..txt") isEqual:@"Plain Text Document"],
         "one character before it will do")
    PASS([KindOf(folder, @"é.png") isEqual:@"PNG Image"], "letters outside ASCII before the suffix")
    PASS([KindOf(folder, @"x.pngé") isEqual:@"Document"], "and inside it, which then is no suffix")
    PASS([KindOf(folder, @"x.txt.") isEqual:@"Document"], "a trailing period ends no suffix")
    PASS([KindOf(folder, @"x.appimage") isEqual:@"AppImage Application"], "the longest suffix")
    PASS([KindOf(folder, @"a.very.long.name.with.periods.c") isEqual:@"C Source"],
         "only the tail of a long name is looked at")
    MakeFolder(folder, @"Doc.rtfd");
    MakeFolder(folder, @"Tool.app");
    PASS([[[GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Doc.rtfd"]] kindDescription]
             isEqual:@"Rich Text Document"],
         "a document package is the document it holds")
    PASS([[[GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Tool.app"]] kindDescription]
             isEqual:@"Application"],
         "an application")
    PASS([[[GWItem itemAtPath:[folder stringByAppendingPathComponent:@"Sub"]] kindDescription]
             isEqual:@"Folder"],
         "a folder")
    GWItem *text = [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"K.TXT"]];
    PASS([text kindDescription] == [text kindDescription], "the text of a kind is one object")
    END_SET("kinds by name")

    START_SET("a sidecar is read only where the listing saw one")
    NSString *side = MakeTempFolder();
    WriteFile(side, @"one.txt", 3);
    WriteFile(side, @"two.txt", 3);
    unsigned char info[32] = { 0 };
    info[9] = (unsigned char)(GWLabelRed << 1);
    PASS([GWAlias storeFinderInfo:[NSData dataWithBytes:info length:sizeof(info)]
                     resourceFork:nil
                           atPath:[side stringByAppendingPathComponent:@"two.txt"]
                       useSidecar:YES
                            error:NULL],
         "a sidecar is written")
    GWItemReads = (GWItemReadCounts){ 0 };
    NSArray *before = [GWFolderListing itemsInFolder:side];
    PASS([before count] == 2, "the sidecar itself is not listed")
    PASS([Named(before, @"one.txt") label] == GWLabelNone && GWItemReads.sidecars == 0,
         "the file without one looks for none")
    PASS([Named(before, @"two.txt") label] == GWLabelRed && GWItemReads.sidecars == 1,
         "the file with one reads it")
    PASS([[GWItem itemAtPath:[side stringByAppendingPathComponent:@"two.txt"]] label] == GWLabelRed,
         "an item made from a path looks for itself")
    [GWAlias storeFinderInfo:[NSData dataWithBytes:info length:sizeof(info)]
                resourceFork:nil
                      atPath:[side stringByAppendingPathComponent:@"one.txt"]
                  useSidecar:YES
                       error:NULL];
    NSArray *after = [GWFolderListing itemsInFolder:side];
    PASS([Named(before, @"one.txt") isStaleComparedTo:Named(after, @"one.txt")],
         "an item whose sidecar came since is stale")
    PASS(![Named(before, @"two.txt") isStaleComparedTo:Named(after, @"two.txt")],
         "one whose sidecar stayed is not")
    RemoveFolder(side);
    END_SET("a sidecar is read only where the listing saw one")

    START_SET("staleness by what was read")
    NSString *stale = MakeTempFolder();
    WriteFile(stale, @"f.txt", 3);
    NSString *file = [stale stringByAppendingPathComponent:@"f.txt"];
    GWItem *unread = Named([GWFolderListing itemsInFolder:stale], @"f.txt");
    GWItem *flagged = Named([GWFolderListing itemsInFolder:stale], @"f.txt");
    GWItem *examined = Named([GWFolderListing itemsInFolder:stale], @"f.txt");
    (void)flagged.label;
    (void)examined.size;
    BOOL labelled = WriteLabel(file, GWLabelBlue);
    GWItem *fresh = Named([GWFolderListing itemsInFolder:stale], @"f.txt");
    PASS(![unread isStaleComparedTo:fresh], "an item nobody looked at cannot be stale")
    if (labelled) {
      PASS([flagged isStaleComparedTo:fresh],
           "an item whose flags were read sees a label written since, with no lstat of its own")
      PASS([examined isStaleComparedTo:fresh], "one whose attributes were read sees it too")
    }
    WriteFile(stale, @"f.txt", 9);
    GWItem *grown = Named([GWFolderListing itemsInFolder:stale], @"f.txt");
    PASS([[GWItem itemAtPath:file] size] == 9 && [examined isStaleComparedTo:grown],
         "a size that moved makes an examined item stale")
    RemoveFolder(stale);
    END_SET("staleness by what was read")

    START_SET("decoration from several threads")
    NSString *many = MakeTempFolder();
    for (int i = 0; i < 300; i++) {
      WriteFile(many, [NSString stringWithFormat:@"file%03d.%@", i, i % 2 ? @"txt" : @"bin"], 64);
    }
    GWItemReads = (GWItemReadCounts){ 0 };
    NSArray *shared = [GWFolderListing itemsInFolder:many];
    NSMutableArray *threads = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
      Decorator *decorator = [[[Decorator alloc] init] autorelease];
      decorator.items = shared;
      NSThread *thread = [[[NSThread alloc] initWithTarget:decorator
                                                  selector:@selector(run)
                                                    object:nil] autorelease];
      [threads addObject:thread];
      [thread start];
    }
    BOOL plainNames = YES;
    for (GWItem *item in shared) {
      (void)item.label;
      (void)item.size;
      plainNames = plainNames && [item.displayName length] > 0 && [item.kindDescription length] > 0;
    }
    for (NSThread *thread in threads) {
      while (![thread isFinished]) {
        [NSThread sleepForTimeInterval:0.01];
      }
    }
    BOOL decorated = YES;
    for (GWItem *item in shared) {
      decorated = decorated && item.decorationLoaded;
    }
    PASS(decorated && plainNames, "every item is decorated and answered meanwhile")
    PASS(GWItemReads.flags == 300 && GWItemReads.attributes == 300 && GWItemReads.headers == 150,
         "each tier was read once per item (%lu flags, %lu attributes, %lu headers)",
         GWItemReads.flags, GWItemReads.attributes, GWItemReads.headers)
    unsigned long reads = AllReads();
    for (GWItem *item in shared) {
      (void)item.kindDescription;
      (void)item.executableRole;
      (void)item.classicRole;
      (void)item.isAlias;
      (void)item.modificationDate;
      (void)item.path;
    }
    PASS(AllReads() == reads, "a decorated item answers from memory")
    RemoveFolder(many);
    END_SET("decoration from several threads")

    START_SET("a share is asked about once per listing")
    NSString *share = MakeTempFolder();
    for (int i = 0; i < 20; i++) {
      WriteFile(share, [NSString stringWithFormat:@"blob%02d", i], 64);
    }
    __block int asked = 0;
    __block BOOL stalls = NO;
    [GWStallGuard setVolumeResolver:^NSString *(NSString *path) {
      asked++;
      return stalls ? share : nil;
    }];
    GWItemReads = (GWItemReadCounts){ 0 };
    for (GWItem *item in [GWFolderListing itemsInFolder:share]) {
      [item loadDecoration];
    }
    PASS(asked == 1 && GWItemReads.headers == 20,
         "twenty files of one listing ask once (%d) and are read", asked)
    stalls = YES;
    GWItemReads = (GWItemReadCounts){ 0 };
    for (GWItem *item in [GWFolderListing itemsInFolder:share]) {
      [item loadDecoration];
    }
    PASS(GWItemReads.headers == 0 && GWItemReads.classic == 0,
         "the files of a share that can stall are not opened")
    [GWStallGuard setVolumeResolver:nil];
    RemoveFolder(share);
    END_SET("a share is asked about once per listing")

    START_SET("the names never listed")
    NSString *never = MakeTempFolder();
    NSArray *hiddenNames = @[
      @".DS_Store", @".DS_Store.sb-1", @"._x", @"._", @".gwsort", @"__MACOSX", @"Icon\r", @".finf",
      @".rsrc"
    ];
    NSArray *listedNames = @[ @"Icon", @"x._y", @".gwsort2", @"__MACOSX2", @".hidden", @"plain" ];
    for (NSString *name in [hiddenNames arrayByAddingObjectsFromArray:listedNames]) {
      WriteFile(never, name, 1);
    }
    BOOL agree = YES;
    for (NSString *name in hiddenNames) {
      agree = agree && [GWHiddenPolicy isAlwaysHiddenName:name];
    }
    for (NSString *name in listedNames) {
      agree = agree && ![GWHiddenPolicy isAlwaysHiddenName:name];
    }
    PASS(agree, "the rule by name")
    PASS(([[NSSet setWithArray:NamesOf([GWFolderListing itemsInFolder:never])]
             isEqual:[NSSet setWithArray:listedNames]]),
         "the listing leaves out exactly those")
    RemoveFolder(never);
    END_SET("the names never listed")

    RemoveFolder(folder);
  }
  return 0;
}
