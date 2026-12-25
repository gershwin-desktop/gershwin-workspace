/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSort.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWLocalization.h"

#include <stdlib.h>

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
static NSUInteger DigitRun(const unichar *s, NSUInteger length, NSUInteger i,
                           NSUInteger *significantStart)
{
  NSUInteger end = i;
  while (end < length && IsDigit(s[end])) {
    end++;
  }
  NSUInteger start = i;
  while (start < end - 1 && s[start] == '0') {
    start++;
  }
  *significantStart = start;
  return end;
}

/* Works on character buffers: sorting a big folder compares names hundreds
 * of thousands of times, and a message per character dominated it. */
static NSComparisonResult CompareFoldedCharacters(const unichar *a, NSUInteger la, const unichar *b,
                                                  NSUInteger lb)
{
  NSUInteger i = 0, j = 0;
  while (i < la && j < lb) {
    unichar ca = a[i], cb = b[j];
    if (IsDigit(ca) && IsDigit(cb)) {
      NSUInteger sa, sb;
      NSUInteger ea = DigitRun(a, la, i, &sa), eb = DigitRun(b, lb, j, &sb);
      if (ea - sa != eb - sb) {
        return (ea - sa < eb - sb) ? NSOrderedAscending : NSOrderedDescending;
      }
      for (NSUInteger k = 0; k < ea - sa; k++) {
        unichar da = a[sa + k], db = b[sb + k];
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

NSComparisonResult GWCompareFoldedNames(NSString *a, NSString *b)
{
  NSUInteger la = [a length], lb = [b length];
  NSMutableData *buffer = [NSMutableData dataWithLength:(la + lb) * sizeof(unichar)];
  unichar *characters = [buffer mutableBytes];
  [a getCharacters:characters range:NSMakeRange(0, la)];
  [b getCharacters:characters + la range:NSMakeRange(0, lb)];
  return CompareFoldedCharacters(characters, la, characters + la, lb);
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
  static NSString *const names[] = { nil,
                                     GWLocalizedNoop(@"Gray", @"label"),
                                     GWLocalizedNoop(@"Green", @"label"),
                                     GWLocalizedNoop(@"Purple", @"label"),
                                     GWLocalizedNoop(@"Blue", @"label"),
                                     GWLocalizedNoop(@"Yellow", @"label"),
                                     GWLocalizedNoop(@"Red", @"label"),
                                     GWLocalizedNoop(@"Orange", @"label") };
  if (label <= GWLabelNone || label > GWLabelOrange) {
    return @"";
  }
  return GWLocalizedKey(names[label]);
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

/* One item of a sort, with its folded name read out once. */
typedef struct {
  __unsafe_unretained GWItem *item;
  __unsafe_unretained NSString *shown;
  const unichar *folded;
  NSUInteger length;
  NSUInteger index;
  GWSortKey key;
  BOOL ascending;
} SortEntry;

/* GWCompareItems over prepared entries; equal items keep their order. */
static int CompareEntries(const void *first, const void *second)
{
  const SortEntry *a = first, *b = second;
  if (a->key != GWSortByName) {
    NSComparisonResult primary = ComparePrimary(a->item, b->item, a->key);
    if (primary != NSOrderedSame) {
      return a->ascending ? (int)primary : -(int)primary;
    }
  }
  NSComparisonResult name = CompareFoldedCharacters(a->folded, a->length, b->folded, b->length);
  if (name == NSOrderedSame) {
    name = [a->shown compare:b->shown];
  }
  if (name != NSOrderedSame) {
    /* The name is the primary key only when sorting by name. */
    return (a->key == GWSortByName && !a->ascending) ? -(int)name : (int)name;
  }
  if (a->index != b->index) {
    return a->index < b->index ? -1 : 1;
  }
  return 0;
}

NSArray *GWSortedItems(NSArray *items, GWSortKey key, BOOL ascending)
{
  /* Items cache what they read, so each attribute costs one read per item
   * however many comparisons follow; the names are folded and copied out
   * once per item, not once per comparison. */
  NSUInteger count = [items count];
  if (count < 2) {
    return [items copy];
  }
  NSMutableData *entryData = [NSMutableData dataWithLength:count * sizeof(SortEntry)];
  SortEntry *entries = [entryData mutableBytes];
  NSUInteger total = 0;
  for (NSUInteger i = 0; i < count; i++) {
    GWItem *item = [items objectAtIndex:i];
    entries[i].item = item;
    entries[i].shown = item.displayName;
    entries[i].length = [[item foldedDisplayName] length];
    entries[i].index = i;
    entries[i].key = key;
    entries[i].ascending = ascending;
    total += entries[i].length;
  }
  NSMutableData *characterData = [NSMutableData dataWithLength:MAX(total, 1) * sizeof(unichar)];
  unichar *characters = [characterData mutableBytes];
  for (NSUInteger i = 0; i < count; i++) {
    [[entries[i].item foldedDisplayName] getCharacters:characters
                                                 range:NSMakeRange(0, entries[i].length)];
    entries[i].folded = characters;
    characters += entries[i].length;
  }
  qsort(entries, count, sizeof(SortEntry), CompareEntries);
  NSMutableArray *sorted = [NSMutableArray arrayWithCapacity:count];
  for (NSUInteger i = 0; i < count; i++) {
    [sorted addObject:entries[i].item];
  }
  return sorted;
}
