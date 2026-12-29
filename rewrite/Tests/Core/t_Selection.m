/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The selection rules of S-CORE-051 to S-CORE-053. */

#import "GWItem.h"
#import "GWSelection.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface CountingObserver : NSObject <GWSelectionObserver>
@property (nonatomic) NSUInteger reports;
@end

@implementation CountingObserver
- (void)selectionDidChange:(GWSelection *)selection
{
  _reports++;
}
@end

/* An order that counts what it is asked. */
@interface CountingOrder : NSObject <GWSelectionOrder>
@property (nonatomic, strong) NSMutableArray *identities;
@property (nonatomic) NSUInteger lookups, reads;
@end

@implementation CountingOrder
- (NSUInteger)selectionOrderCount
{
  return [_identities count];
}

- (GWItemIdentity *)selectionOrderIdentityAtIndex:(NSUInteger)index
{
  _reads++;
  return [_identities objectAtIndex:index];
}

- (NSUInteger)selectionOrderIndexOfIdentity:(GWItemIdentity *)identity
{
  _lookups++;
  return [_identities indexOfObject:identity];
}
@end

static NSArray *Identities(NSUInteger count)
{
  NSMutableArray *list = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [list addObject:[GWItemIdentity identityWithDevice:1 inode:100 + i]];
  }
  return list;
}

