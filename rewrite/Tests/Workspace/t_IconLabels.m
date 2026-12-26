/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Names in an icon view never run into each other (S-VIEW-025).  A folder of
 * screen and voice recordings with long names, as a user showed it, is laid
 * out at several icon and text sizes, grid spacings, with the names below and
 * beside the icons, on two lines and on one: every name keeps to its cell and
 * meets no other name and no other icon.  The one exception is the selected
 * item of a name shortened on one line, which shows its whole name over its
 * neighbours: drawn on top, on an opaque plate, and hit there as drawn.  While a name is
 * edited the field is one line with the whole name over the neighbours, and nothing of the
 * name's own plate shows around it (S-CORE-076). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

/* The stand-in collection knows no selection; this one holds one item, and may be renaming
 * one. */
@interface SelectingCollection : GWItemCollectionController
@property (nonatomic, strong) GWItem *chosen;
@property (nonatomic, strong) GWItem *renaming;
@end

@implementation SelectingCollection
- (BOOL)isSelected:(GWItem *)item
{
  return item == _chosen;
}
- (GWItem *)renamedItem
{
  return _renaming;
}
@end

@interface GWIconLayout (Renaming)
- (NSRect)renameRectForItem:(GWItem *)item;
@end

static NSArray *Names(void)
{
  return @[
    @"Bildschirmaufnahme 2026-12-23 12-20-30", @"Bildschirmaufnahme 2026-12-23 12-55-02",
    @"Bildschirmaufnahme 2026-12-26 12-24-47", @"Computerton 2026-12-23 10-05-19",
    @"Computerton 2026-12-23 10-10-57", @"Computerton 2026-12-26 12-20-30",
    @"Stimme 2026-12-23 09-20-30", @"Stimme 2026-12-23 09-21-58", @"Stimme 2026-12-23 10-03-33",
    @"Stimme 2026-12-23 10-05-19", @"Stimme 2026-12-23 10-40-10",
    @"Tonaufnahme 2026-09-23 07-19-37", @"Verylongnamewithoutanyspacesatallforsure.txt", @"a.txt"
  ];
}

static void SetWraps(BOOL wraps)
{
  [[NSUserDefaults standardUserDefaults] setBool:wraps forKey:@"FSNWrapsIconLabels"];
}

static GWIconLayout *FolderLayout(NSArray *items, SelectingCollection *collection)
{
  GWIconLayout *layout = [[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 900, 900)];
  layout.wideCells = YES;
  collection.items = items;
  layout.collection = collection;
  return layout;
}

/* The box an item's name must keep to: the cell's width around the icon, below it, or from
 * the icon on to the right. */
static NSRect CellOf(GWIconLayout *layout, NSRect icon)
{
  CGFloat width = layout.grid.cellWidth;
  if (layout.labelOnRight) {
    return NSMakeRect(NSMinX(icon) - 4, NSMidY(icon) - layout.grid.cellHeight / 2, width,
                      layout.grid.cellHeight);
  }
  return NSMakeRect(NSMidX(icon) - width / 2, NSMinY(icon), width, layout.grid.cellHeight);
}

/* What is wrong with the names of layout, nil when nothing is. */
static NSString *Overlap(GWIconLayout *layout, NSArray *items)
{
  NSUInteger count = [items count];
  for (NSUInteger i = 0; i < count; i++) {
    GWItem *a = [items objectAtIndex:i];
    NSRect icon = [layout rectOfPart:GWItemPartIcon forItem:a];
    NSRect label = [layout rectOfPart:GWItemPartLabel forItem:a];
    if (!NSContainsRect(CellOf(layout, icon), label)) {
      return [NSString stringWithFormat:@"%@ leaves its cell: %@ in %@", a.name,
                                        NSStringFromRect(label),
                                        NSStringFromRect(CellOf(layout, icon))];
    }
    for (NSUInteger j = 0; j < count; j++) {
      GWItem *b = [items objectAtIndex:j];
      if (i == j) {
        continue;
      }
      if (NSIntersectsRect(label, [layout rectOfPart:GWItemPartLabel forItem:b])) {
        return [NSString stringWithFormat:@"%@ meets the name of %@", a.name, b.name];
      }
      if (NSIntersectsRect(label, [layout rectOfPart:GWItemPartIcon forItem:b])) {
        return [NSString stringWithFormat:@"%@ meets the icon of %@", a.name, b.name];
      }
    }
  }
  return nil;
}

/* The pixels of the view as it draws in a window without the focus: grey plate, dark text.
 * Bitmap rows count from the top like the view's own. */
static NSBitmapImageRep *Capture(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  return rep;
}

