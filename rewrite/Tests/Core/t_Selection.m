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
    PASS([[selection identities] count] == 3 && selection.anchor == nil,
         "a new order keeps items by identity and clears the range")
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

    START_SET("S-CORE-053 a selection set from outside starts a new range")
    [selection setOrderedIdentities:ids];
    [selection selectOnly:ids[1]];
    [selection setSelectedIdentities:@[ ids[5] ]];
    [selection extendTo:ids[7]];
    PASS(([[selection identities] isEqualToArray:[ids subarrayWithRange:NSMakeRange(5, 3)]]),
         "the range starts at the item set from outside, not at the old cursor");
    END_SET("S-CORE-053 a selection set from outside starts a new range")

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
