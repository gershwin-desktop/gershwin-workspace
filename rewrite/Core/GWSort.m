/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSort.h"
#import "GWItem.h"
#import "GWItemPrivate.h"

/* GNUstep's numeric and diacritic-insensitive string options do not hold
 * together when combined, so name order is walked here: the names are
 * folded (case and accents dropped), digit runs compare by value and a
 * digit sorts before any other character. */

static BOOL IsDigit(unichar c)
{
  return c >= '0' && c <= '9';
}

NSString *GWFoldedName(NSString *name)
{
  NSString *decomposed = [[name decomposedStringWithCanonicalMapping] lowercaseString];
  NSUInteger length = [decomposed length], kept = 0;
  NSMutableData *buffer = [NSMutableData dataWithLength:length * sizeof(unichar)];
  unichar *characters = [buffer mutableBytes];
  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [decomposed characterAtIndex:i];
    if (c < 0x0300 || c > 0x036F) {
      characters[kept++] = c;
    }
  }
  return [NSString stringWithCharacters:characters length:kept];
}

/* The end of the digit run starting at i, and its start with the leading
 * zeros skipped. */
static NSUInteger DigitRun(NSString *s, NSUInteger i, NSUInteger *significantStart)
{
  NSUInteger end = i;
  while (end < [s length] && IsDigit([s characterAtIndex:end])) {
    end++;
  }
  NSUInteger start = i;
  while (start < end - 1 && [s characterAtIndex:start] == '0') {
    start++;
  }
  *significantStart = start;
  return end;
}

NSComparisonResult GWCompareFoldedNames(NSString *a, NSString *b)
{
  NSUInteger i = 0, j = 0, la = [a length], lb = [b length];
  while (i < la && j < lb) {
    unichar ca = [a characterAtIndex:i], cb = [b characterAtIndex:j];
    if (IsDigit(ca) && IsDigit(cb)) {
      NSUInteger sa, sb;
      NSUInteger ea = DigitRun(a, i, &sa), eb = DigitRun(b, j, &sb);
      if (ea - sa != eb - sb) {
        return (ea - sa < eb - sb) ? NSOrderedAscending : NSOrderedDescending;
      }
      for (NSUInteger k = 0; k < ea - sa; k++) {
        unichar da = [a characterAtIndex:sa + k], db = [b characterAtIndex:sb + k];
        if (da != db) {
          return da < db ? NSOrderedAscending : NSOrderedDescending;
        }
      }
      i = ea;
      j = eb;
      continue;
    }
    if (IsDigit(ca) != IsDigit(cb)) {
      return IsDigit(ca) ? NSOrderedAscending : NSOrderedDescending;
    }
    if (ca != cb) {
      return ca < cb ? NSOrderedAscending : NSOrderedDescending;
    }
    i++;
    j++;
  }
  if (i < la) {
    return NSOrderedDescending;
  }
  return j < lb ? NSOrderedAscending : NSOrderedSame;
}

NSComparisonResult GWCompareNames(NSString *a, NSString *b)
{
  NSComparisonResult result = GWCompareFoldedNames(GWFoldedName(a), GWFoldedName(b));
  /* Names that differ only in case or accents still need a stable order. */
  return result != NSOrderedSame ? result : [a compare:b];
}

static NSComparisonResult CompareValues(unsigned long long a, unsigned long long b)
{
  if (a == b) {
    return NSOrderedSame;
  }
  return a < b ? NSOrderedAscending : NSOrderedDescending;
}

static NSString *LabelName(GWLabel label)
{
  static NSString *const names[] = { nil,     @"Grey",   @"Green", @"Purple",
                                     @"Blue", @"Yellow", @"Red",   @"Orange" };
  static NSString *const english[] = { nil,     @"Gray",   @"Green", @"Purple",
                                       @"Blue", @"Yellow", @"Red",   @"Orange" };
  if (label <= GWLabelNone || label > GWLabelOrange) {
    return @"";
  }
  return [[NSBundle bundleForClass:[GWItem class]] localizedStringForKey:names[label]
                                                                   value:english[label]
                                                                   table:nil];
}

/* The primary key in its natural direction; NSOrderedSame falls through to
 * the name. */
static NSComparisonResult ComparePrimary(GWItem *a, GWItem *b, GWSortKey key)
{
  switch (key) {
    case GWSortByName:
      return [a compareDisplayName:b];
    case GWSortByKind:
      return GWCompareNames([a kindDescription], [b kindDescription]);
    case GWSortByDateModified:
      return [[b modificationDate] compare:[a modificationDate]];
    case GWSortByDateCreated:
      return [[b creationDate] compare:[a creationDate]];
    case GWSortBySize: {
      BOOL fa = a.kind == GWItemKindFolder, fb = b.kind == GWItemKindFolder;
      if (fa || fb) {
        return fa == fb ? NSOrderedSame : (fa ? NSOrderedAscending : NSOrderedDescending);
      }
      return CompareValues(b.size, a.size);
    }
    case GWSortByOwner:
      return GWCompareNames([a owner], [b owner]);
    case GWSortByLabel: {
      if (a.label == b.label) {
        return NSOrderedSame;
      }
      if (a.label == GWLabelNone || b.label == GWLabelNone) {
        return a.label == GWLabelNone ? NSOrderedAscending : NSOrderedDescending;
      }
      return GWCompareNames(LabelName(a.label), LabelName(b.label));
    }
  }
  return NSOrderedSame;
}

NSComparisonResult GWCompareItems(GWItem *a, GWItem *b, GWSortKey key, BOOL ascending)
{
  NSComparisonResult primary = ComparePrimary(a, b, key);
  if (primary != NSOrderedSame) {
    return ascending ? primary : (NSComparisonResult)-primary;
  }
  return [a compareDisplayName:b];
}

NSArray *GWSortedItems(NSArray *items, GWSortKey key, BOOL ascending)
{
  /* Items cache what they read, so each attribute costs one read per item
   * however many comparisons follow. */
  return [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
    return GWCompareItems(a, b, key, ascending);
  }];
}
