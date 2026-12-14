/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconItemDataCost - an icon's placement record asks the system for
 * nothing when it is made: an icon view makes one for every item it shows,
 * and a unique string costs a clock read, a host lookup and a format. */

#import "FSNIconPlacement.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSUInteger made = 0;

@implementation NSProcessInfo (CountedUnique)
- (NSString *)countedGloballyUniqueString
{
  made++;
  return [self countedGloballyUniqueString];
}
@end

static void swapUnique(void)
{
  Class c = [NSProcessInfo class];

  method_exchangeImplementations(
      class_getInstanceMethod(c, @selector(globallyUniqueString)),
      class_getInstanceMethod(c, @selector(countedGloballyUniqueString)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSUInteger i;

  swapUnique();
  for (i = 0; i < 100; i++) {
    [[FSNIconItemData new] release];
  }
  swapUnique();
  PASS(made == 0, "making 100 placement records makes no unique strings (%lu)",
       (unsigned long)made);

  [arp release];
  return 0;
}
