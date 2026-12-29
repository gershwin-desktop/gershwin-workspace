/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list and column views' own rules that need no pointer: the default
 * columns and their widths (S-VIEW-105), a hidden sort column (S-VIEW-110),
 * row heights (S-VIEW-114), what the cells say (S-VIEW-115) and the width
 * of a column (S-VIEW-202), hidden columns (S-VIEW-103), stored options
 * (S-VIEW-104), sorting once settled (S-VIEW-113) and the preview column
 * (S-VIEW-214). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWExtensionsManager.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "GWLookInsidePreview.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

@interface GWListLayout (Testing)
- (CGFloat)rowHeight;
- (CGFloat)widthOf:(NSString *)name;
- (BOOL)ascendingOf:(NSString *)name;
@end

/* Counts the sorts a user asked for (S-VIEW-104). */
@interface ListChangeCounter : NSObject <GWListLayoutDelegate>
@property (nonatomic) NSUInteger changes;
@end

@implementation ListChangeCounter
- (void)listLayoutDidChangeSort:(GWListLayout *)list
{
  self.changes++;
}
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
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  list.collection = collection;
  return list;
}

/* The views a column view shows besides its columns' scrollers. */
static NSArray *PreviewViews(NSView *view)
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSView *sub in [view subviews]) {
    if (![sub isKindOfClass:[NSScroller class]]) {
      [found addObject:sub];
    }
  }
  return found;
}

