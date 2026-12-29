/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view's own rules that need no pointer: the cell holds the plate
 * (S-VIEW-002), manual and automatic places (S-VIEW-004, S-VIEW-006), the
 * info line (S-VIEW-008), the preview switch (S-VIEW-009), a Clean Up
 * (S-VIEW-019), where a name is drawn (S-VIEW-023), how it is shortened
 * (S-VIEW-024), the plate measured once (S-VIEW-026), what Arrange Logically
 * leaves alone (S-VIEW-051) and the labels it sets (S-VIEW-065). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

#import "GWArrangeLogically.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"

@interface GWIconLayout (Testing)
- (id)plateFor:(GWItem *)item;
- (CGFloat)plateWidth;
- (NSString *)infoLineFor:(GWItem *)item;
@end

static NSString *MakeTempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlayout-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

static void RemoveFolder(NSString *path)
{
  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static void WriteFile(NSString *folder, NSString *name, NSUInteger bytes)
{
  [[NSMutableData dataWithLength:bytes] writeToFile:[folder stringByAppendingPathComponent:name]
                                         atomically:NO];
}

static void MakeFolder(NSString *folder, NSString *name)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[folder stringByAppendingPathComponent:name]
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
}

static GWItem *ItemNamed(NSString *folder, NSString *name)
{
  return [GWItem itemAtPath:[folder stringByAppendingPathComponent:name]];
}

/* The lines a plate shows name in, measured by the layout. */
static NSArray *LinesOf(GWIconLayout *layout, NSString *folder, NSString *name)
{
  WriteFile(folder, name, 1);
  GWItem *item = ItemNamed(folder, name);
  NSArray *lines = [[layout plateFor:item] valueForKey:@"_lines"];
  RemoveFolder([folder stringByAppendingPathComponent:name]);
  return lines;
}

