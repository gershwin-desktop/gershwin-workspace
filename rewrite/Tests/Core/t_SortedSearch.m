/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-CORE-151: places in items that are in order are found by halving, and
 * the item a typed name selects is the one the rule of S-CORE-072 names,
 * found without walking or sorting the folder. */

#import "GWCollectionRules.h"
#import "GWItem.h"
#import "GWSort.h"
#import "GWSortedSearch.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static GWItem *Item(NSString *name, unsigned long long inode)
{
  return [[[GWItem alloc] initWithFolder:@"/nonexistent-gw-sorted-search"
                                    name:name
                                    kind:GWItemKindFile
                                identity:[GWItemIdentity identityWithDevice:7
                                                                      inode:inode]] autorelease];
}

static NSArray *SortedItemsNamed(NSArray *names)
{
  NSMutableArray *items = [NSMutableArray array];
  unsigned long long inode = 1;
  for (NSString *name in names) {
    [items addObject:Item(name, inode++)];
  }
  return GWSortedItems(items, GWSortByName, YES);
}

/* The rule as S-CORE-072 states it, walking every name. */
static NSUInteger Reference(NSArray *sorted, NSString *typed)
{
  GWTypeSelect *select = [[[GWTypeSelect alloc] init] autorelease];
  return [select indexAfterTyping:typed atTime:1 inNames:[sorted valueForKey:@"displayName"]];
}

static unsigned Random(unsigned *state)
{
  *state = *state * 1103515245u + 12345u;
  return (*state >> 16) & 0x7fff;
}

