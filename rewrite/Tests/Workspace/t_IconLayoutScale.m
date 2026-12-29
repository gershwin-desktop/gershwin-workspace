/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view of a big folder (S-VIEW-370, S-VIEW-371): a resize step lays out
 * once, a width change alone keeps what it need not measure again, and a redraw or a
 * hit test looks only at the items near it.  The counts, not the time, are what the
 * tests hold to. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"

@interface GWIconLayout (Testing)
- (NSMutableData *)indexesMeeting:(NSRect)rect mode:(NSInteger)mode;
@end

static const NSInteger MeetingWhole = 2;

static NSUInteger Count(GWIconLayout *layout, NSString *ivar)
{
  return [[layout valueForKey:ivar] unsignedIntegerValue];
}

static NSArray *MakeItems(NSUInteger count)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    NSString *name = [NSString stringWithFormat:@"item-%05lu.txt", (unsigned long)i];
    [items addObject:[[[GWItem alloc] initWithFolder:@"/nonexistent-gw-scale"
                                                name:name
                                                kind:GWItemKindFile
                                            identity:[GWItemIdentity identityWithName:name]]
                         autorelease]];
  }
  return items;
}

static GWIconLayout *LayoutOf(NSArray *items)
{
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  return layout;
}

/* What the plain walk over every item finds at a point. */
static GWItem *BruteItemAt(GWIconLayout *layout, NSArray *items, NSPoint point)
{
  for (GWItem *item in [items reverseObjectEnumerator]) {
    if (NSPointInRect(point, [layout rectOfPart:GWItemPartIcon forItem:item]) ||
        NSPointInRect(point, [layout rectOfPart:GWItemPartLabel forItem:item])) {
      return item;
    }
  }
  return nil;
}

