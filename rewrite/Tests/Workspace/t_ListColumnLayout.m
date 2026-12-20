/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list and column views' own rules that need no pointer: the default
 * columns and their widths (S-VIEW-105), a hidden sort column (S-VIEW-110),
 * row heights (S-VIEW-114), what the cells say (S-VIEW-115) and the width
 * of a column (S-VIEW-202). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

@interface GWListLayout (Testing)
- (CGFloat)rowHeight;
- (CGFloat)widthOf:(NSString *)name;
- (BOOL)ascendingOf:(NSString *)name;
@end

static NSString *MakeTempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlist-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static GWListLayout *ListOf(NSArray *items)
{
  GWListLayout *list = [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  list.collection = collection;
  return list;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = MakeTempFolder();
  [[NSMutableData dataWithLength:3] writeToFile:[root stringByAppendingPathComponent:@"plain.txt"]
                                     atomically:NO];
  GWItem *plain = [GWItem itemAtPath:[root stringByAppendingPathComponent:@"plain.txt"]];
  GWListLayout *list = nil;

  START_SET("S-VIEW-105 the default columns and their widths")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  list = ListOf(@[]);
  [list reloadItems];
  PASS_EQUAL([list visibleColumnNames],
             (@[ @"name", @"dateModified", @"size", @"kind", @"description" ]),
             "a folder with no columns of its own shows the default five");
  NSDictionary *all = [list effectiveColumns];
  PASS([[[all objectForKey:@"name"] objectForKey:@"width"] doubleValue] == 201 &&
           [[[all objectForKey:@"dateModified"] objectForKey:@"width"] doubleValue] == 126 &&
           [[[all objectForKey:@"size"] objectForKey:@"width"] doubleValue] == 90 &&
           [[[all objectForKey:@"kind"] objectForKey:@"width"] doubleValue] == 101 &&
           [[[all objectForKey:@"description"] objectForKey:@"width"] doubleValue] == 100,
       "Name 201, Date Modified 126, Size 90, Kind 101 and Description 100 points wide");
  PASS([list widthOf:@"description"] == 1000 - (201 + 126 + 90 + 101),
       "the last column shown takes the room left");
  list.columns = @{@"size" : @{@"width" : @150}};
  [list reloadItems];
  PASS([[[[list effectiveColumns] objectForKey:@"size"] objectForKey:@"width"] doubleValue] == 150 &&
           [[[[list effectiveColumns] objectForKey:@"kind"] objectForKey:@"width"] doubleValue] == 101,
       "a width the user set is kept, the others stay at their defaults");
  END_SET("S-VIEW-105 the default columns and their widths")

  START_SET("S-VIEW-110 hiding the sort column sorts by Name")
  list = ListOf(@[]);
  list.columns = @{
    @"name" : @{@"ascending" : @NO},
    @"size" : @{@"visible" : @NO, @"ascending" : @YES}
  };
  list.sortColumn = @"size";
  [list reloadItems];
  PASS_EQUAL(list.sortColumn, @"name", "the hidden sort column gives way to Name");
  PASS(![list ascendingOf:@"name"], "in the direction Name last had");
  PASS([[[list.columns objectForKey:@"size"] objectForKey:@"ascending"] boolValue],
       "the hidden column keeps its own direction");
  END_SET("S-VIEW-110 hiding the sort column sorts by Name")

  START_SET("S-VIEW-114 row height follows the text and icon size")
  list = ListOf(@[]);
  BOOL small = YES;
  BOOL large = YES;
  for (CGFloat size = 10; size <= 16; size++) {
    list.textSize = size;
    list.iconSize = 16;
    small = small && [list rowHeight] == size + 7;
    list.iconSize = 32;
    large = large && [list rowHeight] == 39;
  }
  PASS(small, "with 16-point icons it is the text size plus 7 (17 to 23)");
  PASS(large, "with 32-point icons it is 39 at every text size");
  list.textSize = 40;
  list.iconSize = 32;
  PASS([list rowHeight] == 47, "a text size larger than the icon needs makes the row taller");
  END_SET("S-VIEW-114 row height follows the text and icon size")

  START_SET("S-VIEW-115 what the cells say")
  list = ListOf(@[ plain ]);
  list.columns = @{
    @"label" : @{@"visible" : @YES},
    @"comments" : @{@"visible" : @YES},
    @"version" : @{@"visible" : @YES}
  };
  [list reloadItems];
  NSDictionary *cells = [list cellsOfItem:plain];
  PASS_EQUAL([cells objectForKey:@"label"], @"--", "no label shows --");
  PASS_EQUAL([cells objectForKey:@"comments"], @"--", "no comment shows --");
  PASS_EQUAL([cells objectForKey:@"version"], @"--", "no version shows --");
  plain.label = GWLabelRed;
  PASS_EQUAL([[list cellsOfItem:plain] objectForKey:@"label"], @"Red", "a label shows its name");
  NSString *shortOnly = [root stringByAppendingPathComponent:@"Short.app"];
  NSString *buildOnly = [root stringByAppendingPathComponent:@"Build.app"];
  for (NSString *bundle in @[ shortOnly, buildOnly ]) {
    [files createDirectoryAtPath:[bundle stringByAppendingPathComponent:@"Contents"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
  }
  [@{@"CFBundleShortVersionString" : @"1.2", @"CFBundleVersion" : @"34"}
      writeToFile:[shortOnly stringByAppendingPathComponent:@"Contents/Info.plist"]
       atomically:NO];
  [@{@"CFBundleVersion" : @"34"}
      writeToFile:[buildOnly stringByAppendingPathComponent:@"Contents/Info.plist"]
       atomically:NO];
  PASS_EQUAL([[list cellsOfItem:[GWItem itemAtPath:shortOnly]] objectForKey:@"version"], @"1.2",
             "a package's version is its short version string");
  PASS_EQUAL([[list cellsOfItem:[GWItem itemAtPath:buildOnly]] objectForKey:@"version"], @"34",
             "else its build version");
  PASS(GWListTextSize(8) == 10 && GWListTextSize(13) == 13 && GWListTextSize(40) == 16,
       "the text size is clamped to 10 to 16");
  END_SET("S-VIEW-115 what the cells say")

  START_SET("S-VIEW-108 the Size column keeps room for the longest size")
  NSString *wide = [root stringByAppendingPathComponent:@"wide.txt"];
  [[NSMutableData dataWithLength:999] writeToFile:wide atomically:NO];
  GWItem *wideItem = [GWItem itemAtPath:wide];
  list = ListOf(@[ wideItem ]);
  list.columns = @{@"size" : @{@"width" : @40}};
  [list reloadItems];
  NSDictionary *face = @{NSFontAttributeName : [NSFont systemFontOfSize:list.textSize]};
  CGFloat text = ceil([@"999 bytes" sizeWithAttributes:face].width);
  PASS([list widthOf:@"size"] >= text + 27,
       "a narrow stored width grows to the text and its insets");
  list.columns = @{@"size" : @{@"width" : @300}};
  [list reloadItems];
  PASS([list widthOf:@"size"] == 300, "a wider stored width is kept");
  END_SET("S-VIEW-108 the Size column keeps room for the longest size")

  START_SET("S-VIEW-202 a column is 205 wide, in whole points, never below 100")
  GWColumnLayout *columns = [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)]
      autorelease];
  PASS(columns.columnWidth == 205, "205 by default");
  columns.columnWidth = 50;
  PASS(columns.columnWidth >= 100, "never below 100");
  columns.columnWidth = 150.6;
  PASS(columns.columnWidth == floor(columns.columnWidth), "a width is a whole number of points");
  END_SET("S-VIEW-202 a column is 205 wide, in whole points, never below 100")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
