/*
 * FSNNameCompare.m - the order folder windows sort names in.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNNameCompare.h"

/* Written out because GNUstep's localizedStandardCompare: does none of this
 * and its numeric search drops the case folding. */
NSComparisonResult FSNCompareNames(NSString *name1, NSString *name2)
{
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  NSUInteger len1 = [name1 length];
  NSUInteger len2 = [name2 length];
  NSUInteger i = 0;
  NSUInteger j = 0;

  while (i < len1 && j < len2) {
    BOOL d1 = [digits characterIsMember:[name1 characterAtIndex:i]];
    BOOL d2 = [digits characterIsMember:[name2 characterAtIndex:j]];

    if (d1 && d2) {
      NSUInteger si = i, sj = j, zi, zj;
      NSComparisonResult r;

      while (i < len1 && [digits characterIsMember:[name1 characterAtIndex:i]]) {
        i++;
      }
      while (j < len2 && [digits characterIsMember:[name2 characterAtIndex:j]]) {
        j++;
      }
      /* Leading zeros do not count; a longer run is the bigger number. */
      for (zi = si; zi + 1 < i && [name1 characterAtIndex:zi] == '0'; zi++) {
      }
      for (zj = sj; zj + 1 < j && [name2 characterAtIndex:zj] == '0'; zj++) {
      }
      if ((i - zi) != (j - zj)) {
        return (i - zi) < (j - zj) ? NSOrderedAscending : NSOrderedDescending;
      }
      r = [[name1 substringWithRange:NSMakeRange(zi, i - zi)]
          compare:[name2 substringWithRange:NSMakeRange(zj, j - zj)]];
      if (r != NSOrderedSame) {
        return r;
      }
    }
    else {
      NSUInteger ei = i, ej = j;
      NSComparisonResult r;

      /* A digit sorts before any other character, as in the standard order. */
      if (d1 != d2) {
        return d1 ? NSOrderedAscending : NSOrderedDescending;
      }
      /* The text up to the next number in one go, not letter by letter:
       * a run that is the start of the other ends at a digit or at the end
       * of its name, and both sort first. */
      while (ei < len1 && ![digits characterIsMember:[name1 characterAtIndex:ei]]) {
        ei++;
      }
      while (ej < len2 && ![digits characterIsMember:[name2 characterAtIndex:ej]]) {
        ej++;
      }
      r = [name1 compare:[name2 substringWithRange:NSMakeRange(j, ej - j)]
                 options:NSCaseInsensitiveSearch
                   range:NSMakeRange(i, ei - i)];
      if (r != NSOrderedSame) {
        return r;
      }
      i = ei;
      j = ej;
    }
  }
  if (i < len1) {
    return NSOrderedDescending;
  }
  if (j < len2) {
    return NSOrderedAscending;
  }
  return NSOrderedSame;
}
