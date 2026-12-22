/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Clean Up on the Desktop orders the root volume first, then the other
 * mounted volumes, then everything else (S-VIEW-021). */

#import "GWDesktopArea.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-VIEW-021 Clean Up orders the root volume first")
  BOOL (^isRoot)(id) = ^BOOL(id disk) {
    return [disk isEqual:@"/"];
  };
  NSArray *order = GWDesktopCleanUpOrder(@[ @"/Volumes/a", @"/", @"/Volumes/b" ],
                                         @[ @"z.txt", @"a.txt" ], isRoot);
  NSArray *expected = @[ @"/", @"/Volumes/a", @"/Volumes/b", @"z.txt", @"a.txt" ];
  PASS([order isEqual:expected],
       "the root, the other volumes in their order, then the rest in the chosen order")
  PASS([GWDesktopCleanUpOrder(@[], @[ @"x" ], isRoot) isEqual:@[ @"x" ]],
       "with no volumes only the rest remains")
  END_SET("S-VIEW-021 Clean Up orders the root volume first")
  START_SET("S-DESK-019 icons keep their places when the set of items changes")
  NSDictionary *stored = @{ @"put" : @"P" };
  NSDictionary *shown = @{ @"put" : @"P", @"gone" : @"G", @"stays" : @"S" };
  NSMutableSet *kept = [NSMutableSet set];
  NSDictionary *places = GWDesktopKeptPlaces(stored, shown, @[ @"put", @"stays", @"new" ], kept);
  NSDictionary *wanted = @{ @"put" : @"P", @"stays" : @"S" };
  PASS([places isEqual:wanted],
       "a shown item keeps its place, a gone one is forgotten, a new one has none")
  PASS([kept isEqual:[NSSet setWithObject:@"stays"]], "only the held grid place is noted")
  END_SET("S-DESK-019 icons keep their places when the set of items changes")
  [pool release];
  return 0;
}
