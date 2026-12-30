/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view of a folder of any size (S-VIEW-421 to S-VIEW-425): it places the items
 * by arithmetic, and measures, asks for, keeps and paints only what is in the viewport
 * and one viewport around it; an arrow key looks at the rows next to the item; a change
 * repaints the items it touched; the info line is read off the main thread and a name's
 * line is laid out once.  The counts, not the time, are what the tests hold to. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import <GWCore/GWCollectionRules.h>

@interface GWIconLayout (Testing)
- (NSString *)infoLineFor:(GWItem *)item;
@end

/* Notes what the view asks to have painted again. */
@interface NotingIconLayout : GWIconLayout {
@public
  NSMutableArray *_asked;
}
@end

@implementation NotingIconLayout
- (void)setNeedsDisplayInRect:(NSRect)rect
{
  if (_asked == nil) {
    _asked = [[NSMutableArray alloc] init];
  }
  [_asked addObject:[NSValue valueWithRect:rect]];
  [super setNeedsDisplayInRect:rect];
}
@end

static NSUInteger Count(GWIconLayout *layout, NSString *ivar)
{
  return [[layout valueForKey:ivar] unsignedIntegerValue];
}

static GWItem *MakeItem(NSString *name)
{
  return [[[GWItem alloc] initWithFolder:@"/nonexistent-gw-virtual"
                                    name:name
                                    kind:GWItemKindFile
                                identity:[GWItemIdentity identityWithName:name]] autorelease];
}

static NSMutableArray *MakeItems(NSUInteger count)
{
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:count];
  for (NSUInteger i = 0; i < count; i++) {
    [items addObject:MakeItem([NSString stringWithFormat:@"item-%05lu.txt", (unsigned long)i])];
  }
  return items;
}

/* A window with the viewer's scroll view around a layout of items, laid out. */
static NotingIconLayout *ShownLayout(NSArray *items, NSWindow **window)
{
  NSRect frame = NSMakeRect(0, 0, 800, 600);
  NSWindow *host = [[NSWindow alloc] initWithContentRect:frame
                                               styleMask:NSTitledWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:frame] autorelease];
  [scroll setHasVerticalScroller:YES];
  [scroll setHasHorizontalScroller:YES];
  [scroll setAutohidesScrollers:YES];
  NotingIconLayout *layout =
      [[[NotingIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  layout.wideCells = YES;
  /* The view holds its collection weakly, and the sets below empty the pool. */
  GWItemCollectionController *collection = [[GWItemCollectionController alloc] init];
  collection.items = items;
  layout.collection = collection;
  [scroll setDocumentView:layout];
  [[host contentView] addSubview:scroll];
  [host orderFront:nil];
  [layout tileForVisibleSize:[scroll contentSize]];
  *window = host;
  return layout;
}

/* Paints what shows of the view, as a redraw of the window does. */
static void Paint(GWIconLayout *layout)
{
  [layout lockFocus];
  [layout drawRect:[layout visibleRect]];
  [layout unlockFocus];
}

/* What the window shows in rect of the view. */
static NSData *PixelsOf(NSView *view, NSRect rect)
{
  [view lockFocus];
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:rect] autorelease];
  [view unlockFocus];
  return [rep TIFFRepresentation];
}

/* Whether everything asked to be painted since the list was emptied lies within rect. */
static BOOL AskedOnlyWithin(NotingIconLayout *layout, NSRect rect)
{
  for (NSValue *asked in layout->_asked) {
    if (!NSContainsRect(rect, [asked rectValue])) {
      return NO;
    }
  }
  return YES;
}

