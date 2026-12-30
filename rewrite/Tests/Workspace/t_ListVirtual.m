/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list is virtual (S-VIEW-128): a folder of any size is shown without
 * anything being made, read or measured per row.  Only the rows in the
 * viewport and a screen above and below it have their decoration asked
 * for and their texts kept, and those are let go when the rows leave.  A
 * change costs the rows it touches: a few comparisons to place an item,
 * and the paint of the rows that moved.  The tests count; none measures
 * time. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWItemCollectionController.h"
#import "GWListLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

/* Core's own: one pass over a folder, as its model makes it, and the count
 * of what items read off the disk (GWFolderListing.h, GWItemPrivate.h;
 * neither is a header of the framework). */
@interface GWFolderListing : NSObject
+ (NSArray *)itemsInFolder:(NSString *)path;
@end

typedef struct {
  unsigned long flags;
  unsigned long sidecars;
  unsigned long attributes;
  unsigned long headers;
  unsigned long classic;
  unsigned long folds;
} GWItemReadCounts;
extern GWItemReadCounts GWItemReads;

extern NSUInteger GWListRowComparisons;
extern NSUInteger GWListRecordsMade;
extern NSUInteger GWListRowsLookedAt;
extern NSUInteger GWListRowsDrawn;
extern BOOL GWListDrawsPlainText;

@interface GWListLayout (Testing)
- (CGFloat)rowHeight;
- (CGFloat)widthOf:(NSString *)name;
- (NSUInteger)recordCount;
- (CGFloat)plainWidthOf:(NSString *)text;
@end

/* A list that notes what it is asked to paint again. */
@interface WatchedList : GWListLayout
@property (nonatomic, retain) NSMutableArray *painted; /* NSValue rects */
@property (nonatomic) NSUInteger paintedWhole;
@end

@implementation WatchedList
- (void)setNeedsDisplayInRect:(NSRect)rect
{
  [self.painted addObject:[NSValue valueWithRect:rect]];
  [super setNeedsDisplayInRect:rect];
}

- (void)setNeedsDisplay:(BOOL)flag
{
  self.paintedWhole++;
  [super setNeedsDisplay:flag];
}

- (void)dealloc
{
  [_painted release];
  [super dealloc];
}
@end

static const NSUInteger Rows = 5000;
static const CGFloat ViewHeight = 380;

static unsigned long ReadsOnDisk(void)
{
  return GWItemReads.flags + GWItemReads.sidecars + GWItemReads.attributes + GWItemReads.headers +
         GWItemReads.classic;
}

/* The lowest top edge among the rects asked to be painted, and whether
 * each is a whole number of rows of the list. */
static CGFloat TopOfPainted(WatchedList *list, BOOL *rows)
{
  CGFloat top = CGFLOAT_MAX;
  *rows = YES;
  for (NSValue *value in list.painted) {
    NSRect rect = [value rectValue];
    top = MIN(top, NSMinY(rect));
    *rows =
        *rows && fmod(NSMinY(rect), [list rowHeight]) == 0 && NSHeight(rect) == [list rowHeight];
  }
  return top;
}

static void Draw(NSView *view)
{
  [view lockFocus];
  [view drawRect:[view visibleRect]];
  [view unlockFocus];
}

/* The stand-in collection knows no selection; this one is told its own. */
@interface PickedCollection : GWItemCollectionController
@property (nonatomic, retain) NSSet *picked;
@end

@implementation PickedCollection
- (BOOL)isSelected:(GWItem *)item
{
  return [_picked containsObject:item];
}