/* Draws a view once in a window, as the toolkit does on its own. */
static void DrawOnce(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [window orderFront:nil];
  /* Showing the window drew the view once already; this draw is the one counted. */
  [GWStubBadgeDraws() removeAllObjects];
  [view lockFocus];
  [view drawRect:[view bounds]];
  [view unlockFocus];
  [window orderOut:nil];
  [window setContentView:nil];
  [window release];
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
  PASS([[[[list effectiveColumns] objectForKey:@"size"] objectForKey:@"width"] doubleValue] ==
               150 &&
           [[[[list effectiveColumns] objectForKey:@"kind"] objectForKey:@"width"] doubleValue] ==
               101,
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

  START_SET("S-CORE-021 a list remembers a sort direction per column")
  list = ListOf(@[]);
  list.columns = @{};
  [list sortByColumn:@"size"];
  [list sortByColumn:@"size"];
  BOOL sizeDirection = [list ascendingOf:@"size"];
  [list sortByColumn:@"name"];
  PASS_EQUAL(list.sortColumn, @"name", "a click on another header sorts by that column");
  [list sortByColumn:@"size"];
  PASS_EQUAL(list.sortColumn, @"size", "and coming back sorts by Size");
  PASS([list ascendingOf:@"size"] == sizeDirection,
       "coming back to a column restores the direction it last had");
  END_SET("S-CORE-021 a list remembers a sort direction per column")

  START_SET("S-VIEW-109 the first click on a column sorts in its natural direction")
  /* A folder's store keeps every column's direction, but a window that
   * shows the folder anew starts each column the natural way: newest or
   * largest first, text from A, as the old application does. */
  list = ListOf(@[]);
  list.columns = @{
    @"dateModified" : @{ @"ascending" : @YES },
    @"dateCreated" : @{ @"ascending" : @YES },
    @"dateLastOpened" : @{ @"ascending" : @YES },
    @"size" : @{ @"ascending" : @YES },
    @"kind" : @{ @"ascending" : @NO },
    @"label" : @{ @"ascending" : @NO },
    @"version" : @{ @"ascending" : @NO },
    @"comments" : @{ @"ascending" : @NO },
    @"name" : @{ @"ascending" : @NO }
  };
  list.sortColumn = @"description";
  for (NSString *column in @[ @"dateModified", @"dateCreated", @"dateLastOpened", @"size" ]) {
    [list sortByColumn:column];
    PASS(![list ascendingOf:column], "one click on %s puts the newest or largest first",
         [column UTF8String]);
  }
  for (NSString *column in @[ @"kind", @"label", @"version", @"comments", @"name" ]) {
    [list sortByColumn:column];
    PASS([list ascendingOf:column], "one click on %s sorts from A", [column UTF8String]);
  }
  [list sortByColumn:@"name"];
  PASS(![list ascendingOf:@"name"], "a second click turns the direction round");
  [list sortByColumn:@"size"];
  [list sortByColumn:@"size"];
  [list sortByColumn:@"name"];
  [list sortByColumn:@"size"];
  PASS([list ascendingOf:@"size"], "a column clicked before in this window keeps its direction");
  [list forgetSortDirections];
  list.columns = @{@"size" : @{ @"ascending" : @YES }};
  list.sortColumn = @"size";
  [list sortByColumn:@"size"];
  PASS(![list ascendingOf:@"size"], "a click on the stored sort column turns its direction");
  [list forgetSortDirections];
  list.columns = @{@"size" : @{ @"ascending" : @YES }};
  list.sortColumn = @"size";
  [list sortByColumn:@"name"];
  [list sortByColumn:@"size"];
  PASS([list ascendingOf:@"size"], "the column the folder came sorted by keeps its direction");
  [list forgetSortDirections];
  list.columns = @{@"dateModified" : @{ @"ascending" : @YES }};
  list.sortColumn = @"name";
  [list sortByColumn:@"dateModified"];
  PASS(![list ascendingOf:@"dateModified"],
       "another folder in the window starts each column the natural way again");
  END_SET("S-VIEW-109 the first click on a column sorts in its natural direction")

  START_SET("S-VIEW-109 a click on a column title shows the top of the list")
  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 200; i++) {
    NSString *name = [NSString stringWithFormat:@"row%03d.txt", i];
    [[NSData data] writeToFile:[root stringByAppendingPathComponent:name] atomically:NO];
    [many addObject:[GWItem itemAtPath:[root stringByAppendingPathComponent:name]]];
  }
  list = ListOf(many);
  NSScrollView *scroll =
      [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)] autorelease];
  [scroll setDocumentView:list];
  [list reloadItems];
  [list scrollPoint:NSMakePoint(0, 1000)];
  PASS(NSMinY([list visibleRect]) > 500, "the list is scrolled down");
  [list sortByColumn:@"size"];
  PASS(NSMinY([list visibleRect]) == 0, "a sort by a click scrolls back to the first row");
  for (int i = 0; i < 200; i++) {
    [files
        removeItemAtPath:[root
                             stringByAppendingPathComponent:[NSString
                                                                stringWithFormat:@"row%03d.txt", i]]
                   error:NULL];
  }
  END_SET("S-VIEW-109 a click on a column title shows the top of the list")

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
  /* The size is known once the row's decoration is read (S-VIEW-116). */
  [[GWDecorationQueue sharedQueue] drainUpTo:10];
  NSDictionary *face = @{NSFontAttributeName : [NSFont systemFontOfSize:list.textSize]};
  CGFloat text =
      ceil([[[list cellsOfItem:wideItem] objectForKey:@"size"] sizeWithAttributes:face].width);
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

  START_SET("S-VIEW-103 a hidden column keeps its place, width and direction")
  list = ListOf(@[]);
  list.columns = @{
    @"name" : @{ @"index" : @0 },
    @"size" : @{ @"index" : @1, @"width" : @130, @"visible" : @NO, @"ascending" : @NO },
    @"kind" : @{ @"index" : @2 },
    @"dateModified" : @{ @"index" : @3 }
  };
  [list reloadItems];
  PASS(![[list visibleColumnNames] containsObject:@"size"], "a hidden column is not shown");
  NSDictionary *hidden = [[list effectiveColumns] objectForKey:@"size"];
  PASS([[hidden objectForKey:@"index"] integerValue] == 1 &&
           [[hidden objectForKey:@"width"] doubleValue] == 130 &&
           ![[hidden objectForKey:@"ascending"] boolValue],
       "but its place, width and direction are still there");
  NSMutableDictionary *back = [[list effectiveColumns] mutableCopy];
  NSMutableDictionary *shown = [[back objectForKey:@"size"] mutableCopy];
  [shown setObject:@YES forKey:@"visible"];
  [back setObject:shown forKey:@"size"];
  list.columns = back;
  [list reloadItems];
  PASS_EQUAL([[list visibleColumnNames] subarrayWithRange:NSMakeRange(0, 2)],
             (@[ @"name", @"size" ]), "it comes back at its old place");
  PASS([list widthOf:@"size"] == 130 && ![list ascendingOf:@"size"],
       "with its own width and direction");
  END_SET("S-VIEW-103 a hidden column keeps its place, width and direction")

  START_SET("S-VIEW-104 Q-C-0043 Q-A-0259 stored list options announce no user change")
  ListChangeCounter *counter = [[[ListChangeCounter alloc] init] autorelease];
  list = ListOf(@[ plain ]);
  list.delegate = counter;
  NSDictionary *stored = @{
    @"name" : @{ @"index" : @0 },
    @"size" : @{ @"index" : @1, @"visible" : @NO, @"ascending" : @YES },
    @"kind" : @{ @"index" : @2, @"visible" : @YES }
  };
  /* The order the app applies them in, then the other way round: the stored
   * sort column is hidden, so the result must not depend on the order. */
  list.columns = stored;
  list.sortColumn = @"size";
  list.textSize = 14;
  list.iconSize = 32;
  list.useRelativeDates = YES;
  [list reloadItems];
  NSArray *shownNow = [list visibleColumnNames];
  PASS_EQUAL(list.sortColumn, @"name", "a hidden stored sort column is replaced by Name");
  GWListLayout *other = ListOf(@[ plain ]);
  other.sortColumn = @"size";
  other.columns = stored;
  [other reloadItems];
  PASS_EQUAL(other.sortColumn, list.sortColumn,
             "whichever of the two is applied first, the sort column is a shown one");
  PASS_EQUAL([other visibleColumnNames], shownNow, "and the same columns are shown");
  PASS(counter.changes == 0, "applying stored options announces no change");
  [list sortByColumn:@"kind"];
  PASS(counter.changes == 1, "a user's own sort is announced once");
  END_SET("S-VIEW-104 Q-C-0043 Q-A-0259 stored list options announce no user change")

  START_SET("S-VIEW-113 rows move only when the sort is settled")
  NSString *bigger = [root stringByAppendingPathComponent:@"fb"];
  NSString *smaller = [root stringByAppendingPathComponent:@"fa"];
  [files createDirectoryAtPath:bigger withIntermediateDirectories:NO attributes:nil error:NULL];
  [files createDirectoryAtPath:smaller withIntermediateDirectories:NO attributes:nil error:NULL];
  GWItem *fb = [GWItem itemAtPath:bigger];
  GWItem *fa = [GWItem itemAtPath:smaller];
  list = ListOf(@[ fa, fb ]);
  list.sortColumn = @"size";
  [list reloadItems];
  NSArray *before = [[list displayedItems] valueForKey:@"name"];
  PASS_EQUAL(before, (@[ @"fa", @"fb" ]), "with no sizes yet the folders are in name order");
  list.folderSizes = @{bigger : @5000, smaller : @10};
  PASS_EQUAL([[list displayedItems] valueForKey:@"name"], before,
             "the numbers arriving redraw the cells and move no row");
  [list sortWhenSettled];
  PASS_EQUAL([[list displayedItems] valueForKey:@"name"], (@[ @"fb", @"fa" ]),
             "the rows move once the sort is settled, the larger folder first");
  END_SET("S-VIEW-113 rows move only when the sort is settled")

  START_SET("S-VIEW-214 a selected folder gets its own column, a file its preview")
  NSString *sub = [root stringByAppendingPathComponent:@"sub"];
  [files createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
  GWItem *subItem = [GWItem itemAtPath:sub];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = @[ subItem, plain ];
  GWColumnLayout *browser =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  browser.collection = collection;
  browser.rootPath = root;
  browser.folderPath = root;
  GWStubSelectedItems = [@[ subItem ] retain];
  [browser reloadItems];
  NSArray *described = [browser columnDescriptions];
  PASS([described count] == 2 && [[[described lastObject] objectForKey:@"path"] isEqual:sub] &&
           ![[[described lastObject] objectForKey:@"preview"] boolValue],
       "a selected folder shows its contents in a column of its own");
  GWStubSelectedItems = [@[ plain ] retain];
  [browser reloadItems];
  described = [browser columnDescriptions];
  PASS([described count] == 2 && [[[described lastObject] objectForKey:@"preview"] boolValue],
       "a selected file gets the preview column");
  /* A package is one item, as a file is: the old application shows its
   * preview and does not list what it holds. */
  NSString *app = [root stringByAppendingPathComponent:@"Tool.app"];
  [files createDirectoryAtPath:[app stringByAppendingPathComponent:@"Resources"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  GWItem *appItem = [GWItem itemAtPath:app];
  collection.items = @[ subItem, plain, appItem ];
  GWStubSelectedItems = [@[ appItem ] retain];
  [browser reloadItems];
  described = [browser columnDescriptions];
  PASS([described count] == 2 && [[[described lastObject] objectForKey:@"path"] isEqual:app] &&
           [[[described lastObject] objectForKey:@"preview"] boolValue],
       "S-VIEW-214 a selected application gets the preview column, not its contents (%s)",
       [[described description] UTF8String]);
  browser.showsPreviewColumn = NO;
  [browser reloadItems];
  PASS([[browser columnDescriptions] count] == 1,
       "S-VIEW-214 nor a column of its contents with the preview switched off");
  browser.showsPreviewColumn = YES;
  collection.items = @[ subItem, plain ];
  GWStubSelectedItems = [@[ plain ] retain];
  browser.showsPreviewColumn = NO;
  [browser reloadItems];
  PASS([[browser columnDescriptions] count] == 1, "unless the preview is switched off");
  GWStubSelectedItems = nil;
  [browser reloadItems];
  NSArray *columnItems = [browser displayedItems];
  PASS([columnItems count] > 1 &&
           [browser itemInDirection:GWDirectionRight from:nil] == [columnItems firstObject] &&
           [browser itemInDirection:GWDirectionDown from:nil] == [columnItems firstObject] &&
           [browser itemInDirection:GWDirectionUp from:nil] == [columnItems lastObject] &&
           [browser itemInDirection:GWDirectionLeft from:nil] == nil,
       "S-CORE-066: with nothing selected Right and Down start at the top, Up at the end");
  PASS([browser escapeKeepsSelection], "S-VIEW-216 Escape leaves the selection of a column view");

  {
    /* The folder row ends in a filled disclosure triangle, not a ">" sign. */
    NSRect row = [browser rectOfPart:GWItemPartWhole forItem:subItem];
    NSWindow *host = [[NSWindow alloc] initWithContentRect:[browser frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
    [host setContentView:browser];
    [host orderFront:nil];
    [browser lockFocus];
    [browser drawRect:[browser bounds]];
    NSBitmapImageRep *rep =
        [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[browser bounds]] autorelease];
    [browser unlockFocus];
    NSColor *mid = [[rep colorAtX:(NSInteger)(NSMaxX(row) - 12) y:(NSInteger)NSMidY(row)]
        colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    NSColor *back = [[rep colorAtX:(NSInteger)(NSMaxX(row) - 39) y:(NSInteger)NSMidY(row)]
        colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    PASS(fabs([mid redComponent] - [back redComponent]) > 0.3,
         "S-VIEW-201 a folder row ends in a filled triangle (%g against %g)",
         (double)[mid redComponent], (double)[back redComponent]);
    [host orderOut:nil];
    [host setContentView:nil];
  }
  END_SET("S-VIEW-214 a selected folder gets its own column, a file its preview")

  START_SET("S-VIEW-202 each column scrolls on its own")
  NSString *tall = [root stringByAppendingPathComponent:@"tall"];
  NSString *zsub = [tall stringByAppendingPathComponent:@"zsub"];
  [files createDirectoryAtPath:zsub withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:1] writeToFile:[zsub stringByAppendingPathComponent:@"inner.txt"]
                                     atomically:NO];
  NSMutableArray *tallItems = [NSMutableArray array];
  for (int i = 1; i <= 40; i++) {
    NSString *path =
        [tall stringByAppendingPathComponent:[NSString stringWithFormat:@"item%02d", i]];
    [[NSMutableData dataWithLength:1] writeToFile:path atomically:NO];
    [tallItems addObject:[GWItem itemAtPath:path]];
  }
  GWItem *zsubItem = [GWItem itemAtPath:zsub];
  [tallItems addObject:zsubItem];
  GWItemCollectionController *tallOwn = [[[GWItemCollectionController alloc] init] autorelease];
  tallOwn.items = tallItems;
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  columns.collection = tallOwn;
  columns.rootPath = tall;
  columns.folderPath = tall;
  GWStubSelectedItems = [@[ zsubItem ] retain];
  [columns reloadItems];
  NSRect zsubRow = [columns rectOfPart:GWItemPartWhole forItem:zsubItem];
  GWItem *innerItem = [GWItem itemAtPath:[zsub stringByAppendingPathComponent:@"inner.txt"]];
  NSRect innerRow = [columns rectOfPart:GWItemPartWhole forItem:innerItem];
  PASS(NSHeight([columns frame]) == 400, "the columns keep the height of the view (%g)",
       (double)NSHeight([columns frame]));
  PASS(NSContainsRect([columns bounds], zsubRow) && NSMinX(zsubRow) < 205,
       "a folder selected at the bottom of a long column is scrolled into view (%s)",
       [NSStringFromRect(zsubRow) UTF8String]);
  PASS(NSMinY(innerRow) == 0 && NSMinX(innerRow) >= 205,
       "the folder's own column starts at its top (%s)", [NSStringFromRect(innerRow) UTF8String]);
  NSArray *described2 = [columns columnDescriptions];
  PASS([[[described2 objectAtIndex:0] objectForKey:@"scrollOffset"]
           isEqual:NSStringFromPoint(NSMakePoint(0, 41 * 19 - 400))] &&
           [[[described2 objectAtIndex:1] objectForKey:@"scrollOffset"]
               isEqual:NSStringFromPoint(NSZeroPoint)],
       "each column reports its own scroll offset (%s)", [[described2 description] UTF8String]);
  GWStubSelectedItems = [@[ [tallItems objectAtIndex:0] ] retain];
  [columns reloadItems];
  PASS(NSMinY([columns rectOfPart:GWItemPartWhole forItem:[tallItems objectAtIndex:0]]) == 0,
       "selecting the first item scrolls its column back to the top");
  [columns scrollItemToVisible:zsubItem];
  PASS(NSContainsRect([columns bounds], [columns rectOfPart:GWItemPartWhole forItem:zsubItem]),
       "an item scrolled to is shown in its column");
  GWStubSelectedItems = nil;
  END_SET("S-VIEW-202 each column scrolls on its own")

  START_SET("S-LOOK-202 the preview column shows the content picture of a text, the icon otherwise")
  NSString *notesPath = [root stringByAppendingPathComponent:@"notes.txt"];
  [@"some words" writeToFile:notesPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWItem *notes = [GWItem itemAtPath:notesPath];
  GWItemCollectionController *own = [[[GWItemCollectionController alloc] init] autorelease];
  own.items = @[ notes, plain ];
  GWColumnLayout *pane =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  pane.collection = own;
  pane.rootPath = root;
  pane.folderPath = root;
  [GWStubPreviewRequests() removeAllObjects];
  GWStubSelectedItems = [@[ plain ] retain];
  [pane reloadItems];
  PASS([GWStubPreviewRequests() count] == 0 && [PreviewViews(pane) count] == 0,
       "a file with no content picture asks for none and shows its large icon");
  NSArray *facts = [pane previewLines];
  NSString *made = [@"Created: " stringByAppendingString:GWDateText(plain.creationDate, NO)];
  PASS([facts count] == 5 && [[facts objectAtIndex:0] isEqual:@"Name: plain.txt"] &&
           [[facts objectAtIndex:1] hasPrefix:@"Kind: "] &&
           [[facts objectAtIndex:2]
               isEqual:[@"Size: " stringByAppendingString:GWSizeText(plain.spaceTaken)]] &&
           [[facts objectAtIndex:3] isEqual:made] &&
           [[facts objectAtIndex:4] hasPrefix:@"Modified: "],
       "S-VIEW-214 the preview column names each fact: Name with the extension, Kind, Size, "
       "Created, Modified (%s)",
       [[facts description] UTF8String]);
  NSString *datedPath = [root stringByAppendingPathComponent:@"dated.bin"];
  [[NSMutableData dataWithLength:5] writeToFile:datedPath atomically:NO];
  NSDate *then = [NSDate dateWithTimeIntervalSince1970:1741064767];
  [files setAttributes:@{ NSFileModificationDate : then } ofItemAtPath:datedPath error:NULL];
  GWStubSelectedItems = [@[ [GWItem itemAtPath:datedPath] ] retain];
  [pane reloadItems];
  facts = [pane previewLines];
  PASS([facts count] == 5 &&
           [[facts objectAtIndex:4]
               isEqual:[@"Modified: " stringByAppendingString:GWDateText(then, NO)]] &&
           [[facts objectAtIndex:4] rangeOfString:@"25"].location != NSNotFound,
       "S-VIEW-214 the dates are absolute, the short date and time (%s)",
       [[facts description] UTF8String]);
  facts = nil;
  GWStubSelectedItems = [@[ plain ] retain];
  [pane reloadItems];
  facts = [pane previewLines];
  PASS([[facts objectAtIndex:3] rangeOfString:@"Today"].location == NSNotFound &&
           [[facts objectAtIndex:4] rangeOfString:@"Today"].location == NSNotFound,
       "S-VIEW-214 a file changed today reads its date, not Today (%s)",
       [[facts description] UTF8String]);
  GWStubSelectedItems = [@[ notes ] retain];
  [pane reloadItems];
  NSArray *asked = [GWStubPreviewRequests() lastObject];
  PASS([PreviewViews(pane) count] == 1 && [[asked objectAtIndex:0] isEqual:notesPath] &&
           [[asked objectAtIndex:2] integerValue] == GWPreviewStyleCompact,
       "a text file gets the compact preview from the provider in its column");
  PASS(NSEqualRects([[PreviewViews(pane) lastObject] frame], NSMakeRect(205, 8, 204, 189)),
       "built for the picture area of the last column");
  pane.columnWidth = 300;
  PASS([PreviewViews(pane) count] == 1 && NSWidth([[PreviewViews(pane) lastObject] frame]) == 299 &&
           [GWStubPreviewRequests() count] == 2,
       "a new column width asks for a new view instead of resizing the old one");
  GWStubSelectedItems = [@[] retain];
  [pane reloadItems];
  PASS([PreviewViews(pane) count] == 0, "no selection leaves no preview view behind");
  GWStubSelectedItems = nil;
  END_SET("S-LOOK-202 the preview column shows the content picture of a text, the icon otherwise")

  START_SET("S-EXT-026 the list and column views draw an extension's badges over each icon")
  list = ListOf(@[ plain ]);
  [list reloadItems];
  [GWStubBadgeDraws() removeAllObjects];
  DrawOnce(list);
  PASS([GWStubBadgeDraws() count] == 1 &&
           [[[GWStubBadgeDraws() lastObject] objectAtIndex:0] isEqual:plain.path],
       "a list row asks for the badges of its file");
  NSRect listIcon = [[[GWStubBadgeDraws() lastObject] objectAtIndex:1] rectValue];
  PASS(NSWidth(listIcon) == 16, "over the row's own icon");
  GWItemCollectionController *badged = [[[GWItemCollectionController alloc] init] autorelease];
  badged.items = @[ plain ];
  GWColumnLayout *strip =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  strip.collection = badged;
  strip.rootPath = root;
  strip.folderPath = root;
  [strip reloadItems];
  [GWStubBadgeDraws() removeAllObjects];
  DrawOnce(strip);
  PASS([GWStubBadgeDraws() count] == 1 &&
           [[[GWStubBadgeDraws() lastObject] objectAtIndex:0] isEqual:plain.path],
       "a column row asks for the badges of its file");
  strip.showsIcons = NO;
  [GWStubBadgeDraws() removeAllObjects];
  DrawOnce(strip);
  PASS([GWStubBadgeDraws() count] == 0, "and none when the column view shows no icons");
  [list setNeedsDisplay:NO];
  [strip setNeedsDisplay:NO];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWExtensionBadgesDidChangeNotification
                                                      object:nil];
  PASS([list needsDisplay] && [strip needsDisplay],
       "both are drawn again when an extension says its badges changed (S-EXT-027)");
  END_SET("S-EXT-026 the list and column views draw an extension's badges over each icon")

  START_SET("S-CORE-067 Left and Right in a list open, close and move between rows")
  NSString *sub = [root stringByAppendingPathComponent:@"sub"];
  [files createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:1] writeToFile:[sub stringByAppendingPathComponent:@"inner.txt"]
                                     atomically:NO];
  GWItem *folder = [GWItem itemAtPath:sub];
  list = ListOf(@[ folder, plain ]);
  [list reloadItems];
  PASS([list disclosureTargetForKey:GWDirectionRight onItem:plain plain:YES] == nil,
       "Right on a file does nothing");
  PASS([list disclosureTargetForKey:GWDirectionRight onItem:folder plain:YES] == nil &&
           [[list displayedItems] count] == 3,
       "Right on a closed folder opens it and keeps the selection on it");
  NSArray *shownRows = [list displayedItems];
  folder = [shownRows objectAtIndex:[[shownRows valueForKey:@"name"] indexOfObject:@"sub"]];
  GWItem *inner =
      [shownRows objectAtIndex:[[shownRows valueForKey:@"name"] indexOfObject:@"inner.txt"]];
  PASS([[list disclosureTargetForKey:GWDirectionRight onItem:folder
                               plain:YES].path isEqual:inner.path],
       "Right on an open folder moves to its first row");
  PASS([list disclosureTargetForKey:GWDirectionRight onItem:folder plain:NO] == nil,
       "but with Shift or Option it leaves the selection on the folder");
  PASS([[list disclosureTargetForKey:GWDirectionLeft onItem:inner
                               plain:YES].path isEqual:folder.path],
       "Left on a row moves to its folder");
  PASS([list disclosureTargetForKey:GWDirectionLeft onItem:folder plain:YES] == nil &&
           [[list displayedItems] count] == 2,
       "Left on an open folder closes it");
  PASS([list disclosureTargetForKey:GWDirectionLeft onItem:plain plain:YES] == nil,
       "Left on a top level file does nothing");
  END_SET("S-CORE-067 Left and Right in a list open, close and move between rows")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
