/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list that shows search results (Search.md 1.5): the Where column
 * that tells equal names apart, and its sort. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

static NSString *MakeFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwresults-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static GWItem *MakeItem(NSString *root, NSString *folder, NSString *name)
{
  NSString *dir = [root stringByAppendingPathComponent:folder];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *path = [dir stringByAppendingPathComponent:name];
  [[NSMutableData dataWithLength:3] writeToFile:path atomically:NO];
  return [GWItem itemAtPath:path];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeFolder();
  GWListLayout *list = nil;
  GWItem *inB = nil;
  GWItem *inA = nil;
  GWItem *lone = nil;

  START_SET("S-SRCH-400 the Where column")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The same name in two folders, found in the order b, a. */
  inB = MakeItem(root, @"b", @"same.txt");
  inA = MakeItem(root, @"a", @"same.txt");
  lone = MakeItem(root, @"a", @"zeta.txt");
  GWItemCollectionController *collection = [[GWItemCollectionController alloc] init];
  collection.items = @[ inB, inA, lone ];
  list = [[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)];
  list.collection = collection;
  list.columns = @{@"where" : @{ @"visible" : @YES, @"index" : @100 }};
  [list reloadItems];
  PASS([[list visibleColumnNames] containsObject:@"where"],
       "Where shows when a search asks for it");
  NSString *folderA = [root stringByAppendingPathComponent:@"a"];
  NSString *folderB = [root stringByAppendingPathComponent:@"b"];
  PASS_EQUAL([[list cellsOfItem:inA] objectForKey:@"where"], folderA,
             "Where is the folder that holds the item");
  PASS_EQUAL([[list cellsOfItem:inB] objectForKey:@"where"], folderB,
             "so two items with the same name can be told apart");
  END_SET("S-SRCH-400 the Where column")

  START_SET("S-SRCH-400 sorting by Where")
  [list sortByColumn:@"where"];
  NSArray *paths = [[list displayedItems] valueForKey:@"path"];
  NSArray *expected = @[ inA.path, lone.path, inB.path ];
  PASS_EQUAL(paths, expected, "the results sort by the folder that holds them");
  END_SET("S-SRCH-400 sorting by Where")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