- (void)dealloc
{
  [_picked release];
  [super dealloc];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwvirtual-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  root = [root stringByResolvingSymlinksInPath];
  for (NSUInteger i = 0; i < Rows; i++) {
    NSString *name = [NSString stringWithFormat:@"file-%04lu.txt", (unsigned long)i];
    [files createFileAtPath:[root stringByAppendingPathComponent:name]
                   contents:[NSData dataWithBytes:"0123456789" length:i % 10]
                 attributes:nil];
  }
  /* As a folder's model hands them out: nothing read but the names. */
  NSArray *items = GWSortedItems([GWFolderListing itemsInFolder:root], GWSortByName, YES);
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];

  START_SET("S-VIEW-128 a folder is shown without a look at its rows")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  PASS([items count] == Rows, "the folder is listed");
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, ViewHeight + 17)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  NSScrollView *scroll =
      [[[NSScrollView alloc] initWithFrame:[[window contentView] bounds]] autorelease];
  [scroll setHasVerticalScroller:YES];
  [window setContentView:scroll];
  WatchedList *list =
      [[[WatchedList alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  list.painted = [NSMutableArray array];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  list.collection = collection;
  /* Wide enough for every size, so no size that is read moves the columns. */
  list.columns = @{@"size" : @{ @"width" : @140 }};
  [scroll setDocumentView:list];
  [window orderFront:nil];

  unsigned long reads = ReadsOnDisk();
  NSUInteger records = GWListRecordsMade;
  [list reloadItems];
  CGFloat rowHeight = [list rowHeight];
  NSUInteger screen = (NSUInteger)ceil(NSHeight([list visibleRect]) / rowHeight);
  PASS([[list displayedItems] count] == Rows && NSHeight([list frame]) == Rows * rowHeight,
       "every row has its place");
  PASS(ReadsOnDisk() == reads, "no file is examined to lay the rows out");
  PASS(GWListRecordsMade == records && [list recordCount] == 0, "and nothing is made per row");
  NSUInteger asked = [queue pendingCountForClient:list];
  NSLog(@"%lu rows on screen, decoration asked for %lu", (unsigned long)screen,
        (unsigned long)asked);
  PASS(asked >= screen && asked <= 2 * screen + 1,
       "decoration is asked for the rows on screen and one screen below, no others");

  Draw(list);
  PASS(ReadsOnDisk() == reads, "drawing rows whose decoration is not read examines no file");
  PASS(GWListRecordsMade - records <= screen + 1 && [list recordCount] <= screen + 1,
       "only the rows drawn keep their texts");
  records = GWListRecordsMade;
  Draw(list);
  PASS(GWListRecordsMade == records, "drawing them again makes nothing anew");

  /* The decoration arrives: each row is painted by itself. */
  [list.painted removeAllObjects];
  list.paintedWhole = 0;
  NSUInteger arrived = [queue drainUpTo:1000];
  BOOL wholeRows = NO;
  TopOfPainted(list, &wholeRows);
  PASS(arrived == asked && [queue pendingCountForClient:list] == 0, "the rows asked for are read");
  PASS(list.paintedWhole == 0 && [list.painted count] == arrived && wholeRows,
       "each row whose decoration arrived is painted again, alone");
  Draw(list);
  PASS(GWListRecordsMade - records == screen || GWListRecordsMade - records == screen + 1,
       "and its texts are made again, now with all cells");

  /* A step of the wheel draws the rows that come into view, not the rest. */
  [window display];
  GWListRowsDrawn = 0;
  [list scrollPoint:NSMakePoint(0, 3 * rowHeight)];
  [window displayIfNeeded];
  NSLog(@"%lu rows drawn for a scroll by three", (unsigned long)GWListRowsDrawn);
  /* The toolkit's clip view asks for twice the strip that came into view. */
  PASS(GWListRowsDrawn >= 3 && GWListRowsDrawn <= 7,
       "scrolling by three rows draws the rows that came into view, not the screen");
  [queue drainUpTo:1000];
  [list scrollPoint:NSMakePoint(0, 0)];
  [window display];

  /* Scrolled far away: other rows are asked for, the first ones let go. */
  NSUInteger far = 3000;
  [list scrollPoint:NSMakePoint(0, far * rowHeight)];
  asked = [queue pendingCountForClient:list];
  PASS(asked >= screen && asked <= 3 * screen + 2,
       "after a scroll the rows on screen and a screen each way are asked for");
  PASS([list recordCount] == 0, "the texts of the rows that left are let go");
  [list scrollPoint:NSMakePoint(0, (far + 1000) * rowHeight)];
  PASS([queue pendingCountForClient:list] <= 3 * screen + 2,
       "what was asked for rows that left unread is taken back");
  /* (S-CORE-134) The scroller's knob still held: the loop turns in the
   * tracking mode alone, and the rows that came into view are read and
   * painted all the same. */
  [window display];
  [list.painted removeAllObjects];
  for (NSUInteger turn = 0; turn < 400 && [queue pendingCountForClient:list] > 0; turn++) {
    [[NSRunLoop currentRunLoop] runMode:NSEventTrackingRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS([queue pendingCountForClient:list] == 0,
       "rows scrolled to are read while the mouse button is still down");
  PASS([list.painted count] >= screen, "and painted again with all their cells");
  [queue drainUpTo:1000];
  [list scrollPoint:NSMakePoint(0, 0)];
  [queue drainUpTo:1000];
  Draw(list);

  /* One file comes: the rows from its place down are painted, none above. */
  [list.painted removeAllObjects];
  list.paintedWhole = 0;
  NSString *added = [root stringByAppendingPathComponent:@"file-0004a.txt"];
  [files createFileAtPath:added contents:[NSData data] attributes:nil];
  NSMutableArray *more = [[items mutableCopy] autorelease];
  [more insertObject:[GWItem itemAtPath:added] atIndex:5];
  GWListRowComparisons = 0;
  collection.items = [[more copy] autorelease];
  [list reloadItems];
  CGFloat top = TopOfPainted(list, &wholeRows);
  PASS([[[list displayedItems] objectAtIndex:5] isEqual:[more objectAtIndex:5]] &&
           NSHeight([list frame]) == (Rows + 1) * rowHeight,
       "a new file has its row");
  PASS(list.paintedWhole == 0 && top == 5 * rowHeight && wholeRows &&
           [list.painted count] <= screen + 1,
       "the rows from the new one down are painted again, the rows above are not");
  NSLog(@"%lu comparisons to place one item among %lu", (unsigned long)GWListRowComparisons,
        (unsigned long)Rows);
  PASS(GWListRowComparisons <= 16, "its place is found by a binary search of the rows");

  /* A file below the viewport comes: nothing on screen is painted. */
  Draw(list);
  [list.painted removeAllObjects];
  NSString *below = [root stringByAppendingPathComponent:@"file-2500a.txt"];
  [files createFileAtPath:below contents:[NSData data] attributes:nil];
  [more insertObject:[GWItem itemAtPath:below] atIndex:2502];
  collection.items = [[more copy] autorelease];
  [window display];
  GWListRowsDrawn = 0;
  [list reloadItems];
  PASS(list.paintedWhole == 0 && [list.painted count] == 0,
       "a file that comes below the rows on screen paints none of them");
  /* The list grew by a row; the toolkit must not take that for a reason to draw it all. */
  [window displayIfNeeded];
  PASS(GWListRowsDrawn == 0, "and none is drawn when the window shows what changed");

  /* An item that looks different is painted by itself. */
  GWItem *labeled = [more objectAtIndex:3];
  labeled.label = GWLabelRed;
  [list refreshSelection];
  top = TopOfPainted(list, &wholeRows);
  PASS(list.paintedWhole == 0 && [list.painted count] == 1 && top == 3 * rowHeight && wholeRows,
       "a label set on one item paints its row alone");
  Draw(list);

  /* A file that changed is another object for the same file. */
  [list.painted removeAllObjects];
  [more replaceObjectAtIndex:7 withObject:[GWItem itemAtPath:[[more objectAtIndex:7] path]]];
  collection.items = [[more copy] autorelease];
  [list reloadItems];
  top = TopOfPainted(list, &wholeRows);
  PASS(list.paintedWhole == 0 && [list.painted count] == 1 && top == 7 * rowHeight,
       "a file that changed paints its row alone");
  Draw(list);

  /* A file goes. */
  [list.painted removeAllObjects];
  [more removeObjectAtIndex:2];
  collection.items = [[more copy] autorelease];
  [list reloadItems];
  top = TopOfPainted(list, &wholeRows);
  PASS(list.paintedWhole == 0 && top == 2 * rowHeight && wholeRows,
       "a file that went paints the rows from its place down");
  PASS([[list displayedItems] isEqualToArray:GWSortedItems(more, GWSortByName, YES)],
       "the rows are those a sort of all items gives");
  Draw(list);

  /* Another column width is another picture of every row. */
  list.columns = @{@"name" : @{ @"width" : @300 }, @"size" : @{ @"width" : @140 }};
  [list reloadItems];
  PASS(list.paintedWhole > 0 && [list recordCount] == 0,
       "a column of another width paints all rows anew and keeps no text made for the old one");
  [window orderOut:nil];
  [window setContentView:nil];
  [window release];
  END_SET("S-VIEW-128 a folder is shown without a look at its rows")

  START_SET("S-VIEW-128 the rows keep their order through changes")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  list.collection = collection;
  /* Sorted by size, largest first: not the folder's order. */
  list.sortColumn = @"size";
  collection.items = items;
  [list reloadItems];
  PASS([[list displayedItems] isEqualToArray:GWSortedItems(items, GWSortBySize, YES)],
       "the rows are sorted by the list's column");
  NSMutableArray *changed = [[items mutableCopy] autorelease];
  [changed removeObjectsInRange:NSMakeRange(100, 30)];
  NSString *big = [root stringByAppendingPathComponent:@"big.bin"];
  [[NSMutableData dataWithLength:5000] writeToFile:big atomically:NO];
  [changed addObject:[GWItem itemAtPath:big]];
  [changed replaceObjectAtIndex:9 withObject:[GWItem itemAtPath:[[changed objectAtIndex:9] path]]];
  GWListRowComparisons = 0;
  collection.items = changed;
  [list reloadItems];
  PASS([[list displayedItems] isEqualToArray:GWSortedItems(changed, GWSortBySize, YES)],
       "items that came, went and changed leave the rows as a sort of all gives them");
  PASS(GWListRowComparisons > 0 && GWListRowComparisons <= 2 * 16,
       "by placing the two new objects, not by sorting all rows");
  [list sortByColumn:@"size"];
  PASS([[list displayedItems] isEqualToArray:GWSortedItems(changed, GWSortBySize, NO)],
       "the other direction sorts them anew");

  /* Hit testing is arithmetic. */
  CGFloat rowHeight = [list rowHeight];
  NSArray *rows = [list displayedItems];
  NSArray *band = [list itemsInRect:NSMakeRect(10, 2.5 * rowHeight, 50, 3 * rowHeight)];
  PASS_EQUAL(band, [rows subarrayWithRange:NSMakeRange(2, 4)],
             "a band selects the rows it crosses, the ones it only cuts too");
  PASS([[list itemsInRect:NSMakeRect(10, 2 * rowHeight, 50, rowHeight)] count] == 1 &&
           [[list itemsInRect:NSMakeRect(10, 2 * rowHeight, 0, rowHeight)] count] == 0 &&
           [[list itemsInRect:NSMakeRect(-50, 0, 20, 100)] count] == 0 &&
           [[list itemsInRect:NSMakeRect(10, [rows count] * rowHeight + 5, 50, 100)] count] == 0,
       "a band that only touches a row, is empty or lies beside or below the rows selects none");
  GWItem *deep = [rows objectAtIndex:4000];
  PASS(NSMinY([list rectOfPart:GWItemPartWhole forItem:deep]) == 4000 * rowHeight &&
           [list itemInDirection:GWDirectionDown from:deep] == [rows objectAtIndex:4001] &&
           [list itemInDirection:GWDirectionUp from:deep] == [rows objectAtIndex:3999] &&
           [list itemAtPoint:NSMakePoint(5, 4000 * rowHeight + 1)] == deep,
       "a row is found from its item and an item from its row");
  GWItem *again = [GWItem itemAtPath:deep.path];
  PASS(NSEqualRects([list rectOfPart:GWItemPartWhole forItem:again],
                    [list rectOfPart:GWItemPartWhole forItem:deep]) &&
           NSIsEmptyRect([list rectOfPart:GWItemPartWhole forItem:[GWItem itemAtPath:root]]),
       "also from another object for the same file, and not for a file the list does not show");
  END_SET("S-VIEW-128 the rows keep their order through changes")

  START_SET("S-VIEW-128 plain text drawn the short way looks as the toolkit draws it")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *folder = [root stringByAppendingPathComponent:@"looks"];
  [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  NSArray *names = @[
    @"a", @"Read Me.txt", @"WAVE_FORM-0123456789.tar.gz", @"fi fl ffi AV To Wa.rtf",
    @"exactly sixteen!", @"seventeen letters", @"a name of thirty-three characters",
    @"spaces   in   a   row   of   words.txt",
    @"(brackets) [and] {braces} ~ ! @ # $ % ^ & + = ; ' ,.png",
    @"a very long name that does not fit the name column however wide it may be made here.txt",
    @"averylongnamewithoutanyspacethatdoesnotfitthenamecolumnhoweverwideitmaybemadehere.txt",
    @"Gr\u00fc\u00dfe aus K\u00f6ln.txt", @"\u65e5\u672c\u8a9e.txt", @"folder", @"Tool.app"
  ];
  NSUInteger bytes = 0;
  for (NSString *name in names) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    if ([[name pathExtension] length] == 0 || [name hasSuffix:@".app"]) {
      [files createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    else {
      [[NSMutableData dataWithLength:bytes] writeToFile:path atomically:NO];
      bytes = bytes * 11 + 1;
    }
  }
  NSArray *shown = GWSortedItems([GWFolderListing itemsInFolder:folder], GWSortByName, YES);
  PASS([shown count] == [names count], "the names are listed");
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 640)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  BOOL same = YES, plain = YES, widths = YES;
  for (CGFloat textSize = 10; textSize <= 16; textSize++) {
    for (NSUInteger pass = 0; pass < 2; pass++) {
      NSBitmapImageRep *pictures[2] = { nil, nil };
      for (NSUInteger way = 0; way < 2; way++) {
        GWListDrawsPlainText = way == 0;
        GWListLayout *list =
            [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 900, 640)] autorelease];
        PickedCollection *collection = [[[PickedCollection alloc] init] autorelease];
        collection.items = shown;
        /* Every look a row has: plain, selected, dimmed, and both. */
        collection.picked = [NSSet setWithObjects:[shown objectAtIndex:2], [shown objectAtIndex:3],
                                                  [shown objectAtIndex:6], nil];
        [(GWItem *)[shown objectAtIndex:1] setCut:YES];
        [(GWItem *)[shown objectAtIndex:3] setCut:YES];
        list.collection = collection;
        list.textSize = textSize;
        list.iconSize = pass == 0 ? 16 : 32;
        /* The second pass: narrow cells that cut their texts, and every column. */
        list.columns = pass == 0 ? @{} : @{
          @"name" : @{ @"width" : @120 },
          @"dateModified" : @{ @"width" : @70 },
          @"dateCreated" : @{ @"visible" : @YES, @"width" : @95 },
          @"size" : @{ @"width" : @40 },
          @"kind" : @{ @"width" : @60 },
          @"label" : @{ @"visible" : @YES },
          @"version" : @{ @"visible" : @YES },
          @"comments" : @{ @"visible" : @YES }
        };
        [[window contentView] addSubview:list];
        [list reloadItems];
        [[GWDecorationQueue sharedQueue] drainUpTo:1000];
        [list lockFocus];
        [list drawRect:[list bounds]];
        pictures[way] =
            [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[list bounds]] autorelease];
        [list unlockFocus];
        if (way == 0) {
          plain = plain && [list plainWidthOf:@"Read Me.txt"] > 0;
          NSDictionary *face = @{ NSFontAttributeName : [NSFont systemFontOfSize:textSize] };
          for (NSString *name in names) {
            CGFloat fast = [list plainWidthOf:name];
            if (fast >= 0 && fast != [name sizeWithAttributes:face].width) {
              NSLog(@"size %g: '%@' is %.17g wide the short way, %.17g the toolkit's", textSize,
                    name, fast, [name sizeWithAttributes:face].width);
              widths = NO;
            }
          }
        }
        [list removeFromSuperview];
      }
      BOOL equal = [pictures[0] pixelsWide] == [pictures[1] pixelsWide] &&
                   [pictures[0] pixelsHigh] == [pictures[1] pixelsHigh] &&
                   [pictures[0] bytesPerRow] == [pictures[1] bytesPerRow] &&
                   memcmp([pictures[0] bitmapData], [pictures[1] bitmapData],
                          [pictures[0] bytesPerRow] * [pictures[0] pixelsHigh]) == 0;
      if (!equal) {
        /* Where they differ first tells a letter moved from a letter missing. */
        NSUInteger size = [pictures[0] bytesPerRow] * [pictures[0] pixelsHigh], at = 0, count = 0;
        if ([pictures[1] bytesPerRow] * [pictures[1] pixelsHigh] == size) {
          const unsigned char *one = [pictures[0] bitmapData], *other = [pictures[1] bitmapData];
          for (NSUInteger i = size; i-- > 0;) {
            if (one[i] != other[i]) {
              at = i;
              count++;
            }
          }
        }
        NSLog(@"text size %g, pass %lu: the pictures differ in %lu bytes, first in row %lu at "
              @"byte %lu",
              textSize, (unsigned long)pass, (unsigned long)count,
              (unsigned long)(at / [pictures[0] bytesPerRow]),
              (unsigned long)(at % [pictures[0] bytesPerRow]));
      }
      same = same && equal;
    }
  }
  GWListDrawsPlainText = YES;
  PASS(plain, "plain text is measured from the advances of its characters");
  PASS(widths, "and is as wide as the toolkit's layout makes it");
  PASS(same, "a list drawn the short way is the list the toolkit's string drawing gives, pixel "
             "for pixel, at every text size, with cells that fit and cells that cut their text");
  [window release];
  END_SET("S-VIEW-128 plain text drawn the short way looks as the toolkit draws it")

  START_SET("S-VIEW-128 the row of an item that is another object costs no walk of the rows")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  list.collection = collection;
  collection.items = items;
  [list reloadItems];
  GWItem *row = [items objectAtIndex:Rows - 7];
  GWItem *same = [GWItem itemAtPath:row.path];
  GWItem *gone =
      [[[GWItem alloc] initWithFolder:root
                                 name:@"gone.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithName:@"gone.txt"]] autorelease];
  GWListRowsLookedAt = 0;
  BOOL right = YES;
  for (int i = 0; i < 200; i++) {
    right = right && [list rowOfItem:same] == Rows - 7 && [list rowOfItem:gone] == NSNotFound &&
            [list rowOfItem:row] == Rows - 7;
  }
  PASS(right, "another object for a shown file finds its row, an item not shown finds none");
  PASS(GWListRowsLookedAt <= Rows + 400,
       "asked two hundred times, the rows are gone through once (%lu looked at)",
       (unsigned long)GWListRowsLookedAt);
  END_SET("S-VIEW-128 the row of an item that is another object costs no walk of the rows")

  START_SET("S-CORE-141 the rows are the model's items where the model says their order")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  [[GWSettings sharedSettings] setDefaultSortKey:GWSortByName];
  /* Slow enough that the first screen is seen before the rest. */
  [GWFolderModel setListingWait:0 firstScreenPause:0.5];
  GWFolderModel *model = [GWFolderModel modelShownForPath:root];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while ([model.items count] == 0 && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  NSArray *first = [[model.items retain] autorelease];
  PASS(model.partial && [first count] > 0 && [first count] < Rows,
       "(the first screen of the folder is there before the rest)");
  GWListLayout *list =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  list.collection = collection;
  GWListRowComparisons = 0;
  collection.items = first;
  [list reloadItems];
  PASS([list displayedItems] == first && GWListRowComparisons == 0,
       "a list by name shows it as it comes, with no item compared");
  GWListLayout *bySize =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  GWItemCollectionController *other = [[[GWItemCollectionController alloc] init] autorelease];
  bySize.collection = other;
  bySize.sortColumn = @"size";
  other.items = first;
  [bySize reloadItems];
  PASS([[bySize displayedItems] count] == 0,
       "a list in another order shows no row of it: its first rows are not known yet");
  limit = [NSDate dateWithTimeIntervalSinceNow:20];
  while ((model.partial || model.listing) && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  }
  NSArray *all = model.items;
  GWListRowComparisons = 0;
  collection.items = all;
  [list reloadItems];
  PASS([list displayedItems] == all && [all count] >= Rows && GWListRowComparisons == 0,
       "the whole folder becomes the rows the same way: nothing is sorted or checked");
  other.items = all;
  [bySize reloadItems];
  PASS([[bySize displayedItems] isEqualToArray:GWSortedItems(all, GWSortBySize, YES)],
       "and the other list sorts it once it is whole");
  /* An array of unknown order is looked at, as before. */
  GWListLayout *plain =
      [[[GWListLayout alloc] initWithFrame:NSMakeRect(0, 0, 700, ViewHeight)] autorelease];
  GWItemCollectionController *third = [[[GWItemCollectionController alloc] init] autorelease];
  plain.collection = third;
  GWListRowComparisons = 0;
  third.items = [NSArray arrayWithArray:[[all mutableCopy] autorelease]];
  [plain reloadItems];
  PASS(GWListRowComparisons >= [all count] - 1, "(items of unknown order are compared)");
  [GWFolderModel setListingWait:0.05 firstScreenPause:0];
  END_SET("S-CORE-141 the rows are the model's items where the model says their order")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