static NSColor *Pixel(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  return [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwlabels-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in Names()) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [[NSMutableData dataWithLength:1] writeToFile:path atomically:NO];
    [items addObject:[GWItem itemAtPath:path]];
  }
  GWItem *chosen = [items objectAtIndex:1];

  START_SET("S-VIEW-025 a name keeps to its cell and meets no other name or icon")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *problem = nil;
  NSString *where = @"";
  NSUInteger layouts = 0;
  for (NSNumber *wraps in @[ @YES, @NO ]) {
    SetWraps([wraps boolValue]);
    for (NSNumber *right in @[ @NO, @YES ]) {
      for (NSNumber *size in @[ @32, @48, @64, @96, @128 ]) {
        for (NSNumber *text in @[ @10, @12, @16 ]) {
          for (NSNumber *spacing in @[ @0, @20, @54, @100 ]) {
            SelectingCollection *collection = [[SelectingCollection alloc] init];
            GWIconLayout *layout = FolderLayout(items, collection);
            layout.labelOnRight = [right boolValue];
            layout.iconSize = [size doubleValue];
            layout.textSize = [text doubleValue];
            layout.gridSpacing = [spacing doubleValue];
            [layout tileForVisibleSize:NSMakeSize(900, 900)];
            layouts++;
            if (problem == nil) {
              problem = Overlap(layout, items);
              where = [NSString stringWithFormat:@"wraps %@ right %@ icon %@ text %@ spacing %@",
                                                 wraps, right, size, text, spacing];
            }
          }
        }
      }
    }
  }
  SetWraps(YES);
  NSLog(@"%lu layouts, first problem: %@ (%@)", (unsigned long)layouts, problem, where);
  PASS(problem == nil, "no name leaves its cell or meets another name or icon (%s: %s)",
       [where UTF8String], [problem UTF8String]);
  END_SET("S-VIEW-025 a name keeps to its cell and meets no other name or icon")

  START_SET("S-VIEW-025 a selected name shortened on one line shows whole, on top")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  SetWraps(NO);
  SelectingCollection *collection = [[SelectingCollection alloc] init];
  GWIconLayout *layout = FolderLayout(items, collection);
  layout.iconSize = 64;
  [layout tileForVisibleSize:NSMakeSize(900, 900)];
  NSRect shortened = [layout rectOfPart:GWItemPartLabel forItem:chosen];
  collection.chosen = chosen;
  [layout refreshSelection];
  NSRect whole = [layout rectOfPart:GWItemPartLabel forItem:chosen];
  CGFloat nameWidth =
      [chosen.displayName
          sizeWithAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:layout.textSize] }]
          .width;
  NSLog(@"shortened %@ whole %@ name %g", NSStringFromRect(shortened), NSStringFromRect(whole),
        nameWidth);
  PASS(NSWidth(whole) >= nameWidth && NSWidth(whole) > NSWidth(shortened) &&
           fabs(NSMidX(whole) - NSMidX(shortened)) < 1 &&
           fabs(NSMinY(whole) - NSMinY(shortened)) < 1,
       "selected, the name's plate grows around it to the whole name on the same line");
  /* The neighbours on the left and the right. */
  GWItem *left = [items objectAtIndex:0];
  GWItem *right = [items objectAtIndex:2];
  NSRect leftLabel = [layout rectOfPart:GWItemPartLabel forItem:left];
  NSRect rightLabel = [layout rectOfPart:GWItemPartLabel forItem:right];
  NSRect over = NSIntersectionRect(whole, rightLabel);
  PASS(NSWidth(over) > 4 && NSIntersectsRect(whole, leftLabel),
       "it reaches over the names of both neighbours");
  NSPoint inside = NSMakePoint(NSMidX(over), NSMidY(over));
  PASS([layout itemAtPoint:inside] == chosen, "a click where it covers a neighbour hits it");
  PASS([[layout itemsInRect:NSInsetRect(over, 1, 1)] containsObject:chosen],
       "and a band there takes it");

  /* Drawn, nothing of the neighbour shows through where the whole name covers it: those
   * pixels are what the selected item alone draws there, and its plate fills them. */
  NSBitmapImageRep *all = Capture(layout);
  SelectingCollection *alone = [[SelectingCollection alloc] init];
  GWIconLayout *single = FolderLayout(@[ chosen ], alone);
  single.iconSize = 64;
  single.storedPlaces = @{ chosen.name : [[layout shownPlaces] objectForKey:chosen.name] };
  alone.chosen = chosen;
  [single tileForVisibleSize:NSMakeSize(900, 900)];
  PASS(NSEqualRects([single rectOfPart:GWItemPartLabel forItem:chosen], whole),
       "alone at the same place the selected name has the same plate");
  NSBitmapImageRep *mine = Capture(single);
  NSUInteger differ = 0, unfilled = 0, checked = 0;
  CGFloat line = NSHeight(whole);
  for (NSInteger y = (NSInteger)NSMinY(over) + 1; y < (NSInteger)(NSMinY(over) + line) - 1; y++) {
    for (NSInteger x = (NSInteger)NSMinX(over); x < (NSInteger)NSMaxX(over); x++) {
      NSColor *a = Pixel(all, x, y), *b = Pixel(mine, x, y);
      checked++;
      if (fabs([a redComponent] - [b redComponent]) > 0.05 ||
          fabs([a greenComponent] - [b greenComponent]) > 0.05 ||
          fabs([a blueComponent] - [b blueComponent]) > 0.05) {
        differ++;
      }
      /* The pill's round ends leave the background at the plate's corners. */
      BOOL inPill = x > NSMinX(whole) + 10 && x < NSMaxX(whole) - 10;
      if (inPill && [a redComponent] > 0.97 && [a greenComponent] > 0.97 &&
          [a blueComponent] > 0.97) {
        unfilled++;
      }
    }
  }
  NSLog(@"over %@: %lu pixels, %lu differ, %lu white", NSStringFromRect(over),
        (unsigned long)checked, (unsigned long)differ, (unsigned long)unfilled);
  PASS(checked > 0 && differ == 0, "drawn on top, the neighbour's name does not show through it");
  PASS(checked > 0 && unfilled == 0, "on an opaque plate");

  /* On two lines a selected name keeps its lines, as the old application keeps them. */
  SetWraps(YES);
  SelectingCollection *other = [[SelectingCollection alloc] init];
  GWIconLayout *wrapped = FolderLayout(items, other);
  wrapped.iconSize = 64;
  [wrapped tileForVisibleSize:NSMakeSize(900, 900)];
  NSRect before = [wrapped rectOfPart:GWItemPartLabel forItem:chosen];
  other.chosen = chosen;
  PASS(NSEqualRects(before, [wrapped rectOfPart:GWItemPartLabel forItem:chosen]),
       "a name on two lines keeps its plate when selected");
  END_SET("S-VIEW-025 a selected name shortened on one line shows whole, on top")

  START_SET("S-CORE-076 the name field is one line with the whole name, over the neighbours")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  SetWraps(YES);
  SelectingCollection *collection = [[SelectingCollection alloc] init];
  GWIconLayout *layout = FolderLayout(items, collection);
  layout.iconSize = 64;
  [layout tileForVisibleSize:NSMakeSize(900, 900)];
  collection.chosen = chosen;
  NSRect label = [layout rectOfPart:GWItemPartLabel forItem:chosen];
  CGFloat line = ceil(layout.textSize * 1.25);
  CGFloat nameWidth =
      [chosen.displayName
          sizeWithAttributes:@{ NSFontAttributeName : [NSFont systemFontOfSize:layout.textSize] }]
          .width;
  PASS([layout respondsToSelector:@selector(renameRectForItem:)],
       "the icon view says where the name field goes");
  NSRect field = [layout respondsToSelector:@selector(renameRectForItem:)]
                     ? [layout renameRectForItem:chosen]
                     : NSZeroRect;
  NSLog(@"label %@ field %@ name %g", NSStringFromRect(label), NSStringFromRect(field), nameWidth);
  PASS(NSHeight(field) > line && NSHeight(field) < 2 * line && NSMinY(field) <= NSMinY(label) &&
           NSMinY(field) >= NSMinY(label) - 4,
       "the field is one line high, over the name's first line");
  PASS(NSWidth(field) >= nameWidth + 4 && fabs(NSMidX(field) - NSMidX(label)) < 1 &&
           NSWidth(field) > NSWidth(label),
       "it is as wide as the whole name, centred where the name is, wider than the plate");

  /* While the field is up, the name is not drawn: no line of it and no end of its pill shows
   * around the field. */
  collection.renaming = chosen;
  [layout refreshSelection];
  NSBitmapImageRep *drawn = Capture(layout);
  NSRect around = NSInsetRect(label, -6, -2);
  NSUInteger marked = 0;
  for (NSInteger y = (NSInteger)NSMinY(around); y < (NSInteger)NSMaxY(around); y++) {
    for (NSInteger x = (NSInteger)NSMinX(around); x < (NSInteger)NSMaxX(around); x++) {
      NSColor *c = Pixel(drawn, x, y);
      if ([c redComponent] < 0.97 || [c greenComponent] < 0.97 || [c blueComponent] < 0.97) {
        marked++;
      }
    }
  }
  NSLog(@"around %@: %lu marked", NSStringFromRect(around), (unsigned long)marked);
  PASS(marked == 0, "while it is edited, nothing of the name or its pill is drawn");
  END_SET("S-CORE-076 the name field is one line with the whole name, over the neighbours")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
