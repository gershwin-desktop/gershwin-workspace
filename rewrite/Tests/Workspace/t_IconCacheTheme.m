/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon caches hold theme pictures, so a theme change empties them
 * (Q-A-0285), and they hold a bounded number of entries (Q-A-0287). */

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

  NSCache *cache = GWThemedIconCache(4);
  [cache setObject:@"a" forKey:@"k"];
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  PASS([cache objectForKey:@"k"] == nil, "any themed cache is emptied by it");
  END_SET("Q-A-0285 a theme change empties the icon caches")

  START_SET("Q-A-0287 the icon caches are bounded")
  PASS([GWThemedIconCache(7) countLimit] == 7, "a themed cache holds at most its limit");
  END_SET("Q-A-0287 the icon caches are bounded")
  [pool release];
  return 0;
}
