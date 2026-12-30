/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the selection of a big folder costs (S-CORE-150, S-CORE-151): taking
 * the folder's items asks none of them a thing, a typed name is found by
 * halving the names, and a window that closes lets go of every item
 * (S-VIEW-434).  Counted, not timed: the items count how often they are
 * asked for their path and their identity, and how many of them went. */

#import "GWItemCollectionController.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

static NSUInteger pathsAsked, identitiesAsked, itemsGone;

@interface CountingItem : GWItem
@end

@implementation CountingItem
- (NSString *)path
{
  pathsAsked++;
  return [super path];
}

- (GWItemIdentity *)identity
{
  identitiesAsked++;
  return [super identity];
}

- (void)dealloc
{
  itemsGone++;
  [super dealloc];
}
@end

/* An item shown under another name than it keeps, as a disk is on the
 * Desktop. */
@interface ShownItem : GWItem
@property (nonatomic, copy) NSString *shown;
@end

@implementation ShownItem
- (NSString *)displayName
{
  return _shown ?: [super displayName];
}

- (void)dealloc
{
  [_shown release];
  [super dealloc];
}
@end

static GWItem *Shown(NSString *name, NSString *shown, NSUInteger inode)
{
  ShownItem *item = [[[ShownItem alloc]
      initWithFolder:@"/nonexistent-gw-shown"
                name:name
                kind:GWItemKindFile
            identity:[GWItemIdentity identityWithDevice:2 inode:inode]] autorelease];
  item.shown = shown;
  return item;
}

static const NSUInteger Count = 20000;

static NSArray *MakeItems(NSString *folder)
{
  NSMutableArray *items = [NSMutableArray arrayWithCapacity:Count];
  for (NSUInteger i = 0; i < Count; i++) {
    NSString *name = [NSString stringWithFormat:@"file-%05lu.txt", (unsigned long)i];
    GWItem *item = [[CountingItem alloc] initWithFolder:folder
                                                   name:name
                                                   kind:GWItemKindFile
                                               identity:[GWItemIdentity identityWithDevice:1
                                                                                     inode:10 + i]];
    [items addObject:item];
    [item release];
  }
  return items;
}

static NSEvent *KeyEvent(NSString *characters)
{
  return [NSEvent keyEventWithType:NSKeyDown
                          location:NSZeroPoint
                     modifierFlags:0
                         timestamp:0
                      windowNumber:0
                           context:nil
                        characters:characters
       charactersIgnoringModifiers:characters
                         isARepeat:NO
                           keyCode:0];
}

