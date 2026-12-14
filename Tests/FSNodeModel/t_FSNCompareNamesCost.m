/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNCompareNamesCost - comparing two names makes no string for each of
 * their letters: sorting a folder compares its names many times each, and
 * every new string is an allocation. The order itself is kept. */

#import "FSNNameCompare.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSUInteger made = 0;

@implementation NSString (CountedSubstring)
- (NSString *)countedSubstringWithRange:(NSRange)range
{
  made++;
  return [self countedSubstringWithRange:range];
}
@end

static void swapSubstring(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([NSString class], @selector(substringWithRange:)),
      class_getInstanceMethod([NSString class], @selector(countedSubstringWithRange:)));
}

static BOOL before(NSString *a, NSString *b)
{
  return FSNCompareNames(a, b) == NSOrderedAscending &&
         FSNCompareNames(b, a) == NSOrderedDescending;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  swapSubstring();
  FSNCompareNames(@"Quarterly report northern region", @"Quarterly report northern regions");
  swapSubstring();
  PASS(made <= 2, "comparing two long names makes %lu strings", (unsigned long)made);

  PASS(before(@"abc", @"abd"), "abc before abd");
  PASS(before(@"ab", @"abc"), "a name before a longer one it starts");
  PASS(before(@"ab1", @"abc"), "a digit before a letter");
  PASS(before(@"ab", @"ab1"), "a name before itself with a number");
  PASS(before(@"a9", @"a10"), "numbers by value");
  PASS(before(@"a", @"B"), "case does not count for the order");
  PASS(FSNCompareNames(@"File", @"file") == NSOrderedSame,
       "names differing in case only are the same");
  PASS(before(@"x2y", @"x10a"), "a number before the text that follows it");
  PASS(before(@"Report a", @"report B"), "text after a space compares without case");

  [arp release];
  return 0;
}
