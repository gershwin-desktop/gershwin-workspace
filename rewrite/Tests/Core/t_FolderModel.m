/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The shared folder model: snapshot, watching, batches, vanishing
 * (S-CORE-001 to S-CORE-007, 034 to 048). */

#import "CoreTestSupport.h"
#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <fcntl.h>
#import <objc/runtime.h>
#include <sys/stat.h>
#import <unistd.h>

static FakeChangeSource *source;

/* Holds background listings while closed, so that a check made while one
 * is in flight does not depend on how fast the machine lists a folder.  A
 * listing on the main thread (a reload) passes. */
static NSCondition *listingGate;
static BOOL listingGateClosed;
/* How long a background listing takes at least, like a large or remote
 * folder; 0 for as fast as the disk. */
static NSTimeInterval listingDelay;
static NSArray *(*originalItemsInFolder)(id, SEL, NSString *);

static NSArray *GatedItemsInFolder(id self, SEL _cmd, NSString *path)
{
  [listingGate lock];
  while (listingGateClosed && ![NSThread isMainThread]) {
    [listingGate wait];
  }
  [listingGate unlock];
  if (listingDelay > 0 && ![NSThread isMainThread]) {
    [NSThread sleepForTimeInterval:listingDelay];
  }
  return originalItemsInFolder(self, _cmd, path);
}

static void SetListingGateClosed(BOOL closed)
{
  if (listingGate == nil) {
    listingGate = [NSCondition new];
    Method method = class_getClassMethod([GWFolderListing class], @selector(itemsInFolder:));
    originalItemsInFolder = (NSArray * (*)(id, SEL, NSString *))
        method_setImplementation(method, (IMP)GatedItemsInFolder);
  }
  [listingGate lock];
  listingGateClosed = closed;
  [listingGate broadcast];
  [listingGate unlock];
}

#if defined(__linux__)
/* Whether this process holds a descriptor on folder, as fuser would see it. */
static BOOL HoldsDescriptorOn(NSString *folder)
{
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *fd in [files contentsOfDirectoryAtPath:@"/proc/self/fd" error:NULL]) {
    NSString *target = [files
        pathContentOfSymbolicLinkAtPath:[@"/proc/self/fd" stringByAppendingPathComponent:fd]];
    if ([target hasPrefix:folder]) {
      return YES;
    }
  }
  return NO;
}
#endif

static void Flush(void)
{
  SpinRunLoop(0.3);
}

/* A reload is read off the main thread too, so a large folder listed twice
 * on a busy machine may take longer than a fixed spell. */
static void FlushListings(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
  Flush();
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.05);
  }
}

static void Fire(NSString *folder, NSString *name)
{
  [source fire:(name != nil ? [NSSet setWithObject:name] : nil) forPath:folder];
}

static void Rename(NSString *folder, NSString *from, NSString *to)
{
  [[NSFileManager defaultManager] moveItemAtPath:[folder stringByAppendingPathComponent:from]
                                          toPath:[folder stringByAppendingPathComponent:to]
                                           error:NULL];
}

static void Remove(NSString *folder, NSString *name)
{
  [[NSFileManager defaultManager] removeItemAtPath:[folder stringByAppendingPathComponent:name]
                                             error:NULL];
}

/* The undecodable name cannot be removed through a string path. */
static void UnlinkUndecodable(NSString *folder)
{
  NSMutableData *path = [NSMutableData dataWithBytes:[folder fileSystemRepresentation]
                                              length:strlen([folder fileSystemRepresentation])];
  [path appendBytes:"/caf\xe9\0" length:6];
  unlink([path bytes]);
}

