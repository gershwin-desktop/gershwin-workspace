/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon caches hold theme pictures, so a theme change empties them
 * (Q-A-0285), and they hold a bounded number of entries (Q-A-0287, S-PLAT-653). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCustomIcons.h"
#import "GWIconLayout.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Q-A-0285 a theme change empties the icon caches")
  if (!StartApplicationServer()) {
    return 1;
  }
  GWItem *item = [GWItem itemAtPath:@"/tmp/some.txt"];
  NSImage *before = GWIconForItem(item, 32);
  PASS(before != nil && GWIconForItem(item, 32) == before, "a type's picture is made once");
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  PASS(GWIconForItem(item, 32) != before, "after a theme change it is fetched from the new theme");

  GWBoundedCache *cache = GWThemedIconCache(4);
  [cache setObject:@"a" forKey:@"k"];
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  PASS([cache objectForKey:@"k"] == nil, "any themed cache is emptied by it");
  END_SET("Q-A-0285 a theme change empties the icon caches")

  START_SET("Q-A-0287 the icon caches are bounded")
  PASS([GWThemedIconCache(7) countLimit] == 7, "a themed cache holds at most its limit");
  /* Plain objects, which GNUstep's NSCache never drops whatever its limit, so a long session's
   * pictures and the X windows they are drawn in piled up (S-PLAT-653). */
  GWBoundedCache *small = GWThemedIconCache(4);
  for (int i = 0; i < 4; i++) {
    [small setObject:[NSString stringWithFormat:@"v%d", i]
              forKey:[NSString stringWithFormat:@"k%d", i]];
  }
  [small objectForKey:@"k0"];
  [small setObject:@"v4" forKey:@"k4"];
  [small setObject:@"v5" forKey:@"k5"];
  PASS([small objectForKey:@"k1"] == nil && [small objectForKey:@"k2"] == nil,
       "past its limit a cache drops the entries used longest ago");
  PASS([[small objectForKey:@"k0"] isEqual:@"v0"] && [[small objectForKey:@"k3"] isEqual:@"v3"] &&
           [[small objectForKey:@"k5"] isEqual:@"v5"],
       "and keeps the ones used since");
  PASS([small count] == 4, "it holds no more than its limit");
  END_SET("Q-A-0287 the icon caches are bounded")
  [pool release];
  return 0;
}
