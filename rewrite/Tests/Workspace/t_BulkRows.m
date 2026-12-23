/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A folder of thousands of items in the list and column views
 * (S-CORE-035): what the views work out for every row after another
 * program filled the folder takes time in proportion to the rows, not to
 * their square, so the folder's new state shows at once. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"
#import <GWCore/GWCollectionRules.h>

static const NSUInteger Rows = 3000;

/* Seconds the block took. */
static NSTimeInterval Timed(void (^work)(void))
{
  NSDate *start = [NSDate date];
  work();
  return -[start timeIntervalSinceNow];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwbulk-%@", [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  NSMutableArray *items = [NSMutableArray array];

  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  root = [root stringByResolvingSymlinksInPath];
  for (NSUInteger i = 0; i < Rows; i++) {
    NSString *path =
        [root stringByAppendingPathComponent:[NSString stringWithFormat:@"file-%04lu.txt",
                                                                        (unsigned long)i]];
    [[NSData dataWithBytes:"x" length:1] writeToFile:path atomically:NO];
    [items addObject:[GWItem itemAtPath:path]];
  }

  START_SET("S-CORE-035 a column view finds the place of each of thousands of rows at once")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  [columns reloadItems];
  __block BOOL ordered = YES;
  NSTimeInterval took = Timed(^{
    CGFloat previous = -1;
    for (GWItem *item in [columns displayedItems]) {
      NSRect row = [columns rectOfPart:GWItemPartWhole forItem:item];
      ordered = ordered && NSMinY(row) > previous;
      previous = NSMinY(row);
    }
  });
  printf("column rows of %lu items: %.3f s\n", (unsigned long)Rows, took);
  PASS([[columns displayedItems] count] == Rows && ordered,
       "every row is found, one below the other")
  PASS(took < 0.5, "the places of all rows are found in well under a second")
  END_SET("S-CORE-035 a column view finds the place of each of thousands of rows at once")

  START_SET("S-CORE-035 a list writes the cells of thousands of rows at once")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  list.collection = collection;
  [list reloadItems];
  __block NSDictionary *first = nil;
  NSTimeInterval took = Timed(^{
    for (GWItem *item in [list displayedItems]) {
      NSDictionary *cells = [list cellsOfItem:item];
      if (first == nil) {
        first = [cells retain];
      }
    }
  });
  printf("list cells of %lu rows: %.3f s\n", (unsigned long)Rows, took);
  PASS_EQUAL([first objectForKey:@"dateModified"],
             GWDateText([[[list displayedItems] firstObject] modificationDate], NO),
             "a row's date is written as anywhere else")
  PASS(took < 0.5, "the cells of all rows are written in well under a second")
  [first release];
  END_SET("S-CORE-035 a list writes the cells of thousands of rows at once")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