int main(void)
{
  @autoreleasepool {
    source = [[FakeChangeSource alloc] init];
    [GWFolderModel setChangeSource:source];

    NSString *folder = MakeTempFolder();
    WriteFile(folder, @"b.txt", 10);
    WriteFile(folder, @"a10.txt", 20);
    WriteFile(folder, @"a2.txt", 30);
    MakeFolder(folder, @"dir");
    WriteFile(folder, @".DS_Store", 1);
    WriteFile(folder, @"._b.txt", 1);
    WriteFile(folder, @".profile", 1);
    /* A name that is not valid UTF-8 cannot lead back to its file. */
    NSMutableData *rawName =
        [NSMutableData dataWithBytes:[folder fileSystemRepresentation]
                              length:strlen([folder fileSystemRepresentation])];
    [rawName appendBytes:"/caf\xe9\0" length:6];
    close(open([rawName bytes], O_CREAT | O_WRONLY, 0644));

    NSUInteger count;
    GWFolderChange *change;
    GWFolderModel *model = [GWFolderModel modelForPath:folder];
    /* The user's own settings must not decide what the test sees. */
    [model applyHiddenPolicy:[[GWHiddenPolicy alloc] initWithHideDotFiles:NO hiddenPaths:nil]];
    RecordingObserver *observer = [[RecordingObserver alloc] init];
    RecordingObserver *second = [[RecordingObserver alloc] init];

    START_SET("snapshot and sharing")
    PASS([GWFolderModel modelForPath:folder] == model, "one model per path")
    PASS([GWFolderModel modelForPath:[folder stringByAppendingString:@"/"]] == model,
         "however the path is spelled")
    PASS(([NamesOf(model.items) isEqual:@[ @".profile", @"a2.txt", @"a10.txt", @"b.txt", @"dir" ]]),
         "items in name order; store, companion and undecodable names left out")
    PASS([model itemNamed:@"dir"].kind == GWItemKindFolder &&
             [model itemNamed:@"b.txt"].kind == GWItemKindFile,
         "the coarse kind comes from the directory pass")
    GWItem *b = [model itemNamed:@"b.txt"];
    PASS([model indexOfItemWithIdentity:b.identity] == 3 &&
             [model itemWithIdentity:b.identity] == b,
         "an item is found by identity")
    PASS([model indexOfItemWithIdentity:[GWItemIdentity identityWithDevice:1
                                                                     inode:1]] == NSNotFound,
         "an unknown identity is not found")
    PASS(source.activeWatches == 0, "an unobserved model watches nothing")
    [model addObserver:observer];
    [model addObserver:second];
    PASS(source.watchCount == 1 && source.activeWatches == 1, "one watch however many observers")
    [model removeObserver:second];
    PASS(source.activeWatches == 1, "the watch stays while an observer remains")
    END_SET("snapshot and sharing")

    START_SET("batches")
    WriteFile(folder, @"new.txt", 5);
    Fire(folder, @"new.txt");
    PASS([observer.batches count] == 0, "a batch is not published before the burst settles")
    Flush();
    change = [observer.batches lastObject];
    PASS([observer.batches count] == 1 && [NamesOf(change.insertedItems) isEqual:@[ @"new.txt" ]] &&
             [change.removedItems count] == 0 && [change.changedItems count] == 0,
         "an insertion arrives as one batch")
    PASS([NamesOf(model.items) containsObject:@"new.txt"], "and the model already shows it")

    Remove(folder, @"new.txt");
    Fire(folder, @"new.txt");
    Flush();
    change = [observer.batches lastObject];
    PASS([observer.batches count] == 2 && [NamesOf(change.removedItems) isEqual:@[ @"new.txt" ]],
         "a removal reports the item of the previous snapshot")

    count = [observer.batches count];
    for (int i = 0; i < 20; i++) {
      WriteFile(folder, [NSString stringWithFormat:@"burst%02d", i], 1);
      Fire(folder, [NSString stringWithFormat:@"burst%02d", i]);
    }
    Flush();
    PASS([observer.batches count] == count + 1 &&
             [[[observer.batches lastObject] insertedItems] count] == 20,
         "a burst of events is one batch")

    count = [observer.batches count];
    WriteFile(folder, @".DS_Store", 99);
    Fire(folder, @".DS_Store");
    Fire(folder, @"._b.txt");
    Flush();
    PASS([observer.batches count] == count, "events for names that are never shown make no batch")

    GWItem *a2 = [model itemNamed:@"a2.txt"];
    PASS(a2.size == 30, "size is read on first use")
    WriteFile(folder, @"a2.txt", 77);
    Fire(folder, @"a2.txt");
    Flush();
    change = [observer.batches lastObject];
    PASS([NamesOf(change.changedItems) isEqual:@[ @"a2.txt" ]] &&
             [model itemNamed:@"a2.txt"].size == 77,
         "a named change reports the item as changed with fresh values")

    WriteFile(folder, @"a2.txt", 78);
    Fire(folder, nil);
    Flush();
    PASS([NamesOf([[observer.batches lastObject] changedItems]) isEqual:@[ @"a2.txt" ]],
         "events lost: a full comparison still finds an item whose values moved")

    count = [observer.batches count];
    Fire(folder, nil);
    Flush();
    PASS([observer.batches count] == count, "and finds nothing when nothing moved")
    for (int i = 0; i < 20; i++) {
      Remove(folder, [NSString stringWithFormat:@"burst%02d", i]);
    }
    Fire(folder, nil);
    Flush();
    END_SET("batches")

    START_SET("attribute only changes")
    GWItem *item = [model itemNamed:@"b.txt"];
    PASS(item.label == GWLabelNone, "no label to begin with")
    if (!WriteLabel([folder stringByAppendingPathComponent:@"b.txt"], GWLabelRed)) {
      SKIP("this file system keeps no extended attributes")
    }
    count = [observer.batches count];
    Fire(folder, nil);
    Flush();
    PASS([observer.batches count] == count + 1 &&
             [NamesOf([[observer.batches lastObject] changedItems]) isEqual:@[ @"b.txt" ]],
         "a label written by another tool counts as a change")
    PASS([model itemNamed:@"b.txt"].label == GWLabelRed, "and the new item shows the label")
    END_SET("attribute only changes")

    START_SET("renames")
    GWItem *before = [model itemNamed:@"a10.txt"];
    GWItemIdentity *identity = before.identity;
    NSUInteger position = [model indexOfItemWithIdentity:identity];
    Rename(folder, @"a10.txt", @"zz.txt");
    Fire(folder, nil);
    Flush();
    change = [observer.batches lastObject];
    PASS([change.insertedItems count] == 0 && [change.removedItems count] == 0,
         "a rename is no removal plus insertion")
    PASS([[(GWItem *)[change.renamedItems objectForKey:identity] name] isEqualToString:@"zz.txt"],
         "it pairs the identity with the new item")
    PASS([model itemWithIdentity:identity] != nil &&
             [model indexOfItemWithIdentity:identity] != position,
         "the identity still leads to the item, at its new place")
    PASS(change.orderChanged, "the order changed")
    END_SET("renames")

    START_SET("a reused inode number")
    /* A file deleted and a new one made before the model looks again can
     * get the same inode number.  A hard link stands in for that: the old
     * name goes, the new one has its number and is written after the last
     * listing. */
    NSString *oldPath = [folder stringByAppendingPathComponent:@"zz.txt"];
    NSString *newPath = [folder stringByAppendingPathComponent:@"new.txt"];
    GWItemIdentity *identity = [model itemNamed:@"zz.txt"].identity;
    NSUInteger batches = [observer.batches count];
    link([oldPath fileSystemRepresentation], [newPath fileSystemRepresentation]);
    unlink([oldPath fileSystemRepresentation]);
    FILE *file = fopen([newPath fileSystemRepresentation], "a");
    fputs("new", file);
    fclose(file);
    Fire(folder, nil);
    Flush();
    BOOL renamed = NO, removed = NO, inserted = NO;
    for (NSUInteger i = batches; i < [observer.batches count]; i++) {
      GWFolderChange *batch = [observer.batches objectAtIndex:i];
      renamed = renamed || [batch.renamedItems count] > 0;
      removed = removed || [[batch.removedItems valueForKey:@"name"] containsObject:@"zz.txt"];
      inserted = inserted || [[batch.insertedItems valueForKey:@"name"] containsObject:@"new.txt"];
    }
    PASS(!renamed, "a new file under a reused inode number is no rename")
    PASS(removed && inserted, "the old item is removed and the new one inserted")
    change = [observer.batches lastObject];
    PASS(![[change.removedItems valueForKey:@"name"] containsObject:@"zz.txt"],
         "the old item goes in a change before the one that brings the new item, so its "
         "identity is seen to go (%lu changes)",
         (unsigned long)([observer.batches count] - batches))
    PASS([[model itemWithIdentity:identity].name isEqualToString:@"new.txt"],
         "the number leads to the new item")
    /* Back to the name the later sets expect. */
    Rename(folder, @"new.txt", @"zz.txt");
    Fire(folder, nil);
    Flush();
    END_SET("a reused inode number")

    START_SET("order and hidden policy")
    count = [observer.batches count];
    model.sortKey = GWSortBySize;
    change = [observer.batches lastObject];
    PASS([observer.batches count] == count + 1 && change.orderChanged &&
             [change.insertedItems count] == 0,
         "a new order is a batch with only the order changed")
    PASS([[NamesOf(model.items) firstObject] isEqualToString:@"dir"],
         "size order puts folders first")
    model.sortKey = GWSortByName;
    model.ascending = NO;
    PASS([[NamesOf(model.items) firstObject] isEqualToString:@"zz.txt"], "name descending")
    model.ascending = YES;

    count = [observer.batches count];
    [model applyHiddenPolicy:[[GWHiddenPolicy alloc] initWithHideDotFiles:YES hiddenPaths:nil]];
    change = [observer.batches lastObject];
    PASS([observer.batches count] == count + 1 &&
             [NamesOf(change.removedItems) isEqual:@[ @".profile" ]],
         "hiding dot files is an ordinary removal")
    [model applyHiddenPolicy:[[GWHiddenPolicy alloc] initWithHideDotFiles:NO hiddenPaths:nil]];
    PASS([NamesOf([[observer.batches lastObject] insertedItems]) isEqual:@[ @".profile" ]],
         "showing them is an insertion")

    [@"b.txt\nzz.txt\n" writeToFile:[folder stringByAppendingPathComponent:@".hidden"]
                         atomically:NO
                           encoding:NSUTF8StringEncoding
                              error:NULL];
    Fire(folder, @".hidden");
    Flush();
    PASS(![NamesOf(model.items) containsObject:@"b.txt"] &&
             ![NamesOf(model.items) containsObject:@"zz.txt"] &&
             [NamesOf(model.items) containsObject:@"a2.txt"],
         "names in a .hidden file are hidden")
    Remove(folder, @".hidden");
    Fire(folder, @".hidden");
    Flush();
    PASS([NamesOf(model.items) containsObject:@"b.txt"], "and shown again when it goes")
    END_SET("order and hidden policy")

    START_SET("cut state and positions")
    NSString *bPath = [folder stringByAppendingPathComponent:@"b.txt"];
    count = [observer.batches count];
    [GWCutSet sharedCutSet].paths = [NSSet setWithObject:bPath];
    change = [observer.batches lastObject];
    PASS([observer.batches count] == count + 1 &&
             [NamesOf(change.changedItems) isEqual:@[ @"b.txt" ]] && [model itemNamed:@"b.txt"].cut,
         "cutting reports the item as changed and marks it")
    [[GWCutSet sharedCutSet] clear];
    PASS(![model itemNamed:@"b.txt"].cut && [observer.batches count] == count + 2,
         "clearing undims it")
    [model expectItemsAtPositions:@{ @"drop.txt" : [NSValue valueWithPoint:NSMakePoint(10, 20)] }];
    PASS(NSEqualPoints([[model takeExpectedPositionForName:@"drop.txt"] pointValue],
                       NSMakePoint(10, 20)),
         "an expected position is handed out")
    PASS([model takeExpectedPositionForName:@"drop.txt"] == nil, "once")
    END_SET("cut state and positions")

    START_SET("changes the application made")
    /* The change source is silent here, as a late event service is. */
    WriteFile(folder, @"made.txt", 0);
    [GWFolderModel noteChangedNames:[NSSet setWithObject:@"made.txt"] inFolder:folder];
    Flush();
    PASS([model itemNamed:@"made.txt"] != nil,
         "a change the application reports is shown without waiting for the change source")
    Remove(folder, @"made.txt");
    [GWFolderModel noteChangedNames:[NSSet setWithObject:@"made.txt"] inFolder:folder];
    Flush();
    PASS([model itemNamed:@"made.txt"] == nil, "and so is a removal")
    END_SET("changes the application made")

#if defined(__linux__)
    START_SET("an ancestor that moves")
    NSString *top = MakeTempFolder();
    NSString *sub = [top stringByAppendingPathComponent:@"sub"];
    MakeFolder(top, @"sub");
    MakeFolder(sub, @"deeper");
    NSString *deeper = [sub stringByAppendingPathComponent:@"deeper"];
    NSString *renamed = [top stringByAppendingString:@"-renamed"];
    GWFolderModel *upper = [GWFolderModel modelForPath:top];
    GWFolderModel *lower = [GWFolderModel modelForPath:deeper];
    RecordingObserver *upperSees = [[RecordingObserver alloc] init];
    RecordingObserver *lowerSees = [[RecordingObserver alloc] init];
    [upper addObserver:upperSees];
    [lower addObserver:lowerSees];
    [[NSFileManager defaultManager] moveItemAtPath:top toPath:renamed error:NULL];
    [source fire:[NSSet set] forPath:top];
    Flush();
    PASS([lower.path isEqualToString:[renamed stringByAppendingPathComponent:@"sub/deeper"]] &&
             [lowerSees.movedFrom isEqualToArray:@[ deeper ]] && lowerSees.vanishCount == 0,
         "S-CORE-043 a model below a renamed folder follows it (%s)", [lower.path UTF8String])
    [upper removeObserver:upperSees];
    [lower removeObserver:lowerSees];
    [[NSFileManager defaultManager] removeItemAtPath:renamed error:NULL];
    END_SET("an ancestor that moves")
#endif

    START_SET("a folder that moves or vanishes")
    NSString *moved = [folder stringByAppendingString:@"-moved"];
#if defined(__linux__)
    [[NSFileManager defaultManager] moveItemAtPath:folder toPath:moved error:NULL];
    [source fire:[NSSet set] forPath:folder];
    Flush();
    PASS([observer.movedFrom isEqualToArray:@[ folder ]] && [model.path isEqualToString:moved] &&
             observer.vanishCount == 0,
         "a renamed folder is followed")
    PASS([[model itemNamed:@"a2.txt"].path hasPrefix:moved] &&
             [GWFolderModel modelForPath:moved] == model,
         "its items and the registry follow too")
    PASS(source.activeWatches == 1, "the watch moved with it")
    UnlinkUndecodable(moved);
    [[NSFileManager defaultManager] removeItemAtPath:moved error:NULL];
    Fire(moved, nil);
    Flush();
    PASS(observer.vanishCount == 1, "a removed folder is announced as gone")
    Fire(moved, nil);
    Flush();
    PASS(observer.vanishCount == 1 && source.activeWatches == 0, "once, and the watch is released")
#else
    /* NSFileManager cannot remove a name it cannot decode, which would
     * leave the folder in place. */
    UnlinkUndecodable(folder);
    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
    Fire(folder, nil);
    Flush();
    PASS(observer.vanishCount == 1, "a removed folder is announced as gone")
#endif
    [model removeObserver:observer];
    END_SET("a folder that moves or vanishes")

    START_SET("a folder on a volume")
#if defined(__linux__)
    struct stat root, shared;
    if (stat("/", &root) != 0 || stat("/dev/shm", &shared) != 0 || root.st_dev == shared.st_dev) {
      SKIP("no second file system to stand for a volume")
    }
    NSString *onVolume = [NSString stringWithFormat:@"/dev/shm/gw-model-%d", (int)getpid()];
    NSString *renamed = [onVolume stringByAppendingString:@"-renamed"];
    [[NSFileManager defaultManager] createDirectoryAtPath:onVolume
                              withIntermediateDirectories:NO
                                               attributes:nil
                                                    error:NULL];
    GWFolderModel *volumeModel = [GWFolderModel modelForPath:onVolume];
    RecordingObserver *volumeObserver = [[RecordingObserver alloc] init];
    [volumeModel addObserver:volumeObserver];
    PASS(!HoldsDescriptorOn(onVolume), "S-CORE-043 a shown folder does not keep its volume busy");
    [[NSFileManager defaultManager] moveItemAtPath:onVolume toPath:renamed error:NULL];
    Fire(onVolume, nil);
    Flush();
    PASS([volumeModel.path isEqualToString:renamed] && volumeObserver.vanishCount == 0,
         "S-CORE-043 and is still followed when renamed");
    [volumeModel removeObserver:volumeObserver];
    [[NSFileManager defaultManager] removeItemAtPath:renamed error:NULL];
#else
    SKIP("descriptors are only listed on Linux")
#endif
    END_SET("a folder on a volume")

    START_SET("large folders")
    NSString *big = MakeTempFolder();
    for (int i = 0; i < 5000; i++) {
      WriteFile(big, [NSString stringWithFormat:@"file%d.dat", i], 0);
    }
    GWFolderModel *large = [GWFolderModel modelForPath:big];
    NSDate *start = [NSDate date];
    for (GWItem *each in large.items) {
      if ([large indexOfItemWithIdentity:each.identity] == NSNotFound) {
        break;
      }
    }
    PASS([large.items count] == 5000 && [[NSDate date] timeIntervalSinceDate:start] < 2.0,
         "five thousand items are listed and found by identity")
    PASS([[NamesOf(large.items) objectAtIndex:9] isEqualToString:@"file9.dat"] &&
             [[NamesOf(large.items) objectAtIndex:10] isEqualToString:@"file10.dat"],
         "numeric name order across a large folder")
    /* (T-036) A watcher's report is listed off the main thread, and a
     * listing read meanwhile makes it stale (S-CORE-047). */
    RecordingObserver *bigObserver = [[RecordingObserver alloc] init];
    [large addObserver:bigObserver];
    WriteFile(big, @"late.dat", 0);
    SetListingGateClosed(YES);
    Fire(big, @"late.dat");
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2.0];
    while (![GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    }
    PASS([GWFolderModel isLoading] && ![NamesOf(large.items) containsObject:@"late.dat"],
         "the listing is read while the run loop goes on")
    Remove(big, @"late.dat");
    [large reload];
    SetListingGateClosed(NO);
    FlushListings();
    PASS(![GWFolderModel isLoading] && ![NamesOf(large.items) containsObject:@"late.dat"] &&
             [bigObserver.batches count] == 0,
         "a listing older than a reload is dropped")
    WriteFile(big, @"later.dat", 0);
    Fire(big, @"later.dat");
    FlushListings();
    PASS([NamesOf(large.items) containsObject:@"later.dat"] && [bigObserver.batches count] == 1,
         "a listing that is not stale is published")
    /* A report still waiting out its coalescing delay is pending work too,
     * so a driver waiting for idle sees the change land (Q-B-0094). */
    WriteFile(big, @"pending.dat", 0);
    [GWFolderModel noteChangedNames:[NSSet set] inFolder:big];
    PASS([GWFolderModel isLoading], "a report waiting to be listed counts as loading")
    FlushListings();
    PASS(![GWFolderModel isLoading] && [NamesOf(large.items) containsObject:@"pending.dat"],
         "the waiting report is listed and loading ends")
    [large removeObserver:bigObserver];
    RemoveFolder(big);
    END_SET("large folders")

    START_SET("S-CORE-047 opening a folder that does not answer")
    NSString *slow = MakeTempFolder();
    WriteFile(slow, @"a", 0);
    SetListingGateClosed(YES);
    NSDate *start = [NSDate date];
    GWFolderModel *shown = [GWFolderModel modelShownForPath:slow];
    RecordingObserver *waiting = [[[RecordingObserver alloc] init] autorelease];
    [shown addObserver:waiting];
    PASS(-[start timeIntervalSinceNow] < 0.15, "opening and observing it returns at once")
    PASS(shown.listing && [shown.items count] == 0 && [GWFolderModel isLoading],
         "it is still being read")
    SetListingGateClosed(NO);
    Flush();
    PASS(!shown.listing && [shown itemNamed:@"a"] != nil && [waiting.batches count] == 1,
         "its items arrive as one batch once it answers")
    [shown removeObserver:waiting];
    RemoveFolder(slow);
    END_SET("S-CORE-047 opening a folder that does not answer")

    START_SET("S-CORE-047 a reload overtaking the first listing of a window")
    NSString *overtaken = MakeTempFolder();
    SetListingGateClosed(YES);
    GWFolderModel *opened = [GWFolderModel modelShownForPath:overtaken];
    RecordingObserver *watcher = [[[RecordingObserver alloc] init] autorelease];
    [opened addObserver:watcher];
    /* The first listing answers too, but the reload asked meanwhile lands
     * first and makes it stale. */
    SetListingGateClosed(NO);
    [opened reload];
    Flush();
    PASS(!opened.listing && [watcher.batches count] == 1,
         "an empty folder is told to the window that waits for it")
    WriteFile(overtaken, @"new", 0);
    Fire(overtaken, @"new");
    Flush();
    PASS([opened itemNamed:@"new"] != nil, "the folder is watched from then on")
    [opened removeObserver:watcher];
    RemoveFolder(overtaken);
    END_SET("S-CORE-047 a reload overtaking the first listing of a window")

    START_SET("S-CORE-047 a change while a window's first listing is read")
    /* The folder is watched only once its listing has landed; what changed
     * after the listing read the folder and before the watch began must
     * still show (a large folder takes a while to list). */
    NSString *busy = MakeTempFolder();
    WriteFile(busy, @"old", 0);
    SetListingGateClosed(YES);
    GWFolderModel *opening = [GWFolderModel modelShownForPath:busy];
    RecordingObserver *window = [[[RecordingObserver alloc] init] autorelease];
    [opening addObserver:window];
    SetListingGateClosed(NO);
    /* The worker reads the folder now; the main thread takes the result
     * only once its run loop goes on. */
    [NSThread sleepForTimeInterval:0.3];
    WriteFile(busy, @"late", 0);
    Remove(busy, @"old");
    FlushListings();
    SpinRunLoop(0.2);
    FlushListings();
    PASS([opening itemNamed:@"late"] != nil && [opening itemNamed:@"old"] == nil,
         "what changed while the folder was being listed shows once it lands")
    [opening removeObserver:window];
    RemoveFolder(busy);
    END_SET("S-CORE-047 a change while a window's first listing is read")

    START_SET("S-CORE-035 a folder that keeps changing while it is listed")
    /* Each report while a listing is read must not throw that listing
     * away: under a steady stream of changes none would ever land. */
    NSString *stream = MakeTempFolder();
    GWFolderModel *streaming = [GWFolderModel modelForPath:stream];
    RecordingObserver *viewer = [[[RecordingObserver alloc] init] autorelease];
    [streaming addObserver:viewer];
    listingDelay = 0.25;
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:1.5];
    NSUInteger n = 0;
    while ([until timeIntervalSinceNow] > 0) {
      NSString *name = [NSString stringWithFormat:@"s%lu", (unsigned long)n++];
      WriteFile(stream, name, 0);
      Fire(stream, name);
      SpinRunLoop(0.08);
    }
    NSUInteger landed = [viewer.batches count];
    listingDelay = 0;
    FlushListings();
    PASS(landed > 0, "the folder's items land while it keeps changing (%lu batches)",
         (unsigned long)landed)
    PASS([streaming.items count] == n, "and all of them are there in the end")
    [streaming removeObserver:viewer];
    RemoveFolder(stream);
    END_SET("S-CORE-035 a folder that keeps changing while it is listed")

    START_SET("S-CORE-041 items on a share that names no inode in its listing")
    /* sshfs lists every entry under one made-up inode number; each item
     * still has an identity of its own, the one the file itself has. */
    NSString *exported = MakeTempFolder();
    WriteFile(exported, @"one", 1);
    WriteFile(exported, @"two", 2);
    NSString *mount = MountShare(exported);
    if (mount == nil) {
      RemoveFolder(exported);
      SKIP("no sshfs, fusermount or sftp server here")
    }
    GWFolderModel *share = [GWFolderModel modelForPath:mount];
    GWItem *one = [share itemNamed:@"one"], *two = [share itemNamed:@"two"];
    PASS(one != nil && two != nil && ![one.identity isEqual:two.identity],
         "two files have two identities")
    PASS([one.identity isEqual:[GWItem itemAtPath:one.path].identity],
         "the same as the file itself has")
    PASS([share indexOfItemWithIdentity:two.identity] != NSNotFound &&
             [share itemWithIdentity:two.identity] == two,
         "each item is found by its identity")
    share = nil;
    UnmountShare(mount);
    RemoveFolder(exported);
    END_SET("S-CORE-041 items on a share that names no inode in its listing")

    START_SET("S-CORE-038 what menus ask about a folder is kept")
    NSString *parent = MakeTempFolder();
    NSString *kept = [parent stringByAppendingPathComponent:@"kept"];
    NSString *target = [parent stringByAppendingPathComponent:@"target"];
    NSString *link = [parent stringByAppendingPathComponent:@"link"];
    for (NSString *path in @[ kept, target ]) {
      [[NSFileManager defaultManager] createDirectoryAtPath:path
                                withIntermediateDirectories:NO
                                                 attributes:nil
                                                      error:NULL];
    }
    symlink([target fileSystemRepresentation], [link fileSystemRepresentation]);
    GWFolderModel *model = [GWFolderModel modelForPath:kept];
    GWItem *linked = [GWItem itemAtPath:link];
    PASS(model.writable && linked.leadsToFolder, "read with the listing and at first asking")
    RemoveFolder(kept);
    RemoveFolder(target);
    PASS(model.writable && linked.leadsToFolder, "and not read again at the next asking")
    PASS(model.takesItems, "S-OPS-012 whether it takes items is kept with them")
    RemoveFolder(parent);
    END_SET("S-CORE-038 what menus ask about a folder is kept")
  }
  return 0;
}