static void Forget(void)
{
  pathsAsked = identitiesAsked = 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = @"/nonexistent-gw-selection-cost";
  GWItemCollectionController *collection = [[GWItemCollectionController alloc] init];
  GWFakeLayout *layout = [[GWFakeLayout alloc] init];
  layout.listLike = YES;
  collection.layout = layout;

  NSArray *items = MakeItems(root);
  layout.items = items;

  START_SET("S-CORE-150 taking the items of a folder asks none of them a thing")
  Forget();
  collection.items = items;
  PASS(pathsAsked == 0 && identitiesAsked == 0,
       "%lu items are taken without a path or an identity asked (%lu paths, %lu identities)",
       (unsigned long)Count, (unsigned long)pathsAsked, (unsigned long)identitiesAsked);
  PASS([collection selectedCount] == 0 && ![collection hasSelectedItems] &&
           [[collection selectedItems] count] == 0 && identitiesAsked == 0,
       "that nothing is selected is known without a look at them");
  END_SET("S-CORE-150 taking the items of a folder asks none of them a thing")

  START_SET("S-CORE-151 a typed name is found by halving the names")
  NSArray *ordered = [collection itemsInNameOrder];
  NSUInteger steps = GWSortedSearchSteps;
  for (NSString *key in @[ @"f", @"i", @"l", @"e", @"-", @"1", @"5" ]) {
    [collection handleKeyDown:KeyEvent(key)];
  }
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"file-15000.txt" ]),
             "typing file-15 selects the first name that starts with it");
  PASS(GWSortedSearchSteps - steps < 7 * 400,
       "seven keys look at a few names each, not at the folder (%lu names)",
       (unsigned long)(GWSortedSearchSteps - steps));
  PASS([collection itemsInNameOrder] == ordered,
       "the names are put in order once and kept until the items change");
  /* The places of the items are known now: another key asks only the
   * items it selects. */
  Forget();
  [collection handleKeyDown:KeyEvent(@"7")];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"name"], (@[ @"file-15700.txt" ]),
             "one more key moves on");
  PASS(identitiesAsked < 100 && pathsAsked < 10,
       "and asks next to none of the items about itself (%lu identities, %lu paths)",
       (unsigned long)identitiesAsked, (unsigned long)pathsAsked);
  NSArray *selected = [collection selectedItems];
  PASS([collection selectedItems] == selected,
       "the selected items are worked out once per selection");
  END_SET("S-CORE-151 a typed name is found by halving the names")

  START_SET("S-CORE-068 items shown under other names are walked by the names shown")
  NSArray *desk = @[
    Shown(@"gamma.txt", nil, 1), Shown(@"aaa-disk", @"System Disk", 2), Shown(@"alpha.txt", nil, 3),
    Shown(@"beta.txt", nil, 4)
  ];
  layout.items = desk;
  collection.items = desk;
  PASS_EQUAL([[collection itemsInNameOrder] valueForKey:@"displayName"],
             (@[ @"alpha", @"beta", @"gamma", @"System Disk" ]),
             "the name order is that of the names shown");
  [collection handleKeyDown:KeyEvent(@"\t")];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"displayName"], (@[ @"alpha" ]),
             "Tab with nothing selected selects the first name shown");
  [collection handleKeyDown:KeyEvent(@"\t")];
  [collection handleKeyDown:KeyEvent(@"\t")];
  [collection handleKeyDown:KeyEvent(@"\t")];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"displayName"], (@[ @"System Disk" ]),
             "Tab steps on to the last name shown");
  [collection.selection clear];
  /* What the set before typed is over by now. */
  [NSThread sleepForTimeInterval:1.3];
  [collection handleKeyDown:KeyEvent(@"s")];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"displayName"], (@[ @"System Disk" ]),
             "a typed letter finds the name shown");
  [collection.selection clear];
  [NSThread sleepForTimeInterval:1.3];
  [collection handleKeyDown:KeyEvent(@"a")];
  [collection handleKeyDown:KeyEvent(@"l")];
  PASS_EQUAL([[collection selectedItems] valueForKey:@"displayName"], (@[ @"alpha" ]),
             "and not the name kept");
  layout.items = nil;
  collection.items = @[];
  END_SET("S-CORE-068 items shown under other names are walked by the names shown")

  START_SET("S-VIEW-434 a collection that gives up its items holds none of them")
  NSAutoreleasePool *inner = [NSAutoreleasePool new];
  NSArray *more = [MakeItems(@"/nonexistent-gw-selection-gone") retain];
  layout.items = more;
  collection.items = more;
  [collection handleKeyDown:KeyEvent(@"f")];
  [collection.selection selectAll];
  PASS([collection selectedCount] == Count && [[collection selectedItems] count] == Count,
       "everything is selected");
  layout.items = nil;
  [collection forgetItems];
  [more release];
  itemsGone = 0;
  [inner drain];
  PASS(itemsGone == Count, "every item went with the folder (%lu of %lu)", (unsigned long)itemsGone,
       (unsigned long)Count);
  PASS([collection selectedCount] == 0, "and nothing is selected");
  END_SET("S-VIEW-434 a collection that gives up its items holds none of them")

  [collection release];
  [layout release];
  [pool drain];
  return 0;
}