static GWIconLayout *LayoutOf(NSArray *items)
{
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  return layout;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  MakeFolder(root, @"dir");
  MakeFolder(root, @"dir/a");
  MakeFolder(root, @"dir/b");
  WriteFile(root, @"file.txt", 4);
  WriteFile(root, @"photo.png", 4);
  GWItem *dir = ItemNamed(root, @"dir");
  GWItem *file = ItemNamed(root, @"file.txt");
  GWItem *photo = ItemNamed(root, @"photo.png");
  /* Shared by the sets below, which are scopes of their own. */
  GWIconLayout *layout = nil;
  GWLogicalArrangement *arrangement = nil;

  START_SET("S-VIEW-002 the cell holds the plate and the info line at every text size")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  BOOL clear = YES;
  for (CGFloat size = 10; size <= 16; size += 1) {
    /* A name long enough for two lines, so the plate is as tall as it gets. */
    NSString *longName = @"a-rather-long-name-that-needs-two-lines-to-be-shown";
    WriteFile(root, longName, 1);
    GWItem *tall = ItemNamed(root, longName);
    GWIconLayout *layout = LayoutOf(@[ tall, tall ]);
    layout.textSize = size;
    layout.showItemInfo = YES;
    /* One column, so the second item is the one in the row below. */
    [layout tileForVisibleSize:NSMakeSize(60, 400)];
    GWIconGrid *grid = layout.grid;
    NSPoint below = [grid placeOfCell:1];
    NSPoint above = [grid placeOfCell:0];
    NSRect plate = NSMakeRect(above.x - 50, above.y + layout.iconSize / 2, 100,
                              ceil(size * 1.25) * 3);
    NSRect nextIcon = NSMakeRect(below.x - layout.iconSize / 2, below.y - layout.iconSize / 2,
                                 layout.iconSize, layout.iconSize);
    if (NSMaxY(plate) > NSMinY(nextIcon) + 0.01) {
      clear = NO;
    }
    RemoveFolder([root stringByAppendingPathComponent:longName]);
  }
  PASS(clear, "a name of two lines and the info line stay above the icon of the next row");
  END_SET("S-VIEW-002 the cell holds the plate and the info line at every text size")

  START_SET("S-VIEW-004 S-VIEW-006 manual places stay, automatic ones reflow")
  NSArray *three = @[ file, photo, dir ];
  layout = LayoutOf(three);
  layout.storedPlaces = @{@"file.txt" : [NSValue valueWithPoint:NSMakePoint(300, 200)]};
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  NSDictionary *wide = [layout shownPlaces];
  [layout tileForVisibleSize:NSMakeSize(60, 600)];
  NSDictionary *narrow = [layout shownPlaces];
  PASS_EQUAL([wide objectForKey:@"file.txt"], [NSValue valueWithPoint:NSMakePoint(300, 200)],
             "a placed icon is where the user put it");
  PASS_EQUAL([narrow objectForKey:@"file.txt"], [wide objectForKey:@"file.txt"],
             "and a resize does not move it");
  PASS(![[wide objectForKey:@"dir"] isEqual:[narrow objectForKey:@"dir"]],
       "an icon without a place reflows when the area is resized");
  NSPoint a = [[narrow objectForKey:@"photo.png"] pointValue];
  NSPoint b = [[narrow objectForKey:@"dir"] pointValue];
  PASS(a.x == b.x && b.y > a.y, "a narrow area puts the automatic icons in one column");
  END_SET("S-VIEW-004 S-VIEW-006 manual places stay, automatic ones reflow")

  START_SET("S-VIEW-008 the info line is off by default and a folder counts its items")
  layout = LayoutOf(@[ dir, file ]);
  PASS(!layout.showItemInfo, "it is off by default");
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  CGFloat heightOff = NSHeight([layout rectOfPart:GWItemPartLabel forItem:dir]);
  CGFloat cellOff = layout.grid.cellHeight;
  layout.showItemInfo = YES;
  [layout reloadItems];
  CGFloat heightOn = NSHeight([layout rectOfPart:GWItemPartLabel forItem:dir]);
  PASS(heightOn > heightOff, "a folder's plate gets one line more");
  PASS(NSHeight([layout rectOfPart:GWItemPartLabel forItem:file]) == heightOff,
       "a plain file's plate does not");
  PASS(layout.grid.cellHeight >= cellOff, "the cell does not shrink when the line is on");
  layout.showItemInfo = NO;
  [layout reloadItems];
  PASS(NSHeight([layout rectOfPart:GWItemPartLabel forItem:dir]) == heightOff &&
           layout.grid.cellHeight == cellOff,
       "S-VIEW-008 turning it off returns the plate and the cell to the old height");
  END_SET("S-VIEW-008 the info line is off by default and a folder counts its items")

  START_SET("S-VIEW-008 a picture's info line is its pixel size")
  /* Only the head of a PNG: signature, IHDR length and name, then 1920 by 1080. */
  const unsigned char head[24] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13,
                                  'I',  'H', 'D', 'R', 0,    0,    0x07, 0x80, 0, 0, 0x04, 0x38};
  [[NSData dataWithBytes:head length:sizeof(head)]
      writeToFile:[root stringByAppendingPathComponent:@"shot.png"]
       atomically:NO];
  GWItem *shot = ItemNamed(root, @"shot.png");
  layout = LayoutOf(@[ shot, file ]);
  layout.showItemInfo = YES;
  NSString *expected = [NSString
      stringWithFormat:@"%@ \u00D7 %@",
                       [NSNumberFormatter localizedStringFromNumber:@1920
                                                        numberStyle:NSNumberFormatterDecimalStyle],
                       [NSNumberFormatter localizedStringFromNumber:@1080
                                                        numberStyle:NSNumberFormatterDecimalStyle]];
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  PASS([layout infoLineFor:shot] == nil, "the head of the file is not read while laying out");
  /* The line is read on a worker thread and comes back through the run loop (S-VIEW-424). */
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([layout infoLineFor:shot] == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS_EQUAL([layout infoLineFor:shot], expected,
             "a PNG shows width, a multiplication sign and height, grouped by the locale");
  PASS([layout infoLineFor:file] == nil, "another file shows nothing");
  END_SET("S-VIEW-008 a picture's info line is its pixel size")

  START_SET("S-VIEW-009 with the preview off no thumbnail is asked for")
  GWStubThumbnailRequests = 0;
  (void)GWIconForItemShowingPreview(photo, 48, YES);
  PASS(GWStubThumbnailRequests == 1, "with the preview on an image's own thumbnail is asked for");
  GWStubThumbnailRequests = 0;
  (void)GWIconForItemShowingPreview(photo, 48, NO);
  PASS(GWStubThumbnailRequests == 0, "with it off the content picture is never asked for");
  PASS(LayoutOf(@[]).showsIconPreview, "S-VIEW-009 the preview is on by default");
  END_SET("S-VIEW-009 with the preview off no thumbnail is asked for")

  START_SET("S-VIEW-019 Clean Up puts the icons on the grid in the order given")
  layout = LayoutOf(@[ photo, dir, file ]);
  [layout tileForVisibleSize:NSMakeSize(1000, 600)];
  [layout placeOnGridInOrder:@[ dir, file, photo ]];
  NSDictionary *placed = [layout shownPlaces];
  PASS_EQUAL([placed objectForKey:@"dir"], [NSValue valueWithPoint:[layout.grid placeOfCell:0]],
             "the first of the order takes the first cell");
  PASS_EQUAL([placed objectForKey:@"file.txt"],
             [NSValue valueWithPoint:[layout.grid placeOfCell:1]], "the next the next");
  PASS_EQUAL([placed objectForKey:@"photo.png"],
             [NSValue valueWithPoint:[layout.grid placeOfCell:2]], "and so on");
  PASS_EQUAL([layout.storedPlaces objectForKey:@"photo.png"], [placed objectForKey:@"photo.png"],
             "the places are kept as stored places, so the icons are manually placed");
  PASS(!layout.arranged, "a Clean Up does not turn an arrangement on");
  END_SET("S-VIEW-019 Clean Up puts the icons on the grid in the order given")

  START_SET("S-VIEW-023 a name is drawn centred below the icon or to its right")
  layout = LayoutOf(@[ file ]);
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  NSRect icon = [layout rectOfPart:GWItemPartIcon forItem:file];
  NSRect label = [layout rectOfPart:GWItemPartLabel forItem:file];
  PASS(NSMinY(label) >= NSMaxY(icon) && fabs(NSMidX(label) - NSMidX(icon)) < 1,
       "below the icon the plate is centred under it");
  layout.labelOnRight = YES;
  [layout reloadItems];
  icon = [layout rectOfPart:GWItemPartIcon forItem:file];
  label = [layout rectOfPart:GWItemPartLabel forItem:file];
  PASS(NSMinX(label) >= NSMaxX(icon) && fabs(NSMidY(label) - NSMidY(icon)) < 1,
       "on the right it starts after the icon, centred on its height");
  END_SET("S-VIEW-023 a name is drawn centred below the icon or to its right")

  START_SET("S-VIEW-024 titles are shortened to two lines")
  NSDictionary *attributes = @{NSFontAttributeName : [NSFont systemFontOfSize:12]};
  layout = LayoutOf(@[]);
  CGFloat room = [layout plateWidth];
  /* The longest run of A that, with a hyphen, fits the plate. */
  NSMutableString *stem = [NSMutableString string];
  while ([[stem stringByAppendingString:@"A-"] sizeWithAttributes:attributes].width <= room) {
    [stem appendString:@"A"];
  }
  [stem deleteCharactersInRange:NSMakeRange([stem length] - 1, 1)];
  NSString *name = [stem stringByAppendingString:@"-WWW"];
  NSArray *lines = LinesOf(layout, root, name);
  PASS_EQUAL(lines, (@[ [stem stringByAppendingString:@"-"], @"WWW" ]),
             "the break is after the last hyphen that keeps the first line within the width");
  name = [stem stringByAppendingString:@"_WWW"];
  PASS_EQUAL([LinesOf(layout, root, name) objectAtIndex:0], [stem stringByAppendingString:@"_"],
             "an underscore breaks as well");
  name = [stem stringByAppendingString:@" WWW"];
  PASS_EQUAL([LinesOf(layout, root, name) objectAtIndex:0], [stem stringByAppendingString:@" "],
             "and a space");
  /* Long enough to need two lines at any plate width. */
  NSString *alphabet = @"abcdefghijklmnopqrstuvwxyz";
  name = [[alphabet stringByAppendingString:alphabet] stringByAppendingString:alphabet];
  lines = LinesOf(layout, root, name);
  NSString *firstLine = [lines objectAtIndex:0];
  PASS([firstLine length] >= 1 && [name hasPrefix:firstLine] &&
           [firstLine sizeWithAttributes:attributes].width <= room &&
           [[name substringToIndex:[firstLine length] + 1] sizeWithAttributes:attributes].width >
               room,
       "with no break character the first line takes as many characters as fit");
  PASS([lines count] == 2 &&
           [[[lines objectAtIndex:1] substringToIndex:1]
               isEqualToString:[name substringWithRange:NSMakeRange([firstLine length], 1)]],
       "and the second line continues where the first ended");
  NSString *ellipsis = [NSString stringWithFormat:@"%C", (unichar)0x2026];
  name = [NSString
      stringWithFormat:@"%@ %@ %@ %@ %@", alphabet, alphabet, alphabet, alphabet, alphabet];
  lines = LinesOf(layout, root, name);
  NSArray *halves = [[lines lastObject] componentsSeparatedByString:ellipsis];
  NSInteger uneven = (NSInteger)[[halves firstObject] length] - [[halves lastObject] length];
  PASS([lines count] == 2 && [halves count] == 2 && [name hasSuffix:[halves lastObject]] &&
           uneven >= -1 && uneven <= 1 &&
           [[lines lastObject] sizeWithAttributes:attributes].width <= room &&
           [[lines lastObject] sizeWithAttributes:attributes].width > room - 20,
       "a second line too long loses its middle to an ellipsis, keeps the end and fills the line");
  /* Sweeps the plate width, so some width cuts the second line right after a space. */
  BOOL spaceBeforeEllipsis = NO;
  BOOL tooMany = NO;
  BOOL stuck = NO;
  for (CGFloat spacing = 60; spacing < 160; spacing += 1) {
    layout.gridSpacing = spacing;
    layout.iconSize = 16;
    [layout reloadItems];
    lines = LinesOf(layout, root, @"aaaa bb cc dd ee ff gg hh ii jj kk ll mm nn oo pp");
    if ([[lines lastObject] rangeOfString:[@" " stringByAppendingString:ellipsis]].location !=
        NSNotFound) {
      spaceBeforeEllipsis = YES;
    }
    if ([lines count] > 2) {
      tooMany = YES;
    }
    if ([[lines objectAtIndex:0] length] == 0) {
      stuck = YES;
    }
  }
  PASS(!spaceBeforeEllipsis, "with no space before the ellipsis, at any width");
  PASS(!tooMany && !stuck, "never more than two lines, and the first always advances");
  END_SET("S-VIEW-024 titles are shortened to two lines")

  START_SET("S-PREF-104 with long names on one line a name loses its middle, at once")
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary *attributes = @{ NSFontAttributeName : [NSFont systemFontOfSize:12] };
  NSString *alphabet = @"abcdefghijklmnopqrstuvwxyz";
  NSString *ellipsis = [NSString stringWithFormat:@"%C", (unichar)0x2026];
  NSString *name = [NSString
      stringWithFormat:@"%@ %@ %@ %@ %@", alphabet, alphabet, alphabet, alphabet, alphabet];
  [defaults setBool:NO forKey:@"FSNWrapsIconLabels"];
  layout = LayoutOf(@[ file ]);
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  CGFloat room = [layout plateWidth];
  NSArray *lines = LinesOf(layout, root, name);
  NSArray *halves = [[lines lastObject] componentsSeparatedByString:ellipsis];
  PASS([lines count] == 1 && [halves count] == 2 && [name hasPrefix:[halves firstObject]] &&
           [name hasSuffix:[halves lastObject]] &&
           [[lines lastObject] sizeWithAttributes:attributes].width <= room,
       "a name too long for a line keeps its start and end around an ellipsis, on one line");
  CGFloat oneLine = layout.grid.cellHeight;
  /* As the Preferences window writes it. */
  [defaults setBool:YES forKey:@"FSNWrapsIconLabels"];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSettingsDidChangeNotification
                                                      object:nil
                                                    userInfo:@{
                                                      GWSettingsGroupKey : @"Icons",
                                                      GWSettingsKeyKey : @"FSNWrapsIconLabels"
                                                    }];
  PASS([LinesOf(layout, root, name) count] == 2 && layout.grid.cellHeight > oneLine,
       "switched back on, a shown view breaks it onto two lines again and its rows grow");
  [defaults removeObjectForKey:@"FSNWrapsIconLabels"];
  END_SET("S-PREF-104 with long names on one line a name loses its middle, at once")

  START_SET("S-VIEW-026 a title is measured once")
  layout = LayoutOf(@[ file ]);
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  id first = [layout plateFor:file];
  PASS([layout plateFor:file] == first, "asking again gives the plate measured before");
  layout.textSize = 15;
  PASS([layout plateFor:file] != first, "and a new text size measures again");
  END_SET("S-VIEW-026 a title is measured once")

  START_SET("S-VIEW-051 Arrange Logically leaves a small or empty view alone")
  layout = LayoutOf(@[]);
  PASS(GWLogicalArrangementOfLayout(layout, root, NSMakeSize(400, 400), 400) == nil,
       "a view showing no items does nothing");
  layout = LayoutOf(@[ file, dir ]);
  PASS(GWLogicalArrangementOfLayout(layout, root, NSMakeSize(79, 400), 79) == nil,
       "a view narrower than 80 points does nothing");
  PASS(GWLogicalArrangementOfLayout(layout, root, NSMakeSize(400, 79), 400) == nil,
       "a view lower than 80 points does nothing");
  arrangement = GWLogicalArrangementOfLayout(layout, root, NSMakeSize(400, 400), 400);
  PASS(arrangement != nil && [arrangement.places count] == 2 &&
           [arrangement.places objectForKey:@"file.txt"] != nil &&
           [arrangement.places objectForKey:@"dir"] != nil,
       "otherwise exactly the shown items are placed");
  END_SET("S-VIEW-051 Arrange Logically leaves a small or empty view alone")

  START_SET("S-VIEW-065 the entry point is labeled green and a GNUmakefile blue")
  WriteFile(root, @"README.md", 1);
  WriteFile(root, @"gnumakefile", 1);
  GWItem *readme = ItemNamed(root, @"README.md");
  GWItem *make = ItemNamed(root, @"gnumakefile");
  NSArray *shown = @[ readme, make, file ];
  layout = LayoutOf(shown);
  arrangement = GWLogicalArrangementOfLayout(layout, root, NSMakeSize(400, 400), 400);
  [GWStubLabelRequests() removeAllObjects];
  GWApplyLogicalLabels(arrangement, shown);
  NSArray *expected = @[ @[ @"README.md", @(GWLabelGreen) ], @[ @"gnumakefile", @(GWLabelBlue) ] ];
  PASS_EQUAL(GWStubLabelRequests(), expected, "only the entry point and the GNUmakefile are labeled");
  PASS(readme.label == GWLabelGreen && make.label == GWLabelBlue && file.label == GWLabelNone,
       "and drawn at once");
  END_SET("S-VIEW-065 the entry point is labeled green and a GNUmakefile blue")

  START_SET("S-CORE-027 S-VIEW-116 a view draws before decoration is read and is redrawn after")
  WriteFile(root, @"later.txt", 1);
  GWItem *later = ItemNamed(root, @"later.txt");
  layout = LayoutOf(@[ later ]);
  [layout reloadItems];
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];
  PASS(!later.decorationLoaded && [queue pendingCountForClient:layout] == 1,
       "showing the items only queues them");
  PASS(GWIconForItemInLayout(layout, later, 32, YES) != nil && !later.decorationLoaded,
       "drawing the item reads no decoration");
  PASS([queue pendingCountForClient:layout] == 1, "and the item is queued once");
  [queue drainUpTo:8];
  PASS(later.decorationLoaded, "the queue reads it");
  [queue cancelClient:layout];
  END_SET("S-CORE-027 S-VIEW-116 a view draws before decoration is read and is redrawn after")

  RemoveFolder(root);
  [pool release];
  return 0;
}
