/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Name order and the sort keys (S-CORE-014 to S-CORE-020). */

#import "CoreTestSupport.h"
#import "GWSort.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSArray *Sorted(NSArray *names, NSString *folder, GWSortKey key, BOOL ascending)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in names) {
    [items addObject:[GWItem itemAtPath:[folder stringByAppendingPathComponent:name]]];
  }
  return NamesOf(GWSortedItems(items, key, ascending));
}

static NSComparisonResult Names(NSString *a, NSString *b)
{
  return GWCompareNames(a, b);
}

int main(void)
{
  @autoreleasepool {
    START_SET("name order")
    PASS(Names(@"file2", @"file10") == NSOrderedAscending, "digits compare by value")
    PASS(Names(@"file10", @"file2") == NSOrderedDescending, "and not by text")
    PASS(Names(@"file007", @"file8") == NSOrderedAscending, "leading zeros do not count")
    PASS(Names(@"a2b10", @"a2b9") == NSOrderedDescending, "several digit runs")
    PASS(Names(@"Banana", @"apple") == NSOrderedDescending, "case is ignored")
    PASS(Names(@"apple", @"Banana") == NSOrderedAscending, "case ignored, other way")
    PASS(Names(@"File10", @"file2") == NSOrderedDescending, "case and digits together")
    PASS(Names(@"1a", @"a1") == NSOrderedAscending, "a digit sorts before a letter")
    PASS(Names(@"9", @"_") == NSOrderedAscending, "a digit sorts before punctuation")
    PASS(Names(@"é", @"Z") == NSOrderedAscending, "an accented e sorts before Z")
    PASS(Names(@"éa", @"eb") == NSOrderedAscending,
         "an accent does not move a name away from its base")
    PASS(Names(@"Zebra", @"éclair") == NSOrderedDescending,
         "an accented first letter sorts with its base letter")
    PASS(Names(@"abc", @"abc") == NSOrderedSame, "equal names are equal")
    PASS(Names(@"e", @"E") != NSOrderedSame,
         "names that differ only by case still have a fixed order")
    PASS(Names(@"abc", @"abcd") == NSOrderedAscending, "a prefix comes first")
    END_SET("name order")

    NSString *folder = MakeTempFolder();

    START_SET("sort keys")
    WriteFile(folder, @"b.txt", 10);
    WriteFile(folder, @"a.txt", 10);
    WriteFile(folder, @"c.bin", 500);
    WriteFile(folder, @"d.dat", 30);
    MakeFolder(folder, @"dir");
    MakeFolder(folder, @"Afolder");
    NSArray *all = @[ @"d.dat", @"b.txt", @"dir", @"c.bin", @"a.txt", @"Afolder" ];

    PASS(([Sorted(all, folder, GWSortByName, YES)
             isEqual:@[ @"a.txt", @"Afolder", @"b.txt", @"c.bin", @"d.dat", @"dir" ]]),
         "name order gives folders no precedence")
    PASS(([Sorted(all, folder, GWSortByName, NO)
             isEqual:@[ @"dir", @"d.dat", @"c.bin", @"b.txt", @"Afolder", @"a.txt" ]]),
         "name descending reverses it")
    PASS(([Sorted(all, folder, GWSortBySize, YES)
             isEqual:@[ @"Afolder", @"dir", @"c.bin", @"d.dat", @"a.txt", @"b.txt" ]]),
         "size: folders first, then largest first, ties by name")
    PASS(([Sorted(all, folder, GWSortBySize, NO)
             isEqual:@[ @"a.txt", @"b.txt", @"d.dat", @"c.bin", @"Afolder", @"dir" ]]),
         "size descending reverses the primary key only")

    /* Dates: set the modification times apart. */
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *dated = @[ @"a.txt", @"b.txt", @"c.bin" ];
    for (NSUInteger i = 0; i < [dated count]; i++) {
      [fm setAttributes:@{
        NSFileModificationDate : [NSDate dateWithTimeIntervalSince1970:1000000 + 100000 * i]
      }
           ofItemAtPath:[folder stringByAppendingPathComponent:dated[i]]
                  error:NULL];
    }
    PASS(([Sorted(dated, folder, GWSortByDateModified, YES)
             isEqual:@[ @"c.bin", @"b.txt", @"a.txt" ]]),
         "dates put the newest item first")
    PASS(([Sorted(dated, folder, GWSortByDateModified, NO)
             isEqual:@[ @"a.txt", @"b.txt", @"c.bin" ]]),
         "dates descending put the oldest first")

    NSArray *kinds = @[ @"b.txt", @"c.bin", @"a.txt", @"dir" ];
    NSArray *byKind = Sorted(kinds, folder, GWSortByKind, YES);
    PASS(([byKind isEqual:@[ @"c.bin", @"dir", @"a.txt", @"b.txt" ]]),
         "kind keeps one kind together, the groups in alphabetical order, each by name")

    PASS(([Sorted(@[ @"b.txt", @"a.txt" ], folder, GWSortByOwner, YES)
             isEqual:@[ @"a.txt", @"b.txt" ]]),
         "equal owners fall back to name")
    PASS(([Sorted(@[ @"b.txt", @"a.txt" ], folder, GWSortByDateCreated, NO) count] == 2),
         "created date sorts")
    END_SET("sort keys")

    START_SET("label order")
    WriteFile(folder, @"l1", 1);
    WriteFile(folder, @"l2", 1);
    WriteFile(folder, @"l3", 1);
    WriteFile(folder, @"l4", 1);
    BOOL written = WriteLabel([folder stringByAppendingPathComponent:@"l1"], GWLabelRed) &&
                   WriteLabel([folder stringByAppendingPathComponent:@"l2"], GWLabelBlue) &&
                   WriteLabel([folder stringByAppendingPathComponent:@"l3"], GWLabelGreen);
    if (!written) {
      SKIP("this file system keeps no extended attributes")
    }
    PASS([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"l1"]].label == GWLabelRed,
         "the label comes from the label bits of FinderInfo")
    PASS([GWItem itemAtPath:[folder stringByAppendingPathComponent:@"l4"]].label == GWLabelNone,
         "an item without FinderInfo has no label")
    PASS(([Sorted(@[ @"l1", @"l2", @"l3", @"l4" ], folder, GWSortByLabel, YES)
             isEqual:@[ @"l4", @"l2", @"l3", @"l1" ]]),
         "unlabelled first, then by label name: Blue, Green, Red")
    PASS(([Sorted(@[ @"l1", @"l2", @"l3", @"l4" ], folder, GWSortByLabel, NO)
             isEqual:@[ @"l1", @"l3", @"l2", @"l4" ]]),
         "S-VIEW-111 the label order reverses exactly")
    END_SET("label order")

    RemoveFolder(folder);
  }
  return 0;
}