int main(void)
{
  @autoreleasepool {
    NSArray *ids = Identities(10);
    CountingObserver *observer = [[CountingObserver alloc] init];
    GWSelection *selection = [[GWSelection alloc] init];
    selection.observer = observer;
    [selection setOrderedIdentities:ids];

    START_SET("identity")
    GWItemIdentity *a = [GWItemIdentity identityWithDevice:3 inode:4];
    PASS(([a isEqual:[GWItemIdentity identityWithDevice:3 inode:4]] &&
          [a hash] == [[GWItemIdentity identityWithDevice:3 inode:4] hash]),
         "equal device and inode are one identity")
    PASS(![a isEqual:[GWItemIdentity identityWithDevice:4 inode:4]],
         "another device is another identity")
    PASS([[GWItemIdentity identityWithName:@"x"] isEqual:[GWItemIdentity identityWithName:@"x"]],
         "names identify too")
    PASS(![[GWItemIdentity identityWithName:@"x"] isEqual:a], "a name never equals an inode")
    END_SET("identity")

    START_SET("gestures")
    [selection selectOnly:ids[2]];
    PASS([[selection identities] isEqualToArray:@[ ids[2] ]] && observer.reports == 1,
         "select one reports once")
    [selection selectOnly:ids[2]];
    PASS(observer.reports == 1, "selecting the same item again reports nothing")
    [selection toggle:ids[5]];
    PASS(([[selection identities] isEqualToArray:@[ ids[2], ids[5] ]]),
         "toggle adds, in model order")
    [selection toggle:ids[2]];
    PASS([[selection identities] isEqualToArray:@[ ids[5] ]], "toggle removes")
    [selection selectOnly:ids[3]];
    [selection extendTo:ids[6]];
    PASS(([[selection identities] isEqualToArray:[ids subarrayWithRange:NSMakeRange(3, 4)]]),
         "shift range from the anchor")
    [selection extendTo:ids[1]];
    PASS(([[selection identities] isEqualToArray:[ids subarrayWithRange:NSMakeRange(1, 3)]]),
         "a new range replaces the old one and keeps the anchor")
    PASS([selection.anchor isEqual:ids[3]] && [selection.cursor isEqual:ids[1]],
         "anchor and cursor")
    [selection selectAll];
    PASS([[selection identities] count] == 10, "select all")
    [selection clear];
    PASS([[selection identities] count] == 0, "clear")
    NSUInteger before = observer.reports;
    [selection beginGesture];
    [selection selectOnly:ids[0]];
    [selection toggle:ids[1]];
    [selection toggle:ids[2]];
    PASS(observer.reports == before, "nothing is reported inside a gesture")
    [selection endGesture];
    PASS(observer.reports == before + 1, "a gesture reports once, at its end")
    END_SET("gestures")

    START_SET("S-CORE-058 Shift after Command-click keeps the rest")
    [selection selectOnly:ids[0]];
    [selection toggle:ids[5]];
    [selection extendTo:ids[7]];
    PASS_EQUAL([selection identities], (@[ ids[0], ids[5], ids[6], ids[7] ]),
               "the range is added to what was selected apart from it")
    [selection extendTo:ids[6]];
    PASS_EQUAL([selection identities], (@[ ids[0], ids[5], ids[6] ]),
               "a new range takes the place of the last one only")
    [selection extendTo:ids[3]];
    PASS_EQUAL([selection identities], (@[ ids[0], ids[3], ids[4], ids[5] ]),
               "also on the other side of the anchor")
    [selection moveCursorTo:ids[9]];
    PASS([selection.cursor isEqual:ids[9]] && [[selection identities] count] == 4,
         "the cursor moves alone")
    [selection clear];
    END_SET("S-CORE-058 Shift after Command-click keeps the rest")

    START_SET("order changes")
    [selection selectOnly:ids[3]];
    [selection extendTo:ids[5]];
    NSUInteger reports = observer.reports;
    [selection setOrderedIdentities:[ids copy]];
    PASS(observer.reports == reports && [selection.anchor isEqual:ids[3]],
         "the same order again keeps selection and range")
    [selection setOrderedIdentities:[[ids reverseObjectEnumerator] allObjects]];
    PASS([[selection identities] count] == 3 && [selection.anchor isEqual:ids[3]] &&
             [selection.cursor isEqual:ids[5]],
         "a new order keeps items, anchor and cursor by identity")
    PASS(observer.reports == reports, "and reports nothing, since the set is the same")
    [selection setOrderedIdentities:[ids subarrayWithRange:NSMakeRange(0, 4)]];
    PASS([[selection identities] isEqualToArray:@[ ids[3] ]] && observer.reports == reports + 1,
         "items that are gone leave the selection and it is reported")
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[1]];
    [selection setSelectedIdentities:@[ ids[7], ids[8] ]];
    PASS(([[selection identities] isEqualToArray:@[ ids[7], ids[8] ]] && selection.anchor == nil),
         "a selection set from outside forgets the range")
    [selection setSelectedIdentities:@[ [GWItemIdentity identityWithDevice:9 inode:9] ]];
    PASS([[selection identities] count] == 0, "unknown identities are ignored")
    END_SET("order changes")

    START_SET("S-CORE-053 the anchor and the range follow their items into a new order")
    /* The rows of a list move when a file is added, the sort changes or a
     * folder opens; a Shift range then still starts at the item the user
     * anchored on and replaces the range the last one added. */
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[6]];
    [selection extendTo:ids[4]];
    NSMutableArray *added = [ids mutableCopy];
    GWItemIdentity *newcomer = [GWItemIdentity identityWithDevice:2 inode:1];
    [added insertObject:newcomer atIndex:5];
    [selection setOrderedIdentities:added];
    [selection extendTo:ids[7]];
    PASS_EQUAL([selection identities], (@[ ids[6], ids[7] ]),
               "after an item was added the range starts at the anchor and replaces the last")
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[4]];
    [selection extendTo:ids[2]];
    /* Sorted the other way round: 9 8 7 6 5 4 3 2 1 0. */
    [selection setOrderedIdentities:[[ids reverseObjectEnumerator] allObjects]];
    [selection extendTo:ids[6]];
    PASS_EQUAL([selection identities], (@[ ids[6], ids[5], ids[4] ]),
               "after a new sort the range starts at the anchor and replaces the last")
    [selection extendTo:ids[5]];
    PASS_EQUAL([selection identities], (@[ ids[5], ids[4] ]),
               "and a shorter range gives the rows up again")
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[1]];
    [selection toggle:ids[8]];
    [selection extendTo:ids[9]];
    NSMutableArray *expanded = [ids mutableCopy];
    [expanded insertObject:newcomer atIndex:2];
    [selection setOrderedIdentities:expanded];
    [selection extendTo:ids[7]];
    PASS_EQUAL([selection identities], (@[ ids[1], ids[7], ids[8] ]),
               "rows shown in between leave a range from a Command-click anchor alone")
    [selection setOrderedIdentities:[ids subarrayWithRange:NSMakeRange(0, 8)]];
    PASS(selection.anchor == nil && [selection.cursor isEqual:ids[7]],
         "an anchor whose item went is gone with it")
    [selection extendTo:ids[3]];
    PASS_EQUAL([selection identities], (@[ ids[1], ids[3], ids[4], ids[5], ids[6], ids[7] ]),
               "a range without an anchor starts at the cursor")
    END_SET("S-CORE-053 the anchor and the range follow their items into a new order")

    START_SET("S-CORE-053 a selection set from outside starts a new range")
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[1]];
    [selection setSelectedIdentities:@[ ids[5] ]];
    [selection extendTo:ids[7]];
    PASS(([[selection identities] isEqualToArray:[ids subarrayWithRange:NSMakeRange(5, 3)]]),
         "the range starts at the item set from outside, not at the old cursor");
    END_SET("S-CORE-053 a selection set from outside starts a new range")

    START_SET("S-CORE-150 a selection costs what is selected, not what is shown")
    CountingOrder *order = [[CountingOrder alloc] init];
    order.identities = [Identities(5000) mutableCopy];
    GWSelection *lazy = [[GWSelection alloc] init];
    lazy.order = order;
    [lazy orderDidChange];
    PASS(order.lookups == 0 && order.reads == 0,
         "an order of 5000 with nothing selected is not looked at (%lu lookups, %lu reads)",
         (unsigned long)order.lookups, (unsigned long)order.reads)
    [lazy selectOnly:order.identities[4000]];
    PASS(order.lookups <= 2 && order.reads == 0 && [lazy count] == 1,
         "selecting one item asks for one place (%lu lookups, %lu reads)",
         (unsigned long)order.lookups, (unsigned long)order.reads)
    PASS([lazy count] == 1 && order.reads == 0, "the count is known without the order")
    order.lookups = order.reads = 0;
    [lazy extendTo:order.identities[4009]];
    PASS([lazy count] == 10 && order.reads <= 12 && order.lookups <= 4,
         "a range of ten reads ten places (%lu lookups, %lu reads)", (unsigned long)order.lookups,
         (unsigned long)order.reads)
    /* Three items go, one of them selected. */
    NSArray *gone = @[ order.identities[10], order.identities[4005], order.identities[4900] ];
    [order.identities removeObjectsInArray:gone];
    order.lookups = order.reads = 0;
    [lazy orderDidChangeRemoving:gone];
    PASS([lazy count] == 9 && ![lazy containsIdentity:gone[1]] && order.lookups <= 3 &&
             order.reads == 0,
         "items that went are taken out without a look at those that stay (%lu lookups, %lu reads)",
         (unsigned long)order.lookups, (unsigned long)order.reads)
    order.lookups = order.reads = 0;
    NSIndexSet *places = [lazy indexes];
    PASS([places count] == 9 && [places firstIndex] == 3999 && order.lookups <= 9 &&
             order.reads == 0,
         "the places of the selected are found one lookup each (%lu lookups)",
         (unsigned long)order.lookups)
    [lazy selectAll];
    order.lookups = order.reads = 0;
    PASS([lazy coversOrder] && [lazy count] == 4997 && order.lookups == 0 && order.reads == 0,
         "whether everything is selected is known by the count")
    END_SET("S-CORE-150 a selection costs what is selected, not what is shown")

    START_SET("scale")
    NSArray *many = Identities(20000);
    [selection setOrderedIdentities:many];
    NSDate *start = [NSDate date];
    for (NSUInteger i = 0; i < [many count]; i += 2) {
      [selection toggle:many[i]];
    }
    [selection extendTo:many[19999]];
    PASS([[selection identities] count] > 0 && [[NSDate date] timeIntervalSinceDate:start] < 5.0,
         "thousands of toggles stay linear")
    END_SET("scale")
  }
  return 0;
}
