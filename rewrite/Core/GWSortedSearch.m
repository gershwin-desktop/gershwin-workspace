/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSortedSearch.h"
#import "GWFolderModel.h"
#import "GWItemPrivate.h"
#include <string.h>

NSUInteger GWSortedSearchSteps = 0;

/* The first place whose item does not sort before item (after: does sort
 * after it). */
static NSUInteger Bound(NSArray *sorted, GWItem *item, GWSortKey key, BOOL ascending, BOOL after)
{
  NSUInteger low = 0, high = [sorted count];
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    NSComparisonResult order = GWCompareItems([sorted objectAtIndex:middle], item, key, ascending);
    GWSortedSearchSteps++;
    if (order == NSOrderedAscending || (after && order == NSOrderedSame)) {
      low = middle + 1;
    }
    else {
      high = middle;
    }
  }
  return low;
}

NSUInteger GWIndexOfItemInSortedItems(NSArray *sorted, GWItem *item, GWSortKey key, BOOL ascending)
{
  if (item == nil) {
    return NSNotFound;
  }
  NSUInteger count = [sorted count];
  NSUInteger first = Bound(sorted, item, key, ascending, NO);
  NSUInteger byIdentity = NSNotFound;
  /* Items that sort the same lie side by side: names that differ in
   * nothing the order looks at. */
  for (NSUInteger index = first; index < count; index++) {
    GWItem *candidate = [sorted objectAtIndex:index];
    GWSortedSearchSteps++;
    if (candidate == item) {
      return index;
    }
    if (GWCompareItems(candidate, item, key, ascending) != NSOrderedSame) {
      break;
    }
    if (byIdentity == NSNotFound && [candidate.identity isEqual:item.identity]) {
      byIdentity = index;
    }
  }
  return byIdentity;
}

NSUInteger GWInsertionIndexInSortedItems(NSArray *sorted, GWItem *item, GWSortKey key,
                                         BOOL ascending)
{
  return Bound(sorted, item, key, ascending, YES);
}

#pragma mark - Typed names

static BOOL IsDigit(unichar c)
{
  return c >= '0' && c <= '9';
}

/* The first place whose folded name does not sort before folded. */
static NSUInteger NameBound(NSArray *items, NSString *folded)
{
  NSUInteger low = 0, high = [items count];
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    GWSortedSearchSteps++;
    if (GWCompareFoldedNames([[items objectAtIndex:middle] foldedDisplayName], folded) ==
        NSOrderedAscending) {
      low = middle + 1;
    }
    else {
      high = middle;
    }
  }
  return low;
}

/* Whether the shown name of item starts with typed, whatever the case. */
static BOOL StartsWithTyped(GWItem *item, NSString *typed)
{
  NSString *name = item.displayName;
  NSUInteger length = [typed length];
  GWSortedSearchSteps++;
  return [name length] >= length && [name compare:typed
                                          options:NSCaseInsensitiveSearch
                                            range:NSMakeRange(0, length)] == NSOrderedSame;
}

/* Where name goes on after stem when it starts with it as name order reads
 * the two, -1 when it does not: a run of digits is the number it writes, so
 * "a004-" starts with "a4-".  stem does not end in a digit. */
static NSInteger EndOfStemIn(NSString *name, NSString *stem)
{
  NSUInteger nameLength = [name length], stemLength = [stem length];
  NSMutableData *buffer =
      [NSMutableData dataWithLength:(nameLength + stemLength) * sizeof(unichar)];
  unichar *a = [buffer mutableBytes], *s = a + nameLength;
  [name getCharacters:a range:NSMakeRange(0, nameLength)];
  [stem getCharacters:s range:NSMakeRange(0, stemLength)];
  NSUInteger i = 0, j = 0;
  while (j < stemLength) {
    if (i >= nameLength) {
      return -1;
    }
    if (IsDigit(a[i]) && IsDigit(s[j])) {
      NSUInteger endA = i, endS = j;
      while (endA < nameLength && IsDigit(a[endA])) {
        endA++;
      }
      while (endS < stemLength && IsDigit(s[endS])) {
        endS++;
      }
      while (i < endA - 1 && a[i] == '0') {
        i++;
      }
      while (j < endS - 1 && s[j] == '0') {
        j++;
      }
      if (endA - i != endS - j || memcmp(a + i, s + j, (endA - i) * sizeof(unichar)) != 0) {
        return -1;
      }
      i = endA;
      j = endS;
      continue;
    }
    if (a[i] != s[j]) {
      return -1;
    }
    i++;
    j++;
  }
  return (NSInteger)i;
}

/* The first of items[from, to) that starts with typed.  Every name that
 * does starts, as name order reads it, with stem; the walk ends at the
 * first name that does not.  NSNotFound for none. */
