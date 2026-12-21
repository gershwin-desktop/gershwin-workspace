/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about the icon, list and column views that need no pointer:
 * Q-A-0182 (a place expected for a name is forgotten once the item has
 * gone), Q-A-0211 (columns keep their width), Q-A-0244 (list columns refit
 * from their defaults), Q-A-0245 (Name stays first). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

@interface GWListLayout (A3Testing)
- (CGFloat)widthOf:(NSString *)name;
- (NSArray *)visibleColumnNames;
@end

static NSString *MakeTempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwa3-%@", [[NSProcessInfo processInfo]
                                                                          globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static GWListLayout *ListOf(NSArray *items)
{
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  list.collection = collection;
  return list;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  [[NSMutableData dataWithLength:3] writeToFile:[root stringByAppendingPathComponent:@"new.txt"]
                                     atomically:NO];
  GWItem *created = [GWItem itemAtPath:[root stringByAppendingPathComponent:@"new.txt"]];
  GWListLayout *list = nil;

  START_SET("Q-A-0182 a genuine removal forgets the place expected for its name")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = @[];
  layout.collection = collection;
  [layout expectNames:@[ @"new.txt" ] atPoint:NSMakePoint(300, 200)];
  collection.items = @[ created ];
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  PASS_EQUAL([[layout shownPlaces] objectForKey:@"new.txt"],
             [NSValue valueWithPoint:NSMakePoint(300, 200)],
             "an item that arrives where it was expected takes that place");
  collection.items = @[];
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  collection.items = @[ created ];
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  PASS(![[[layout shownPlaces] objectForKey:@"new.txt"]
           isEqual:[NSValue valueWithPoint:NSMakePoint(300, 200)]],
       "a file of that name made after the first was removed is placed fresh");
  END_SET("Q-A-0182 a genuine removal forgets the place expected for its name")

  START_SET("Q-A-0211 columns keep their width whatever the width of the view")
  GWItemCollectionController *browsing = [[[GWItemCollectionController alloc] init] autorelease];
  browsing.items = @[ created ];
  BOOL fixed = YES;
  for (NSNumber *width in @[ @400, @1600 ]) {
    GWColumnLayout *browser = [[[GWColumnLayout alloc]
        initWithFrame:NSMakeRect(0, 0, [width doubleValue], 400)] autorelease];
    browser.collection = browsing;
    browser.rootPath = root;
    browser.folderPath = root;
    GWStubSelectedItems = nil;
    [browser reloadItems];
    for (NSDictionary *column in [browser columnDescriptions]) {
      fixed = fixed && NSWidth([[column objectForKey:@"frame"] rectValue]) == 205;
    }
  }
  PASS(fixed, "a column is 205 wide in a narrow view and in a wide one");
  END_SET("Q-A-0211 columns keep their width whatever the width of the view")

  START_SET("Q-A-0244 list columns the user did not resize refit from their defaults")
  list = ListOf(@[]);
  [list reloadItems];
  CGFloat kind = [list widthOf:@"kind"];
  [list setFrameSize:NSMakeSize(1600, 400)];
  PASS([list widthOf:@"kind"] == kind && [list widthOf:@"kind"] == 101,
       "a column that is not the last keeps its default when the list grows");
  PASS([list widthOf:@"description"] == 1600 - (201 + 126 + 90 + 101),
       "and the room gained goes to the last column");
  [list setFrameSize:NSMakeSize(300, 400)];
  PASS([list widthOf:@"name"] == 201 && [list widthOf:@"description"] == 100,
       "a narrow list cuts columns off, it never squeezes them below their defaults");
  list.columns = @{@"kind" : @{ @"width" : @180 }};
  [list reloadItems];
  [list setFrameSize:NSMakeSize(1400, 400)];
  PASS([list widthOf:@"kind"] == 180 && [list widthOf:@"size"] == 90,
       "a width the user set is kept, the others stay at their defaults");
  END_SET("Q-A-0244 list columns the user did not resize refit from their defaults")

  START_SET("Q-A-0245 Name stays first at the left")
  list = ListOf(@[]);
  list.columns = @{
    @"name" : @{ @"index" : @5 },
    @"size" : @{ @"index" : @0, @"visible" : @YES },
    @"kind" : @{ @"index" : @1, @"visible" : @YES }
  };
  [list reloadItems];
  PASS_EQUAL([[list visibleColumnNames] firstObject], @"name",
             "Name is first whatever place is stored for it");
  PASS_EQUAL([[list visibleColumnNames] subarrayWithRange:NSMakeRange(1, 2)],
             (@[ @"size", @"kind" ]), "the others follow in their stored order");
  list.columns = @{@"name" : @{ @"visible" : @NO }};
  [list reloadItems];
  PASS_EQUAL([[list visibleColumnNames] firstObject], @"name", "Name cannot be hidden");
  END_SET("Q-A-0245 Name stays first at the left")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
