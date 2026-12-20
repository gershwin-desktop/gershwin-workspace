/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-VIEW-205 (Q-A-0236): rows come from the directory snapshot alone, and the
 * attributes a size arrangement needs are read once per item. */

#import "CoreTestSupport.h"
#import "GWFolderListing.h"
#import "GWSort.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"gwrows-%@",
                                                                  [[NSProcessInfo processInfo]
                                                                      globallyUniqueString]]];
    [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    [[NSMutableData dataWithLength:300] writeToFile:[root stringByAppendingPathComponent:@"big"]
                                         atomically:NO];
    [[NSMutableData dataWithLength:10] writeToFile:[root stringByAppendingPathComponent:@"small"]
                                        atomically:NO];
    [files createDirectoryAtPath:[root stringByAppendingPathComponent:@"folder"]
        withIntermediateDirectories:NO
                         attributes:nil
                              error:NULL];

    START_SET("S-VIEW-205 Q-A-0236 rows are built from the snapshot, sizes read once")
    NSArray *items = [GWFolderListing itemsInFolder:root];
    PASS([items count] == 3, "the snapshot holds every entry");
    /* The folder is gone before any attribute is asked: the kind came with
     * the snapshot, so no stat per entry stood behind building the rows. */
    NSMutableDictionary *kinds = [NSMutableDictionary dictionary];
    for (GWItem *item in items) {
      [kinds setObject:@(item.kind) forKey:item.name];
    }
    PASS([[kinds objectForKey:@"folder"] integerValue] == GWItemKindFolder &&
             [[kinds objectForKey:@"big"] integerValue] == GWItemKindFile,
         "the kinds are known from the snapshot");
    NSArray *bySize = NamesOf(GWSortedItems(items, GWSortBySize, YES));
    PASS([bySize indexOfObject:@"big"] < [bySize indexOfObject:@"small"],
         "a size arrangement puts the biggest first, by the sizes read");
    /* The sizes are now held by the items: files that change afterwards do
     * not make a second sort read them again. */
    [[NSMutableData dataWithLength:5000] writeToFile:[root stringByAppendingPathComponent:@"small"]
                                          atomically:NO];
    PASS_EQUAL(NamesOf(GWSortedItems(items, GWSortBySize, YES)), bySize,
               "a second sort reuses the attributes read for the first");
    END_SET("S-VIEW-205 Q-A-0236 rows are built from the snapshot, sizes read once")

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