static NSUInteger FirstTyped(NSArray *items, NSUInteger from, NSUInteger to, NSString *stem,
                             NSString *typed)
{
  for (NSUInteger index = from; index < to; index++) {
    GWItem *item = [items objectAtIndex:index];
    if (EndOfStemIn([item foldedDisplayName], stem) < 0) {
      GWSortedSearchSteps++;
      return NSNotFound;
    }
    if (StartsWithTyped(item, typed)) {
      return index;
    }
  }
  return NSNotFound;
}

/* digits, a number without leading zeros, plus one. */
static NSString *Successor(NSString *digits)
{
  NSUInteger length = [digits length];
  unichar characters[length + 1];
  [digits getCharacters:characters + 1 range:NSMakeRange(0, length)];
  characters[0] = '1';
  for (NSUInteger i = length; i >= 1; i--) {
    if (characters[i] != '9') {
      characters[i]++;
      return [NSString stringWithCharacters:characters + 1 length:length];
    }
    characters[i] = '0';
  }
  return [NSString stringWithCharacters:characters length:length + 1];
}

/* The first item whose shown name starts with typed, in name order.
 *
 * Name order reads a run of digits as a number (S-CORE-050), so the names
 * that start with typed lie together only when typed does not end in a
 * digit: "file1" is the start of "file1", "file10" and "file12", and
 * "file2" sorts between them.  They lie in groups then, one for each count
 * of digits that follow the typed ones, and each group is where its
 * numbers are: a name with typed's number v and m more digits is a number
 * from v times ten to the m up to the next multiple, so the groups are
 * looked at from the smallest numbers on and the first hit is the first in
 * name order.  Names in a group's range that do not start with typed are
 * those written with other leading zeros, as are, anywhere, the names that
 * write an earlier number of typed with other zeros: "a004-" sorts with
 * "a04-" and does not start with it. */
static NSUInteger FirstStartingWith(NSArray *items, NSString *typed)
{
  NSString *folded = GWFoldedName(typed);
  NSUInteger count = [items count], length = [folded length];
  NSUInteger stemLength = length;
  while (stemLength > 0 && IsDigit([folded characterAtIndex:stemLength - 1])) {
    stemLength--;
  }
  NSString *stem = [folded substringToIndex:stemLength];
  NSUInteger significant = stemLength;
  while (significant < length && [folded characterAtIndex:significant] == '0') {
    significant++;
  }
  if (stemLength == length || significant == length) {
    /* No number at the end, or zero, which every number written with a
     * leading zero starts with: the names with typed's start lie together
     * from the first that does not sort before typed. */
    return FirstTyped(items, NameBound(items, folded), count, stemLength == length ? folded : stem,
                      typed);
  }
  NSString *next = Successor([folded substringFromIndex:significant]);
  NSString *low = folded;
  NSString *high = [stem stringByAppendingString:next];
  /* No name is longer than this many digits. */
  for (NSUInteger more = 0; more < 256; more++) {
    NSUInteger from = NameBound(items, low);
    /* Past the names that go on with a digit after typed's start there is
     * no group left. */
    NSString *name = from < count ? [[items objectAtIndex:from] foldedDisplayName] : nil;
    NSInteger rest = name != nil ? EndOfStemIn(name, stem) : -1;
    if (rest < 0 || rest >= (NSInteger)[name length] ||
        !IsDigit([name characterAtIndex:(NSUInteger)rest])) {
      break;
    }
    NSUInteger found = FirstTyped(items, from, NameBound(items, high), stem, typed);
    if (found != NSNotFound) {
      return found;
    }
    low = [low stringByAppendingString:@"0"];
    high = [high stringByAppendingString:@"0"];
  }
  return NSNotFound;
}

NSUInteger GWIndexOfTypedNameInItems(NSArray *items, NSString *typed)
{
  NSUInteger count = [items count];
  if (count == 0) {
    return NSNotFound;
  }
  NSUInteger found = FirstStartingWith(items, typed);
  if (found != NSNotFound) {
    return found;
  }
  /* None starts with it: the first that sorts after it, else the last. */
  NSUInteger low = 0, high = count;
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    GWSortedSearchSteps++;
    if (GWCompareNames([[items objectAtIndex:middle] displayName], typed) == NSOrderedDescending) {
      high = middle;
    }
    else {
      low = middle + 1;
    }
  }
  return low < count ? low : count - 1;
}

NSArray *GWSortedItemsAfterChange(NSArray *sorted, GWFolderChange *change, GWSortKey key,
                                  BOOL ascending)
{
  if (sorted == nil || change == nil || change.previousItems == nil ||
      [sorted count] != [change.previousItems count] || [change.changedItems count] > 0 ||
      [change.renamedItems count] > 0) {
    return nil;
  }
  NSMutableArray *rows = [sorted mutableCopy];
  for (GWItem *item in change.removedItems) {
    NSUInteger row = GWIndexOfItemInSortedItems(rows, item, key, ascending);
    if (row == NSNotFound) {
      return nil;
    }
    [rows removeObjectAtIndex:row];
  }
  for (GWItem *item in change.insertedItems) {
    [rows insertObject:item atIndex:GWInsertionIndexInSortedItems(rows, item, key, ascending)];
  }
  return rows;
}
