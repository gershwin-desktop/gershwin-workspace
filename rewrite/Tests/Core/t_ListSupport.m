/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list view's rules that need no window: folder sizes (S-VIEW-122,
 * S-VIEW-123), the last opened date (S-VIEW-120), the size order with
 * calculated sizes and the bounded recursive expansion (S-VIEW-124,
 * S-CORE-049). */

#import "CoreTestSupport.h"
#import "GWListSupport.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <sys/stat.h>
#include <utime.h>

static unsigned long long Space(NSString *path)
{
  struct stat st;
  lstat([path fileSystemRepresentation], &st);
  return (unsigned long long)st.st_blocks * 512;
}

/* Sizes that count how often they are asked. */
@interface CountingSizes : NSDictionary {
@public
  NSDictionary *_sizes;
  NSUInteger _asked;
}
@end

@implementation CountingSizes
- (NSUInteger)count
{
  return [_sizes count];
}
- (id)objectForKey:(id)key
{
  _asked++;
  return [_sizes objectForKey:key];
}
- (NSEnumerator *)keyEnumerator
{
  return [_sizes keyEnumerator];
}
@end

static NSArray *Sorted(NSArray *names, NSString *folder, NSDictionary *sizes)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in names) {
    [items addObject:[GWItem itemAtPath:[folder stringByAppendingPathComponent:name]]];
  }
  return NamesOf(GWSortedItemsWithFolderSizes(items, GWSortBySize, YES, sizes));
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    NSString *tree = [folder stringByAppendingPathComponent:@"tree"];
    unsigned long long expected = 0;

    START_SET("folder sizes (S-VIEW-122)")
    MakeFolder(folder, @"tree");
    WriteFile(tree, @"a", 1000);
    MakeFolder(tree, @"sub");
    WriteFile([tree stringByAppendingPathComponent:@"sub"], @"b", 2500);
    WriteFile(folder, @"outside", 50000);
    symlink([[folder stringByAppendingPathComponent:@"outside"] fileSystemRepresentation],
            [[tree stringByAppendingPathComponent:@"link"] fileSystemRepresentation]);
    struct stat st;
    lstat([[tree stringByAppendingPathComponent:@"link"] fileSystemRepresentation], &st);
    /* The space the files take (S-VIEW-121), not their length. */
    expected =
        Space([tree stringByAppendingPathComponent:@"a"]) +
        Space([[tree stringByAppendingPathComponent:@"sub"] stringByAppendingPathComponent:@"b"]) +
        (unsigned long long)st.st_blocks * 512;
    PASS(GWFolderSpace([tree fileSystemRepresentation], NULL) == expected,
         "a folder's size is everything below it, a link counted as itself (%llu)",
         GWFolderSpace([tree fileSystemRepresentation], NULL))
    PASS(GWFolderSpace([[tree stringByAppendingString:@"/"] fileSystemRepresentation], NULL) ==
             expected,
         "a trailing slash names the same folder")
    volatile int stop = 1;
    PASS(GWFolderSpace([tree fileSystemRepresentation], &stop) == 0,
         "a cancelled walk stops at once")
    PASS(
        GWFolderSpace([[folder stringByAppendingPathComponent:@"outside"] fileSystemRepresentation],
                      NULL) == Space([folder stringByAppendingPathComponent:@"outside"]),
        "a file is the space it takes")
    PASS([GWItem itemAtPath:[tree stringByAppendingPathComponent:@"a"]].spaceTaken ==
                 Space([tree stringByAppendingPathComponent:@"a"]) &&
             [GWItem itemAtPath:[tree stringByAppendingPathComponent:@"a"]].spaceTaken >= 1000 &&
             [GWItem itemAtPath:[tree stringByAppendingPathComponent:@"a"]].spaceTaken % 512 == 0,
         "an item's space taken is its disk blocks, at least its length (S-VIEW-121)")
    PASS(GWFolderSpace("/nonexistent-gw-folder", NULL) == 0, "a missing folder is empty")
    END_SET("folder sizes (S-VIEW-122)")

    START_SET("last opened (S-VIEW-120)")
    NSString *file = [folder stringByAppendingPathComponent:@"outside"];
    struct utimbuf times = { 1000000000, 1200000000 };
    utime([file fileSystemRepresentation], &times);
    PASS([GWLastOpenedDate(file) timeIntervalSince1970] == 1000000000,
         "the last opened date is the access time, not the modification time")
    PASS(GWLastOpenedDate(@"/nonexistent-gw-file") == nil, "a missing item has no date")
    END_SET("last opened (S-VIEW-120)")

    START_SET("size order with calculated sizes (S-VIEW-123)")
    MakeFolder(folder, @"small");
    MakeFolder(folder, @"big");
    NSArray *all = @[ @"small", @"outside", @"big", @"tree" ];
    PASS([Sorted(all, folder, nil) isEqual:(@[ @"big", @"small", @"tree", @"outside" ])],
         "without sizes folders come first by name")
    NSDictionary *sizes = @{
      [folder stringByAppendingPathComponent:@"small"] : @10,
      [folder stringByAppendingPathComponent:@"big"] : @90000,
      [folder stringByAppendingPathComponent:@"tree"] : @3500
    };
    PASS([Sorted(all, folder, sizes) isEqual:(@[ @"big", @"tree", @"small", @"outside" ])],
         "with sizes the folders come first, the largest first")
    PASS([NamesOf(GWSortedItemsWithFolderSizes(
             (@[
               [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"small"]],
               [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"outside"]],
               [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"big"]],
               [GWItem itemAtPath:[folder stringByAppendingPathComponent:@"tree"]]
             ]),
             GWSortBySize, NO, sizes)) isEqual:(@[ @"outside", @"small", @"tree", @"big" ])],
         "and the other way round")
    /* Many folders, some of one size: the order of a sort pair by pair,
     * with each size asked once. */
    NSString *many = [folder stringByAppendingPathComponent:@"many"];
    MakeFolder(folder, @"many");
    NSMutableDictionary *held = [NSMutableDictionary dictionary];
    NSMutableArray *items = [NSMutableArray array];
    enum { Folders = 400, Files = 100 };
    for (int i = 0; i < Folders + Files; i++) {
      NSString *name = [NSString stringWithFormat:@"entry%03d", (i * 37) % (Folders + Files)];
      if (i < Folders) {
        MakeFolder(many, name);
        if (i % 5 != 0) {
          [held setObject:@((unsigned long long)(i % 40) * 1000)
                   forKey:[many stringByAppendingPathComponent:name]];
        }
      }
      else {
        WriteFile(many, name, (NSUInteger)(i % 7) * 100);
      }
      [items addObject:[GWItem itemAtPath:[many stringByAppendingPathComponent:name]]];
    }
    NSArray *byPairs = [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
      if (a.kind == GWItemKindFolder && b.kind == GWItemKindFolder) {
        unsigned long long sa = [[held objectForKey:a.path] unsignedLongLongValue];
        unsigned long long sb = [[held objectForKey:b.path] unsignedLongLongValue];
        if (sa != sb) {
          return sa > sb ? NSOrderedAscending : NSOrderedDescending;
        }
      }
      return GWCompareItems(a, b, GWSortBySize, YES);
    }];
    CountingSizes *counted = [[[CountingSizes alloc] init] autorelease];
    counted->_sizes = held;
    NSArray *byKeys = GWSortedItemsWithFolderSizes(items, GWSortBySize, YES, counted);
    PASS([byKeys isEqual:byPairs], "many folders sort as a comparison pair by pair orders them")
    PASS(counted->_asked == Folders, "with the size of each folder asked once (%lu for %d)",
         (unsigned long)counted->_asked, Folders)
    END_SET("size order with calculated sizes (S-VIEW-123)")

    START_SET("background walk (S-VIEW-123)")
    NSMutableDictionary *got = [NSMutableDictionary dictionary];
    __block BOOL done = NO;
    GWFolderSizeCalculator *calculator = [[GWFolderSizeCalculator alloc]
        initWithSizeHandler:^(NSString *path, unsigned long long size) {
          [got setObject:@(size) forKey:path];
        }
        completion:^{
          done = YES;
        }];
    [calculator calculatePaths:@[ tree, [folder stringByAppendingPathComponent:@"small"] ]];
    PASS(calculator.running && calculator.generation == 1, "a walk runs in the background")
    for (int i = 0; i < 100 && !done; i++) {
      SpinRunLoop(0.05);
    }
    PASS(done && [[got objectForKey:tree] unsignedLongLongValue] == expected &&
             [[got objectForKey:[folder stringByAppendingPathComponent:@"small"]] isEqual:@0],
         "every folder is delivered on the main thread, then the end")
    PASS(!calculator.running, "the walk is over")

    [got removeAllObjects];
    done = NO;
    [calculator calculatePaths:@[ tree ]];
    [calculator cancel];
    SpinRunLoop(0.5);
    PASS([got count] == 0 && !done, "nothing of a cancelled walk is delivered later")

    [calculator calculatePaths:@[ tree ]];
    [calculator calculatePaths:@[ [folder stringByAppendingPathComponent:@"small"] ]];
    for (int i = 0; i < 100 && !done; i++) {
      SpinRunLoop(0.05);
    }
    PASS(done && [got objectForKey:tree] == nil && calculator.generation == 4,
         "a newer generation drops the older one")
    [calculator release];
    END_SET("background walk (S-VIEW-123)")

    START_SET("a calculator let go of while it walks (S-VIEW-123)")
    /* A window closes while its sizes are worked out: the walk's deliveries
     * must not reach the calculator once it has gone away. */
    __block NSUInteger delivered = 0;
    for (int i = 0; i < 300; i++) {
      GWFolderSizeCalculator *gone = [[GWFolderSizeCalculator alloc]
          initWithSizeHandler:^(NSString *path, unsigned long long size) {
            delivered++;
          }
                   completion:nil];
      [gone calculatePaths:@[ [folder stringByAppendingPathComponent:@"small"] ]];
      if (i % 2 == 0) {
        SpinRunLoop(0.001);
      }
      [gone release];
    }
    SpinRunLoop(0.5);
    PASS(delivered <= 300, "the run survives deliveries to calculators that went away")
    END_SET("a calculator let go of while it walks (S-VIEW-123)")

    START_SET("recursive expansion (S-VIEW-124, S-CORE-049)")
    /* A synthetic tree: r has 5 folders f0..f4, each with 300 files. */
    NSArray * (^children)(NSString *) = ^NSArray *(NSString *path) {
      NSMutableArray *names = [NSMutableArray array];
      NSUInteger count = [path isEqual:@"/r"] ? 5 : ([path hasPrefix:@"/r/f"] ? 300 : 0);
      for (NSUInteger i = 0; i < count; i++) {
        [names addObject:[NSString stringWithFormat:@"%@/%@%lu", path,
                                                    [path isEqual:@"/r"] ? @"f" : @"x",
                                                    (unsigned long)i]];
      }
      return names;
    };
    BOOL (^isFolder)(NSString *) = ^BOOL(NSString *path) {
      return [[path lastPathComponent] hasPrefix:@"f"];
    };
    NSUInteger rows = 0;
    NSArray *expanded = GWRecursiveExpansion(@"/r", children, isFolder, 1000, &rows);
    PASS(rows <= 1000, "at most a thousand rows are added (%lu)", (unsigned long)rows)
    PASS([expanded isEqual:(@[ @"/r", @"/r/f0", @"/r/f1", @"/r/f2" ])] && rows == 905,
         "folders expand in display order until the next would not fit")
    expanded = GWRecursiveExpansion(@"/r/f0", children, isFolder, 100, &rows);
    PASS([expanded isEqual:(@[ @"/r/f0" ])] && rows == 300,
         "the folder clicked expands as a plain click would, whatever its size")
    END_SET("recursive expansion (S-VIEW-124, S-CORE-049)")

    RemoveFolder(folder);
  }
  return 0;
}