static NSString *RandomName(unsigned *state)
{
  NSArray *stems =
      @[ @"file", @"File", @"fi", @"a", @"ab", @"B", @"x1y", @"img_", @"\u00e9t", @"et" ];
  NSArray *tails = @[ @"", @"", @"a", @"-2", @"b7" ];
  NSMutableString *name =
      [NSMutableString stringWithString:[stems objectAtIndex:Random(state) % 10]];
  if (Random(state) % 5 != 0) {
    unsigned zeros = Random(state) % 3, digits = 1 + Random(state) % 4;
    for (unsigned i = 0; i < zeros; i++) {
      [name appendString:@"0"];
    }
    for (unsigned i = 0; i < digits; i++) {
      [name appendFormat:@"%u", Random(state) % 10];
    }
  }
  [name appendString:[tails objectAtIndex:Random(state) % 5]];
  return name;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-CORE-151 the typed name selects what the rule names")
  unsigned state = 20261229;
  NSUInteger wrong = 0, tried = 0;
  NSString *firstWrong = nil;
  for (unsigned round = 0; round < 60; round++) {
    NSMutableSet *names = [NSMutableSet set];
    unsigned count = 1 + Random(&state) % 120;
    while ([names count] < count) {
      [names addObject:RandomName(&state)];
    }
    NSArray *sorted = SortedItemsNamed([names allObjects]);
    for (unsigned t = 0; t < 80; t++) {
      NSString *whole = Random(&state) % 4 == 0
                            ? RandomName(&state)
                            : [[sorted objectAtIndex:Random(&state) % count] name];
      NSString *typed = [whole substringToIndex:1 + Random(&state) % [whole length]];
      if (Random(&state) % 3 == 0) {
        typed = [typed uppercaseString];
      }
      NSUInteger expected = Reference(sorted, typed);
      NSUInteger got = GWIndexOfTypedNameInItems(sorted, typed);
      tried++;
      if (expected != got) {
        wrong++;
        if (firstWrong == nil) {
          firstWrong = [NSString stringWithFormat:@"typed %@: %lu, not %lu, in %@", typed,
                                                  (unsigned long)got, (unsigned long)expected,
                                                  [sorted valueForKey:@"name"]];
        }
      }
    }
  }
  if (firstWrong != nil) {
    printf("%s\n", [firstWrong UTF8String]);
  }
  PASS(tried == 4800 && wrong == 0,
       "every typed text selects the item the walk of all names selects")
  PASS(GWIndexOfTypedNameInItems(@[], @"a") == NSNotFound, "no items, nothing to select")
  END_SET("S-CORE-151 the typed name selects what the rule names")

  START_SET("S-CORE-151 a typed name is found without walking the folder")
  NSMutableArray *names = [NSMutableArray array];
  for (unsigned i = 0; i < 20000; i++) {
    [names addObject:[NSString stringWithFormat:@"file%05u", i]];
  }
  NSArray *sorted = SortedItemsNamed(names);
  NSArray *typedTexts = @[
    @"f", @"file", @"file0", @"file07", @"file077", @"file07777", @"g", @"a", @"file9", @"FILE1"
  ];
  NSUInteger most = 0;
  BOOL same = YES;
  for (NSString *typed in typedTexts) {
    NSUInteger before = GWSortedSearchSteps;
    NSUInteger got = GWIndexOfTypedNameInItems(sorted, typed);
    most = MAX(most, GWSortedSearchSteps - before);
    same = same && got == Reference(sorted, typed);
  }
  printf("most items looked at for one typed text among 20000: %lu\n", (unsigned long)most);
  PASS(same, "the items selected are the rule's")
  PASS(most < 2000, "a key looks at a small part of 20,000 names")
  END_SET("S-CORE-151 a typed name is found without walking the folder")

  START_SET("S-CORE-151 the place of an item in sorted items")
  NSMutableArray *items = [NSMutableArray array];
  for (unsigned i = 0; i < 5000; i++) {
    [items addObject:Item([NSString stringWithFormat:@"Name %u.txt", (i * 7919u) % 5000u], i + 1)];
  }
  NSArray *byName = GWSortedItems(items, GWSortByName, YES);
  NSArray *descending = GWSortedItems(items, GWSortByName, NO);
  BOOL found = YES;
  NSUInteger before = GWSortedSearchSteps;
  for (NSUInteger i = 0; i < 5000; i += 37) {
    found = found &&
            GWIndexOfItemInSortedItems(byName, [byName objectAtIndex:i], GWSortByName, YES) == i;
    found = found && GWIndexOfItemInSortedItems(descending, [descending objectAtIndex:i],
                                                GWSortByName, NO) == i;
  }
  NSUInteger lookups = 2 * ((5000 + 36) / 37);
  PASS(found, "each item is found at its place, ascending and descending")
  PASS((GWSortedSearchSteps - before) / lookups <= 16, "by halving: at most 16 looks among 5,000")
  GWItem *stranger = Item(@"Name 77.txt", 999999);
  PASS(GWIndexOfItemInSortedItems(byName, stranger, GWSortByName, YES) == NSNotFound,
       "an item that is not there is not found, whatever its name")
  /* The model replaces a changed item by a new object of the same identity. */
  GWItem *old = [byName objectAtIndex:1234];
  GWItem *fresh = [[[GWItem alloc] initWithFolder:@"/nonexistent-gw-sorted-search"
                                             name:old.name
                                             kind:GWItemKindFile
                                         identity:old.identity] autorelease];
  PASS(GWIndexOfItemInSortedItems(byName, fresh, GWSortByName, YES) == 1234,
       "another object for the same entry is found by its identity")
  GWItem *newcomer = Item(@"Name 77b.txt", 888888);
  NSUInteger place = GWInsertionIndexInSortedItems(byName, newcomer, GWSortByName, YES);
  NSMutableArray *grown = [[byName mutableCopy] autorelease];
  [grown insertObject:newcomer atIndex:place];
  PASS_EQUAL(grown, GWSortedItems(grown, GWSortByName, YES),
             "a new item goes where a sort would put it")
  END_SET("S-CORE-151 the place of an item in sorted items")

  [pool release];
  return 0;
}