static BOOL HitTestsAgree(GWIconLayout *layout, NSArray *items, NSUInteger points)
{
  NSSize size = [layout frame].size;
  for (NSUInteger i = 0; i < points; i++) {
    NSPoint point =
        NSMakePoint((i * 37) % (NSUInteger)size.width, (i * 211) % (NSUInteger)size.height);
    if ([layout itemAtPoint:point] != BruteItemAt(layout, items, point)) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWIconLayout *layout = nil;
  NSArray *items = MakeItems(3000);

  START_SET("S-VIEW-370 a resize step lays out once")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  layout = LayoutOf(items);
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  NSUInteger reloads = Count(layout, @"_reloadCount");
  PASS(reloads == 1, "the first tile lays out");
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  PASS(Count(layout, @"_reloadCount") == reloads, "the same size again lays out nothing");
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_reloadCount") == reloads + 1, "a new size lays out once");
  [layout setIconSize:32];
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_reloadCount") == reloads + 2,
       "the same size after another option changed still lays out");
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_reloadCount") == reloads + 2, "and then once only");
  [layout reloadItems];
  PASS(Count(layout, @"_reloadCount") == reloads + 3, "a plain reload is always done");
  layout.collection.items = [items subarrayWithRange:NSMakeRange(0, 100)];
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_reloadCount") == reloads + 4 &&
           [[layout itemsInRect:NSMakeRect(0, 0, 640, 5000)] count] == 100,
       "other items at the same size lay out, and only they are found");
  END_SET("S-VIEW-370 a resize step lays out once")

  START_SET("S-VIEW-370 a width change keeps the measured plates")
  layout = LayoutOf(items);
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  NSUInteger atFirst = Count(layout, @"_measureCount");
  PASS(atFirst > 0 && atFirst <= [layout.grid columns],
       "the first layout measures the names of the last row only (S-VIEW-421)");
  NSDictionary *before = [layout shownPlaces];
  [layout tileForVisibleSize:NSMakeSize(500, 600)];
  PASS(Count(layout, @"_measureCount") <= atFirst + [layout.grid columns],
       "a new width measures at most its new last row");
  PASS(![[layout shownPlaces] isEqual:before], "while the icons reflow");
  PASS(HitTestsAgree(layout, items, 300), "and a hit lands where the plain walk finds it");
  /* The plain walk measures every name, so the count is taken from here. */
  NSUInteger walked = Count(layout, @"_measureCount");
  PASS(walked == 3000, "every name is measured once however often it is asked");
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_measureCount") == walked, "and a new width measures none of them again");
  [layout setTextSize:14];
  [layout tileForVisibleSize:NSMakeSize(640, 600)];
  PASS(Count(layout, @"_measureCount") > walked &&
           Count(layout, @"_measureCount") <= walked + [layout.grid columns],
       "another text size measures again what the layout needs");
  END_SET("S-VIEW-370 a width change keeps the measured plates")

  START_SET("S-VIEW-371 a hit test and a redraw look at the items near them")
  layout = LayoutOf(items);
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  NSUInteger measured = Count(layout, @"_measureCount");
  NSUInteger tested = Count(layout, @"_testCount");
  NSPoint centre = [[[layout shownPlaces] objectForKey:@"item-02000.txt"] pointValue];
  GWItem *hit = [layout itemAtPoint:centre];
  PASS(hit == [items objectAtIndex:2000], "the item under a point is found");
  PASS(Count(layout, @"_testCount") - tested < 100, "by looking at a few, not at 3000");
  PASS(Count(layout, @"_measureCount") - measured <= 2 * [layout.grid columns],
       "and measuring the names next to the point only");
  tested = Count(layout, @"_testCount");
  NSRect dirty = NSMakeRect(0, centre.y - 40, 800, 80);
  NSData *near = [layout indexesMeeting:dirty mode:MeetingWhole];
  PASS([near length] / sizeof(NSUInteger) > 0 && [near length] / sizeof(NSUInteger) < 40,
       "a redraw of a band picks the items in it");
  PASS(Count(layout, @"_testCount") - tested < 200, "from a few rows");
  NSUInteger brute = 0;
  for (GWItem *item in items) {
    brute += NSIntersectsRect(dirty, [layout rectOfPart:GWItemPartWhole forItem:item]) ? 1 : 0;
  }
  PASS(brute == [near length] / sizeof(NSUInteger), "the same items the plain walk finds");
  PASS([[layout itemsInRect:NSMakeRect(0, 0, 800, 600)] count] > 0 &&
           [[layout itemsInRect:NSMakeRect(-500, -500, 10, 10)] count] == 0,
       "a rect holds the items it meets");
  PASS(HitTestsAgree(layout, items, 400), "400 points agree with the plain walk");
  END_SET("S-VIEW-371 a hit test and a redraw look at the items near them")

  START_SET("S-VIEW-371 hand placed icons are found as well")
  layout = LayoutOf(items);
  NSMutableDictionary *placed = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < 300; i += 3) {
    NSString *name = [NSString stringWithFormat:@"item-%05lu.txt", (unsigned long)(i * 7)];
    [placed setObject:[NSValue valueWithPoint:NSMakePoint(40 + (i * 53) % 700, 30 + (i * 29) % 500)]
               forKey:name];
  }
  layout.storedPlaces = placed;
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  PASS(HitTestsAgree(layout, items, 600),
       "a free icon, over a grid one or not, is hit like the walk");
  NSPoint spot = [[[layout shownPlaces] objectForKey:@"item-00021.txt"] pointValue];
  PASS([layout itemAtPoint:spot] == [items objectAtIndex:21] ||
           BruteItemAt(layout, items, spot) == [layout itemAtPoint:spot],
       "a placed icon is found at its place");
  END_SET("S-VIEW-371 hand placed icons are found as well")

  START_SET("S-VIEW-371 the rectangles follow what they depend on")
  layout = LayoutOf(items);
  [layout tileForVisibleSize:NSMakeSize(800, 600)];
  BOOL agree = HitTestsAgree(layout, items, 100);
  layout.showItemInfo = YES;
  layout.textSize = 17;
  agree = agree && HitTestsAgree(layout, items, 100);
  layout.iconSize = 96;
  agree = agree && HitTestsAgree(layout, items, 100);
  layout.labelOnRight = YES;
  agree = agree && HitTestsAgree(layout, items, 100);
  PASS(agree, "an option changed before the next relayout is seen by a hit test");
  END_SET("S-VIEW-371 the rectangles follow what they depend on")

  [pool release];
  return 0;
}