/* The arrow key target as a walk over every item finds it. */
static GWItem *WalkedNeighbour(GWIconLayout *layout, NSArray *items, NSUInteger from,
                               GWDirection direction)
{
  NSMutableArray *rects = [NSMutableArray array];
  for (GWItem *item in items) {
    [rects addObject:[NSValue valueWithRect:[layout rectOfPart:GWItemPartIcon forItem:item]]];
  }
  NSUInteger found = GWNearestRectInDirection(rects, from, direction);
  return found == NSNotFound ? nil : [items objectAtIndex:found];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NotingIconLayout *layout = nil;
  NSWindow *window = nil;
  NSMutableArray *items = nil;
  NSUInteger columns = 0, screen = 0;

  START_SET("S-VIEW-421 a folder of 50,000 items is shown by what is near the viewport")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  items = [MakeItems(50000) retain];
  layout = ShownLayout(items, &window);
  columns = [layout.grid columns];
  /* The items of one viewport, with the rows that only reach into it. */
  screen =
      columns * (NSUInteger)(ceil(NSHeight([layout visibleRect]) / layout.grid.cellHeight) + 2);
  /* The window painted itself when it came up. */
  PASS(Count(layout, @"_measureCount") <= screen + columns,
       "showing it measures the names in view and those of the last row, which give the height");
  PASS(Count(layout, @"_requestCount") > 0 && Count(layout, @"_requestCount") <= 2 * screen,
       "and asks the decoration of the viewport and the viewport below it, not of the folder");
  PASS([[layout valueForKey:@"_records"] count] <= screen &&
           [layout valueForKey:@"_indexes"] == nil,
       "nothing is kept for an item out of view");
  PASS(NSHeight([layout frame]) > (50000 / columns - 1) * layout.grid.cellHeight,
       "the view is as tall as all its rows");
  NSPoint last = [layout.grid placeOfCell:49999];
  NSRect icon = [layout rectOfPart:GWItemPartIcon forItem:[items objectAtIndex:49999]];
  PASS(fabs(NSMidX(icon) - last.x) < 0.01 && fabs(NSMidY(icon) - last.y) < 0.01,
       "the last item stands in the last cell of the grid");
  PASS([layout itemAtPoint:[layout.grid placeOfCell:31234]] == [items objectAtIndex:31234],
       "an item far down is found under its place");
  NSUInteger measured = Count(layout, @"_measureCount");
  NSUInteger painted = Count(layout, @"_paintCount");
  Paint(layout);
  PASS(Count(layout, @"_paintCount") > painted && Count(layout, @"_paintCount") - painted <= screen,
       "a redraw paints the items in view");
  PASS(Count(layout, @"_measureCount") == measured, "and measures no name again");
  PASS([[layout valueForKey:@"_records"] count] <= screen,
       "which are the ones it keeps a record of");
  END_SET("S-VIEW-421 a folder of 50,000 items is shown by what is near the viewport")

  START_SET("S-VIEW-421 scrolling asks for what comes near and lets go of what left")
  NSUInteger asked = Count(layout, @"_requestCount");
  [layout scrollPoint:NSMakePoint(0, [layout.grid placeOfCell:25000].y)];
  PASS(Count(layout, @"_requestCount") > asked &&
           Count(layout, @"_requestCount") - asked <= 3 * screen,
       "the viewport there and one above and below it are asked");
  PASS([[GWDecorationQueue sharedQueue] pendingCountForClient:layout] <= 3 * screen,
       "and what was asked for the items that left is given up");
  Paint(layout);
  PASS([[layout valueForKey:@"_records"] count] <= 3 * screen &&
           [[layout valueForKey:@"_records"] objectForKey:[items objectAtIndex:0]] == nil,
       "the records of the items that left are gone");
  PASS([[layout valueForKey:@"_requested"] count] <= 3 * screen, "as are their requests");
  /* (S-CORE-134) The scroller's knob still held: the loop turns in the
   * tracking mode alone, and the icons scrolled to are read all the same. */
  PASS([[GWDecorationQueue sharedQueue] pendingCountForClient:layout] > 0,
       "the icons scrolled to wait to be read");
  for (NSUInteger turn = 0;
       turn < 400 && [[GWDecorationQueue sharedQueue] pendingCountForClient:layout] > 0; turn++) {
    [[NSRunLoop currentRunLoop] runMode:NSEventTrackingRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS([[GWDecorationQueue sharedQueue] pendingCountForClient:layout] == 0,
       "and are read while the mouse button is still down");
  [[GWDecorationQueue sharedQueue] cancelClient:layout];
  END_SET("S-VIEW-421 scrolling asks for what comes near and lets go of what left")

  START_SET("S-VIEW-425 an arrow key looks at the rows next to the item")
  NSUInteger measuredBefore = Count(layout, @"_measureCount");
  NSUInteger at = 25000 - 25000 % columns + 1;
  GWItem *from = [items objectAtIndex:at];
  PASS([layout itemInDirection:GWDirectionRight from:from] == [items objectAtIndex:at + 1] &&
           [layout itemInDirection:GWDirectionLeft from:from] == [items objectAtIndex:at - 1] &&
           [layout itemInDirection:GWDirectionDown
                              from:from] == [items objectAtIndex:at + columns] &&
           [layout itemInDirection:GWDirectionUp from:from] == [items objectAtIndex:at - columns],
       "the four neighbours on the grid");
  PASS([layout itemInDirection:GWDirectionUp from:[items objectAtIndex:1]] == nil &&
           [layout itemInDirection:GWDirectionLeft from:[items objectAtIndex:columns]] == nil &&
           [layout itemInDirection:GWDirectionRight from:[items objectAtIndex:columns - 1]] == nil,
       "none past the first row, the first column and the last column");
  PASS([layout itemInDirection:GWDirectionDown from:nil] == [items objectAtIndex:0],
       "the first arrow takes the first item");
  PASS([layout displayedItems] == [layout displayedItems] &&
           [[layout displayedItems] isEqualToArray:items],
       "the reading order of a grid is the items as they are, not a sorted copy per question");
  PASS(Count(layout, @"_measureCount") == measuredBefore, "no name is measured for a key");
  NSArray *few = MakeItems(38);
  NSWindow *smallWindow = nil;
  NotingIconLayout *small = ShownLayout(few, &smallWindow);
  BOOL agree = YES;
  for (NSUInteger i = 0; i < [few count]; i++) {
    for (NSInteger direction = 0; direction < 4; direction++) {
      agree = agree && [small itemInDirection:(GWDirection)direction from:[few objectAtIndex:i]] ==
                           WalkedNeighbour(small, few, i, (GWDirection)direction);
    }
  }
  PASS(agree, "from every item of a grid with a short last row the target is the walk's");
  NSMutableDictionary *placed = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < 38; i += 3) {
    NSPoint point = NSMakePoint(60 + (i * 53) % 640, 50 + (i * 97) % 420);
    [placed setObject:[NSValue valueWithPoint:point] forKey:[[few objectAtIndex:i] name]];
  }
  small.storedPlaces = placed;
  [small reloadItems];
  agree = YES;
  NSArray *reading = [small displayedItems];
  for (NSUInteger i = 0; i < [reading count]; i++) {
    for (NSInteger direction = 0; direction < 4; direction++) {
      agree = agree && [small itemInDirection:(GWDirection)direction
                                         from:[reading objectAtIndex:i]] ==
                           WalkedNeighbour(small, reading, i, (GWDirection)direction);
    }
  }
  PASS(agree && reading == [small displayedItems],
       "freely placed icons give the walk's target too, from a reading order sorted once");
  [smallWindow close];
  END_SET("S-VIEW-425 an arrow key looks at the rows next to the item")

  START_SET("S-VIEW-422 a change repaints the items it touched")
  [window close];
  items = [MakeItems(2000) retain];
  layout = ShownLayout(items, &window);
  Paint(layout);
  GWItem *chosen = [items objectAtIndex:columns + 1];
  NSRect around = NSInsetRect([layout rectOfPart:GWItemPartWhole forItem:chosen], -40, -12);
  [layout->_asked removeAllObjects];
  GWStubShownSelection = [@[ chosen ] retain];
  [layout refreshSelection];
  PASS([layout->_asked count] > 0 && AskedOnlyWithin(layout, around),
       "selecting an item repaints that item");
  Paint(layout);
  [layout->_asked removeAllObjects];
  [layout refreshSelection];
  PASS([layout->_asked count] == 0, "a refresh with nothing changed repaints nothing");
  GWStubShownSelection = nil;
  [layout refreshSelection];
  PASS([layout->_asked count] > 0 && AskedOnlyWithin(layout, around),
       "and deselecting it repaints it again");
  Paint(layout);
  /* The folder's model hands a changed item over as a new object in the same place. */
  [layout->_asked removeAllObjects];
  GWItem *fresh = MakeItem(chosen.name);
  [items replaceObjectAtIndex:columns + 1 withObject:fresh];
  layout.collection.items = items;
  [layout reloadItems];
  PASS([layout->_asked count] > 0 && AskedOnlyWithin(layout, around),
       "a batch that changed one item in view repaints that item");
  Paint(layout);
  [layout->_asked removeAllObjects];
  [items replaceObjectAtIndex:1500 withObject:MakeItem(@"item-01500.txt")];
  layout.collection.items = items;
  [layout reloadItems];
  PASS([layout->_asked count] == 0, "a batch that changed an item out of view repaints nothing");
  [layout->_asked removeAllObjects];
  [layout decorationDidLoadForItem:fresh];
  [layout decorationDidLoad];
  PASS([layout->_asked count] > 0 && AskedOnlyWithin(layout, around),
       "an item whose decoration was read is repainted alone");
  Paint(layout);
  [layout->_asked removeAllObjects];
  [layout setBandRect:NSMakeRect(10, 10, 30, 30)];
  PASS([layout->_asked count] > 0 && AskedOnlyWithin(layout, NSMakeRect(0, 0, 50, 50)),
       "the rubber band repaints where it is");
  [layout setBandRect:NSZeroRect];
  END_SET("S-VIEW-422 a change repaints the items it touched")

  START_SET("S-VIEW-423 a line of a name is laid out once while it stays near")
  Paint(layout);
  NSUInteger lines = Count(layout, @"_lineCount");
  PASS(lines > 0, "painting lays the lines in view out");
  Paint(layout);
  Paint(layout);
  PASS(Count(layout, @"_lineCount") == lines, "painting them again lays none out");
  layout.textSize = 14;
  [layout reloadItems];
  Paint(layout);
  PASS(Count(layout, @"_lineCount") > lines, "another text size lays them out anew");
  END_SET("S-VIEW-423 a line of a name is laid out once while it stays near")

  START_SET("S-VIEW-424 the info line is read off the main thread")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
  NSFileManager *manager = [NSFileManager defaultManager];
  NSString *dirPath = [root stringByAppendingPathComponent:@"dir"];
  [manager createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *name in @[ @"a", @"b", @"c" ]) {
    [[NSData data] writeToFile:[dirPath stringByAppendingPathComponent:name] atomically:NO];
  }
  GWItem *dir = [GWItem itemAtPath:dirPath];
  [window close];
  layout = ShownLayout(@[ dir ], &window);
  CGFloat without = NSHeight([layout rectOfPart:GWItemPartLabel forItem:dir]);
  layout.showItemInfo = YES;
  [layout reloadItems];
  Paint(layout);
  PASS([layout infoLineFor:dir] == nil,
       "laying out and painting a folder does not wait for the count of its entries");
  PASS(NSHeight([layout rectOfPart:GWItemPartLabel forItem:dir]) > without,
       "its plate has the line already, so nothing moves when the count comes");
  [layout->_asked removeAllObjects];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while ([layout infoLineFor:dir] == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS_EQUAL([layout infoLineFor:dir], GWItemCountText(3), "the count arrives");
  PASS([layout->_asked count] > 0 &&
           AskedOnlyWithin(layout,
                           NSInsetRect([layout rectOfPart:GWItemPartWhole forItem:dir], -40, -12)),
       "and repaints its folder");
  [manager removeItemAtPath:root error:NULL];
  END_SET("S-VIEW-424 the info line is read off the main thread")

  START_SET("S-VIEW-421 freely placed icons measure few names too")
  [window close];
  items = [MakeItems(3000) retain];
  NSMutableDictionary *free = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < 300; i += 3) {
    NSPoint point = NSMakePoint(60 + (i * 53) % 600, 50 + (i * 29) % 500);
    [free setObject:[NSValue valueWithPoint:point] forKey:[[items objectAtIndex:i * 7] name]];
  }
  NSRect frame = NSMakeRect(0, 0, 800, 600);
  layout = [[[NotingIconLayout alloc] initWithFrame:frame] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  layout.storedPlaces = free;
  [layout tileForVisibleSize:frame.size];
  PASS(Count(layout, @"_measureCount") <= 2 * [layout.grid columns],
       "a layout with stored places measures the lowest names only");
  NSPoint spot = [[free objectForKey:@"item-00021.txt"] pointValue];
  PASS(NSPointInRect(spot, [layout rectOfPart:GWItemPartIcon forItem:[items objectAtIndex:21]]),
       "and an icon stands where it was put");
  END_SET("S-VIEW-421 freely placed icons measure few names too")

  START_SET("S-VIEW-421 a view set aside asks for nothing")
  /* The window goes on to another view of the folder and keeps this one: out of its
   * scroll view it has no viewport, and all of it would count as showing. */
  items = [MakeItems(20000) retain];
  layout = ShownLayout(items, &window);
  NSUInteger near = 3 * [layout.grid columns] *
                    (NSUInteger)(ceil(NSHeight([layout visibleRect]) / layout.grid.cellHeight) + 2);
  GWDecorationQueue *queue = [GWDecorationQueue sharedQueue];
  PASS([queue pendingCountForClient:layout] > 0 && [queue pendingCountForClient:layout] <= near,
       "shown, it asks for the items near its viewport");
  [layout retain];
  NSScrollView *holder = [layout enclosingScrollView];
  NSView *other = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  [holder setDocumentView:other];
  PASS([layout superview] == nil && NSHeight([layout visibleRect]) > 100 * 600,
       "(set aside, the whole folder is what the toolkit calls its visible part)");
  PASS([queue pendingCountForClient:layout] == 0 && [[layout valueForKey:@"_requested"] count] == 0,
       "what it asked for is let go");
  NSUInteger asked = Count(layout, @"_requestCount");
  NSUInteger painted = Count(layout, @"_paintCount");
  [layout->_asked removeAllObjects];
  [(id<GWDecorationClient>)layout decorationDidLoad];
  [layout refreshSelection];
  PASS(Count(layout, @"_requestCount") == asked && [queue pendingCountForClient:layout] == 0,
       "a batch that arrives makes it ask for nothing");
  PASS([layout->_asked count] == 0 && Count(layout, @"_paintCount") == painted,
       "and paint nothing");
  [holder setDocumentView:layout];
  [layout tileForVisibleSize:[holder contentSize]];
  PASS([queue pendingCountForClient:layout] > 0 && [queue pendingCountForClient:layout] <= near,
       "shown again, it asks for what is near its viewport again");
  [layout release];
  [window close];
  END_SET("S-VIEW-421 a view set aside asks for nothing")

  START_SET("S-VIEW-438 a strip painted alone shows what a painting of the whole view shows")
  /* A scroll copies what stays in view and paints only the strip that came into it.  An
   * item paints a little past its icon and its name (the selection frame, the pills), and
   * a strip that meets only that part must still get it. */
  items = [MakeItems(200) retain];
  layout = ShownLayout(items, &window);
  GWItem *framed = [items objectAtIndex:[layout.grid columns] + 1];
  GWStubShownSelection = [@[ framed ] retain];
  [layout refreshSelection];
  [window display];
  NSRect framedIcon = [layout rectOfPart:GWItemPartIcon forItem:framed];
  /* Two rows of the selection frame above the icon, which is flipped. */
  NSRect strip = NSMakeRect(NSMinX(framedIcon), NSMinY(framedIcon) - 3, NSWidth(framedIcon), 2);
  NSData *whole = PixelsOf(layout, strip);
  [layout setNeedsDisplayInRect:strip];
  [window displayIfNeeded];
  NSData *alone = PixelsOf(layout, strip);
  [layout lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(strip);
  [layout unlockFocus];
  PASS(whole != nil && ![whole isEqual:PixelsOf(layout, strip)],
       "(the selection frame shows above the icon)");
  PASS([alone isEqual:whole], "the strip above a selected icon is painted with its frame");
  GWStubShownSelection = nil;
  [layout refreshSelection];
  [window display];
  /* The scroll view copies on scroll, as the viewer's does. */
  NSClipView *clip = [[layout enclosingScrollView] contentView];
  NSUInteger wrong = 0;
  for (NSUInteger step = 1; step <= 40; step++) {
    /* Steps of several sizes, down and back up. */
    CGFloat by = (step % 5 == 0 ? -1 : 1) * (CGFloat)(7 + 13 * (step % 4));
    [clip scrollToPoint:[clip constrainScrollPoint:NSMakePoint(0, NSMinY([clip bounds]) + by)]];
    [window displayIfNeeded];
    NSData *scrolled = PixelsOf(layout, [layout visibleRect]);
    [window display];
    wrong += [scrolled isEqual:PixelsOf(layout, [layout visibleRect])] ? 0 : 1;
  }
  PASS([clip copiesOnScroll] && NSMinY([clip bounds]) > 200 && wrong == 0,
       "after every step of a scroll the view shows what a painting of all of it shows");
  [window close];
  END_SET("S-VIEW-438 a strip painted alone shows what a painting of the whole view shows")

  [pool release];
  return 0;
}
