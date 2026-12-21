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
  [pool release];
  return 0;
}
