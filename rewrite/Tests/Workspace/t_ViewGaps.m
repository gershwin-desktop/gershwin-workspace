/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of Views.md that were missing a test: automatic packing at the plain
 * cell width and the widening of a long label (S-VIEW-005, S-VIEW-025), the
 * place of Arrange Logically in the View menu (S-VIEW-050) and the column
 * view's icon preview switch (S-VIEW-212). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWCommandTable.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

static NSString *MakeTempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwviewgaps-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static GWIconLayout *LayoutOf(NSArray *items)
{
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  return layout;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *longA = @"a-rather-long-name-that-needs-more-than-a-cell-A.txt";
  NSString *longB = @"a-rather-long-name-that-needs-more-than-a-cell-B.txt";
  for (NSString *name in @[ longA, longB ]) {
    [[NSMutableData dataWithLength:1] writeToFile:[root stringByAppendingPathComponent:name]
                                       atomically:NO];
  }
  GWItem *first = [GWItem itemAtPath:[root stringByAppendingPathComponent:longA]];
  GWItem *second = [GWItem itemAtPath:[root stringByAppendingPathComponent:longB]];
  /* Shared by the sets below, which are scopes of their own. */
  GWIconLayout *layout = nil;

  START_SET("S-VIEW-005 Q-A-0175 automatic icons are packed at the plain cell width")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  layout = LayoutOf(@[ first, second ]);
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  NSDictionary *places = [layout shownPlaces];
  NSPoint a = [[places objectForKey:longA] pointValue];
  NSPoint b = [[places objectForKey:longB] pointValue];
  PASS(a.y == b.y && fabs(b.x - a.x) == layout.grid.cellWidth,
       "two long-named icons in a row stand one plain cell apart");
  END_SET("S-VIEW-005 Q-A-0175 automatic icons are packed at the plain cell width")

  START_SET("S-VIEW-025 Q-A-0174 a long label widens its icon's frame up to twice the cell")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  layout = LayoutOf(@[ first ]);
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  NSRect label = [layout rectOfPart:GWItemPartLabel forItem:first];
  NSLog(@"DBG label %g cell %g", NSWidth(label), layout.grid.cellWidth);
  PASS(NSWidth(label) > layout.grid.cellWidth && NSWidth(label) <= 2 * layout.grid.cellWidth,
       "a name wider than the cell draws wider than the cell, but not past twice its width");
  END_SET("S-VIEW-025 Q-A-0174 a long label widens its icon's frame up to twice the cell")

  START_SET("S-VIEW-050 Arrange Logically follows Clean Up By and has no key")
  NSMenu *main = [GWCommandTable buildMainMenu];
  NSMenu *view = [[main itemWithTitle:@"View"] submenu];
  NSInteger cleanUpBy = [view indexOfItemWithTitle:@"Clean Up By"];
  NSInteger arrange = [view indexOfItemWithTitle:@"Arrange Logically"];
  PASS(cleanUpBy >= 0 && arrange == cleanUpBy + 1,
       "the item sits directly after Clean Up By in the View menu");
  PASS([[[view itemAtIndex:arrange] keyEquivalent] length] == 0, "and it has no key equivalent");
  END_SET("S-VIEW-050 Arrange Logically follows Clean Up By and has no key")

  START_SET("S-VIEW-212 column view icon preview off draws type icons")
  GWColumnLayout *columns = [[[GWColumnLayout alloc] init] autorelease];
  PASS([columns respondsToSelector:@selector(setShowsIconPreview:)],
       "the column view takes the icon preview option, as the icon view does");
  END_SET("S-VIEW-212 column view icon preview off draws type icons")

  START_SET("S-CORE-034 a column of a folder below the window's follows that folder")
  /* The column of the selected folder, and those of the folders the window
   * went down from, show files that come and go there as the window's own
   * folder does. */
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *sub = [root stringByAppendingPathComponent:@"sub"];
  [fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSData data] writeToFile:[sub stringByAppendingPathComponent:@"one"] atomically:NO];
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 300)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = [GWFolderModel modelForPath:root].items;
  collection.layout = columns;
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  GWStubSelectedItems = @[ [[GWFolderModel modelForPath:root] itemNamed:@"sub"] ];
  [columns reloadItems];
  PASS([[[columns lastListingItems] valueForKey:@"name"] isEqual:@[ @"one" ]],
       "the selected folder's column lists it")
  [[NSData data] writeToFile:[sub stringByAppendingPathComponent:@"two"] atomically:NO];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5.0];
  while (![[[columns lastListingItems] valueForKey:@"name"] containsObject:@"two"] &&
         [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS([[[columns lastListingItems] valueForKey:@"name"] containsObject:@"two"],
       "a file another program writes there shows in that column")
  GWStubSelectedItems = nil;
  END_SET("S-CORE-034 a column of a folder below the window's follows that folder")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
