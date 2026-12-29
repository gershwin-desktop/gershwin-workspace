/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSort.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWLocalization.h"

#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* GNUstep's numeric and diacritic-insensitive string options do not hold
 * together when combined, so name order is walked here: the names are
 * folded (case and accents dropped), digit runs compare by value and a
 * digit sorts before any other character. */

static BOOL IsDigit(unichar c)
{
  return c >= '0' && c <= '9';
}

/* Names up to this length are folded and compared on the stack. */
enum { StackName = 256 };

/* Folds ASCII in place: YES when every character was ASCII, which is the
 * whole of folding then.  *changed says whether anything was lowered. */
static BOOL FoldASCII(unichar *characters, NSUInteger length, BOOL *changed)
{
  BOOL lowered = NO;
  for (NSUInteger i = 0; i < length; i++) {
    unichar c = characters[i];
    if (c >= 0x80) {
      return NO;
    }
    if (c >= 'A' && c <= 'Z') {
      characters[i] = (unichar)(c + 32);
      lowered = YES;
    }
  }
  if (changed != NULL) {
    *changed = lowered;
  }
  return YES;
}

/* The toolkit's way, for names outside ASCII. */
static NSString *FoldedSlowly(NSString *name)
{
  GWItemReads.folds++;
  NSString *decomposed = [[name decomposedStringWithCanonicalMapping] lowercaseString];
  NSUInteger length = [decomposed length], kept = 0;
  NSMutableData *buffer = [NSMutableData dataWithLength:length * sizeof(unichar)];
  unichar *characters = [buffer mutableBytes];
  [decomposed getCharacters:characters range:NSMakeRange(0, length)];
  for (NSUInteger i = 0; i < length; i++) {
    unichar c = characters[i];
    if (c < 0x0300 || c > 0x036F) {
      characters[kept++] = c;
    }
  }
  return [NSString stringWithCharacters:characters length:kept];
}

NSString *GWFoldedName(NSString *name)
{
  unichar characters[StackName];
  NSUInteger length = [name length];
  BOOL changed = NO;
  if (length <= StackName) {
    [name getCharacters:characters range:NSMakeRange(0, length)];
    if (FoldASCII(characters, length, &changed)) {
      return changed ? [NSString stringWithCharacters:characters length:length] : [name copy];
    }
  }
  return FoldedSlowly(name);
}

BOOL GWNameIsFolded(NSString *name)
{
  unichar characters[StackName];
  NSUInteger length = [name length];
  BOOL changed = NO;
  if (length > StackName) {
    return NO;
  }
  [name getCharacters:characters range:NSMakeRange(0, length)];
  return FoldASCII(characters, length, &changed) && !changed;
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
  unichar stack[2 * StackName];
  NSMutableData *buffer =
      la + lb > 2 * StackName ? [NSMutableData dataWithLength:(la + lb) * sizeof(unichar)] : nil;
  unichar *characters = buffer != nil ? [buffer mutableBytes] : stack;
  [a getCharacters:characters range:NSMakeRange(0, la)];
  [b getCharacters:characters + la range:NSMakeRange(0, lb)];
  return CompareFoldedCharacters(characters, la, characters + la, lb);
}

NSComparisonResult GWCompareNames(NSString *a, NSString *b)
{
  NSUInteger la = [a length], lb = [b length];
  NSComparisonResult result;
  unichar ca[StackName], cb[StackName];
  BOOL plain = NO;
  if (la <= StackName && lb <= StackName) {
    /* ASCII names, as nearly all are, fold on the stack: nothing is made. */
    [a getCharacters:ca range:NSMakeRange(0, la)];
    [b getCharacters:cb range:NSMakeRange(0, lb)];
    plain = FoldASCII(ca, la, NULL) && FoldASCII(cb, lb, NULL);
  }
  result = plain ? CompareFoldedCharacters(ca, la, cb, lb)
                 : GWCompareFoldedNames(GWFoldedName(a), GWFoldedName(b));
  /* Names that differ only in case or accents still need a stable order. */
  return result != NSOrderedSame ? result : [a compare:b];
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

/* Every order but the name's has a primary key that is one number per item,
 * smaller first in the key's natural direction (S-CORE-050): the rank of
 * the kind, of the owner's name or of the label's name in name order, the
 * time or the size negated (newest and largest first), folders before all
 * sizes.  A sort reads each item's number once and then compares numbers;
 * ranks stand for texts, so no text is compared twice. */
typedef struct {
  GWSortKey key;
  /* Owner ranks by user number, for the owners met so far. */
  unsigned owners[64];
  long long ownerRanks[64];
  NSUInteger ownerCount;
  BOOL ownersRanked;
  BOOL tooManyOwners;
  long long labelRanks[GWLabelOrange + 1];
  BOOL labelsRanked;
  /* Path -> size of what a folder holds, where a list shows those. */
  __unsafe_unretained NSDictionary *folderSizes;
} KeyMaker;

/* Folders come before files and, where their sizes are known, largest
 * first among themselves: their keys lie below those of every file. */
static const long long LargestSize = 0x3fffffffffffffffLL;

/* Ranks texts in name order; equal texts share a rank. */
static void RankTexts(NSArray *texts, long long *ranks)
{
  NSUInteger count = [texts count];
  NSMutableArray *order = [NSMutableArray arrayWithCapacity:count];
  for (NSUInteger i = 0; i < count; i++) {
    [order addObject:@(i)];
  }
  [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
    return GWCompareNames([texts objectAtIndex:[a unsignedIntegerValue]],
                          [texts objectAtIndex:[b unsignedIntegerValue]]);
  }];
  long long rank = 0;
  NSString *previous = nil;
  for (NSNumber *index in order) {
    NSString *text = [texts objectAtIndex:[index unsignedIntegerValue]];
    if (previous != nil && ![text isEqualToString:previous]) {
      rank++;
    }
    ranks[[index unsignedIntegerValue]] = rank;
    previous = text;
  }
}

static long long LabelRank(KeyMaker *maker, GWLabel label)
{
  if (label <= GWLabelNone || label > GWLabelOrange) {
    /* No label goes first. */
    return -1;
  }
  if (!maker->labelsRanked) {
    NSMutableArray *names = [NSMutableArray array];
    for (NSInteger each = GWLabelNone; each <= GWLabelOrange; each++) {
      [names addObject:LabelName((GWLabel)each)];
    }
    RankTexts(names, maker->labelRanks);
    maker->labelsRanked = YES;
  }
  return maker->labelRanks[label];
}

/* The owners of one folder are few; each account is looked up once. */
static BOOL OwnerRank(KeyMaker *maker, unsigned owner, long long *rank)
{
  for (NSUInteger i = 0; i < maker->ownerCount; i++) {
    if (maker->owners[i] == owner) {
      *rank = maker->ownerRanks[i];
      return maker->ownersRanked;
    }
  }
  if (maker->ownerCount < sizeof(maker->owners) / sizeof(*maker->owners)) {
    maker->owners[maker->ownerCount++] = owner;
    maker->ownersRanked = NO;
  }
  else {
    maker->tooManyOwners = YES;
  }
  return NO;
}

static void RankOwners(KeyMaker *maker)
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSUInteger i = 0; i < maker->ownerCount; i++) {
    [names addObject:GWOwnerName(maker->owners[i])];
  }
  RankTexts(names, maker->ownerRanks);
  maker->ownersRanked = YES;
}

/* The primary key of item; NO when it is an owner not ranked yet. */
static BOOL PrimaryKey(KeyMaker *maker, GWItem *item, long long *primary)
{
  switch (maker->key) {
    case GWSortByName:
      *primary = 0;
      return YES;
    case GWSortByKind:
      *primary = GWKindRank([item kindCode]);
      return YES;
    case GWSortByDateModified:
      *primary = -[item modificationSeconds];
      return YES;
    case GWSortByDateCreated:
      *primary = -[item creationSeconds];
      return YES;
    case GWSortBySize:
      if (maker->folderSizes != nil) {
        if (item.kind == GWItemKindFolder) {
          unsigned long long holds =
              [[maker->folderSizes objectForKey:item.path] unsignedLongLongValue];
          *primary =
              LLONG_MIN + (LargestSize - (long long)MIN(holds, (unsigned long long)LargestSize));
        }
        else {
          *primary = -(long long)MIN(item.size, (unsigned long long)LargestSize);
        }
        return YES;
      }
      *primary = item.kind == GWItemKindFolder ? LLONG_MIN : -(long long)MIN(item.size, LLONG_MAX);
      return YES;
    case GWSortByOwner:
      return OwnerRank(maker, [item ownerNumber], primary);
    case GWSortByLabel:
      *primary = LabelRank(maker, item.label);
      return YES;
  }
  *primary = 0;
  return YES;
}

static inline int CompareNumbers(long long a, long long b)
{
  return a == b ? 0 : (a < b ? -1 : 1);
}

NSComparisonResult GWCompareItems(GWItem *a, GWItem *b, GWSortKey key, BOOL ascending)
{
  KeyMaker maker = { .key = key };
  long long pa = 0, pb = 0;
  if (key == GWSortByName) {
    NSComparisonResult name = [a compareDisplayName:b];
    return ascending ? name : (NSComparisonResult)-name;
  }
  if (key == GWSortByOwner) {
    /* Two owners at most: ranked here. */
    OwnerRank(&maker, [a ownerNumber], &pa);
    OwnerRank(&maker, [b ownerNumber], &pb);
    RankOwners(&maker);
  }
  PrimaryKey(&maker, a, &pa);
  PrimaryKey(&maker, b, &pb);
  int primary = CompareNumbers(pa, pb);
  if (primary != 0) {
    return (NSComparisonResult)(ascending ? primary : -primary);
  }
  return [a compareDisplayName:b];
}

/* One item of a sort: its number and its folded name, read out once. */
typedef struct {
  __unsafe_unretained GWItem *item;
  const unichar *folded;
  long long primary;
  unsigned length;
} SortEntry;

typedef struct {
  BOOL byName;
  BOOL ascending;
} SortOrder;

/* GWCompareItems over prepared entries. */
static inline int CompareEntries(const SortEntry *a, const SortEntry *b, SortOrder order)
{
  if (a->primary != b->primary) {
    int primary = a->primary < b->primary ? -1 : 1;
    return order.ascending ? primary : -primary;
  }
  NSComparisonResult name = CompareFoldedCharacters(a->folded, a->length, b->folded, b->length);
  if (name == NSOrderedSame) {
    /* Names that differ only in case or accents: rare, so the shown names
     * are asked for here and not kept per entry. */
    name = [a->item.displayName compare:b->item.displayName];
  }
  /* The name is the primary key only when sorting by name. */
  return (order.byName && !order.ascending) ? -(int)name : (int)name;
}

/* A merge sort of our own: equal items keep their order, the comparison is
 * compiled in rather than called through a pointer, and no system's qsort
 * differs from another's. */
static void SortEntries(SortEntry *entries, SortEntry *scratch, NSUInteger count, SortOrder order)
{
  if (count < 12) {
    for (NSUInteger i = 1; i < count; i++) {
      SortEntry moving = entries[i];
      NSUInteger at = i;
      while (at > 0 && CompareEntries(&entries[at - 1], &moving, order) > 0) {
        entries[at] = entries[at - 1];
        at--;
      }
      entries[at] = moving;
    }
    return;
  }
  NSUInteger half = count / 2;
  SortEntries(entries, scratch, half, order);
  SortEntries(entries + half, scratch, count - half, order);
  if (CompareEntries(&entries[half - 1], &entries[half], order) <= 0) {
    return;
  }
  memcpy(scratch, entries, half * sizeof(SortEntry));
  NSUInteger left = 0, right = half, out = 0;
  while (left < half && right < count) {
    entries[out++] = CompareEntries(&entries[right], &scratch[left], order) < 0 ? entries[right++]
                                                                                : scratch[left++];
  }
  while (left < half) {
    entries[out++] = scratch[left++];
  }
}

BOOL GWSortKeyNeedsAttributes(GWSortKey key)
{
  return key == GWSortByDateModified || key == GWSortByDateCreated || key == GWSortBySize ||
         key == GWSortByOwner;
}

static NSMutableOrderedSet *AttributeOrderFolders;
static NSLock *AttributeOrderLock;
enum { AttributeOrderLimit = 128 };

static void PrepareAttributeOrders(void)
{
  static int once;
  if (__atomic_load_n(&once, __ATOMIC_SEQ_CST) == 2) {
    return;
  }
  @synchronized([GWItem class]) {
    if (once == 0) {
      AttributeOrderFolders = [[NSMutableOrderedSet alloc] init];
      AttributeOrderLock = [[NSLock alloc] init];
      __atomic_store_n(&once, 2, __ATOMIC_SEQ_CST);
    }
  }
}

void GWNoteAttributeOrderInFolder(NSString *path)
{
  if (path == nil) {
    return;
  }
  PrepareAttributeOrders();
  [AttributeOrderLock lock];
  if (![AttributeOrderFolders containsObject:path]) {
    if ([AttributeOrderFolders count] >= AttributeOrderLimit) {
      [AttributeOrderFolders removeObjectAtIndex:0];
    }
    [AttributeOrderFolders addObject:[path copy]];
  }
  [AttributeOrderLock unlock];
}

BOOL GWFolderHasAttributeOrder(NSString *path)
{
  if (path == nil) {
    return NO;
  }
  PrepareAttributeOrders();
  [AttributeOrderLock lock];
  BOOL has = [AttributeOrderFolders containsObject:path];
  [AttributeOrderLock unlock];
  return has;
}

/* One name of a first-screen search: its folded characters, and how many
 * of them are left when its extension is not shown. */
typedef struct {
  const unichar *folded;
  unsigned length;
  unsigned stem;
  unsigned index;
} FirstEntry;

static inline int CompareFirst(const FirstEntry *a, const FirstEntry *b)
{
  return (int)CompareFoldedCharacters(a->folded, a->length, b->folded, b->length);
}

/* Where the extension of the folded characters starts, as GWExtensionStart
 * has it; 0 for none. */
static unsigned StemOfFolded(const unichar *characters, NSUInteger length)
{
  if (length < 3) {
    return 0;
  }
  for (NSUInteger i = length - 1; i > 0; i--) {
    if (characters[i] == '.') {
      return i < length - 1 ? (unsigned)i : 0;
    }
    if (characters[i] == '/') {
      break;
    }
  }
  return 0;
}

NSArray *GWFirstItemsByName(NSArray *items, NSUInteger wanted, BOOL (^shows)(GWItem *item))
{
  NSUInteger count = [items count];
  if (wanted == 0 || count < 4 * wanted) {
    return nil;
  }
  /* A shown name is the name itself or the name short of its extension,
   * and the shorter one never comes after the longer.  So the item that
   * is number `wanted` by the whole names bounds the first screen from
   * above, and only the items whose short name is not behind it can be on
   * that screen: those few are tested and sorted as a listing does it,
   * and the ones not behind the bound are the start of the final order. */
  NSMutableData *entryData = [NSMutableData dataWithLength:count * sizeof(FirstEntry)];
  FirstEntry *entries = [entryData mutableBytes];
  NSMutableData *itemData = [NSMutableData dataWithLength:count * sizeof(id)];
  __unsafe_unretained id *objects = (__unsafe_unretained id *)[itemData mutableBytes];
  [items getObjects:objects range:NSMakeRange(0, count)];
  NSUInteger capacity = count * 24, used = 0;
  NSMutableData *characterData = [NSMutableData dataWithLength:capacity * sizeof(unichar)];
  for (NSUInteger i = 0; i < count; i++) {
    NSString *name = [(GWItem *)objects[i] name];
    NSUInteger length = [name length];
    NSString *foldedStem = nil;
    unichar probe[StackName];
    BOOL plain = NO;
    if (length <= StackName && length > 0) {
      [name getCharacters:probe range:NSMakeRange(0, length)];
      plain = probe[0] != '~' && FoldASCII(probe, length, NULL);
    }
    NSUInteger stem = 0;
    NSString *folded = nil;
    if (!plain) {
      /* Outside ASCII, or a name the toolkit reads as a home folder: both
       * forms the slow way, the short one behind the whole one. */
      NSUInteger start = GWExtensionStart(name);
      folded = GWFoldedName(name);
      foldedStem = start > 0 ? GWFoldedName([name substringToIndex:start]) : nil;
      length = [folded length] + [foldedStem length];
    }
    if (used + length > capacity) {
      capacity = MAX(capacity * 2, used + length);
      [characterData setLength:capacity * sizeof(unichar)];
    }
    unichar *characters = (unichar *)[characterData mutableBytes] + used;
    if (plain) {
      memcpy(characters, probe, length * sizeof(unichar));
      stem = StemOfFolded(characters, length);
      entries[i].length = (unsigned)length;
      entries[i].stem = stem > 0 ? (unsigned)stem : (unsigned)length;
    }
    else {
      NSUInteger whole = [folded length];
      [folded getCharacters:characters range:NSMakeRange(0, whole)];
      [foldedStem getCharacters:characters + whole range:NSMakeRange(0, [foldedStem length])];
      entries[i].length = (unsigned)whole;
      /* Marked by the top bit: the short form lies behind the whole one. */
      entries[i].stem =
          foldedStem != nil ? (unsigned)[foldedStem length] | 0x80000000u : (unsigned)whole;
    }
    entries[i].folded = (const unichar *)(uintptr_t)used;
    entries[i].index = (unsigned)i;
    used += length;
  }
  const unichar *base = [characterData bytes];
  for (NSUInteger i = 0; i < count; i++) {
    entries[i].folded = base + (uintptr_t)entries[i].folded;
  }
  /* The `wanted` smallest whole names, the largest of them on top of a
   * heap: most names are behind it and cost one comparison. */
  NSMutableData *heapData = [NSMutableData dataWithLength:wanted * sizeof(FirstEntry)];
  FirstEntry *heap = [heapData mutableBytes];
  NSUInteger held = 0;
  for (NSUInteger i = 0; i < count; i++) {
    if (held < wanted) {
      NSUInteger at = held++;
      heap[at] = entries[i];
      while (at > 0 && CompareFirst(&heap[(at - 1) / 2], &heap[at]) < 0) {
        FirstEntry swap = heap[at];
        heap[at] = heap[(at - 1) / 2];
        heap[(at - 1) / 2] = swap;
        at = (at - 1) / 2;
      }
      continue;
    }
    if (CompareFirst(&entries[i], &heap[0]) >= 0) {
      continue;
    }
    heap[0] = entries[i];
    NSUInteger at = 0;
    for (;;) {
      NSUInteger left = 2 * at + 1, right = left + 1, top = at;
      if (left < held && CompareFirst(&heap[left], &heap[top]) > 0) {
        top = left;
      }
      if (right < held && CompareFirst(&heap[right], &heap[top]) > 0) {
        top = right;
      }
      if (top == at) {
        break;
      }
      FirstEntry swap = heap[at];
      heap[at] = heap[top];
      heap[top] = swap;
      at = top;
    }
  }
  FirstEntry bound = heap[0];
  NSMutableArray *candidates = [NSMutableArray arrayWithCapacity:wanted + 64];
  for (NSUInteger i = 0; i < count; i++) {
    BOOL apart = (entries[i].stem & 0x80000000u) != 0;
    FirstEntry shortest = entries[i];
    if (apart) {
      shortest.folded += entries[i].length;
      shortest.length = entries[i].stem & 0x7fffffffu;
    }
    else {
      shortest.length = entries[i].stem;
    }
    if (CompareFirst(&shortest, &bound) <= 0) {
      GWItem *item = objects[i];
      if (shows == nil || shows(item)) {
        [candidates addObject:item];
      }
    }
  }
  NSArray *sorted = GWSortedItems(candidates, GWSortByName, YES);
  NSUInteger kept = [sorted count];
  unichar shown[StackName];
  while (kept > 0) {
    GWItem *item = [sorted objectAtIndex:kept - 1];
    NSUInteger length;
    NSString *name = [item sortNameLength:&length];
    FirstEntry last = { shown, (unsigned)length, 0, 0 };
    NSString *folded = nil;
    BOOL plain = length <= StackName;
    if (plain) {
      [name getCharacters:shown range:NSMakeRange(0, length)];
      plain = FoldASCII(shown, length, NULL);
    }
    NSMutableData *slow = nil;
    if (!plain) {
      folded = [item foldedDisplayName];
      slow = [NSMutableData dataWithLength:([folded length] + 1) * sizeof(unichar)];
      [folded getCharacters:[slow mutableBytes] range:NSMakeRange(0, [folded length])];
      last.folded = [slow bytes];
      last.length = (unsigned)[folded length];
    }
    if (CompareFirst(&last, &bound) <= 0) {
      break;
    }
    kept--;
  }
  if (kept == 0) {
    return nil;
  }
  return kept == [sorted count] ? sorted : [sorted subarrayWithRange:NSMakeRange(0, kept)];
}

NSArray *GWSortedItems(NSArray *items, GWSortKey key, BOOL ascending)
{
  return GWSortedItemsWithSizes(items, key, ascending, nil);
}

NSArray *GWSortedItemsWithSizes(NSArray *items, GWSortKey key, BOOL ascending,
                                NSDictionary *folderSizes)
{
  /* Decorate, sort, undecorate: what the order needs is read from each
   * item once (the item keeps what it read), the names are folded and
   * copied out once, and the comparisons that follow touch no object. */
  NSUInteger count = [items count];
  if (count < 2) {
    return [items copy];
  }
  NSMutableData *entryData = [NSMutableData dataWithLength:2 * count * sizeof(SortEntry)];
  SortEntry *entries = [entryData mutableBytes];
  NSMutableData *itemData = [NSMutableData dataWithLength:count * sizeof(id)];
  __unsafe_unretained id *objects = (__unsafe_unretained id *)[itemData mutableBytes];
  [items getObjects:objects range:NSMakeRange(0, count)];

  if (GWSortKeyNeedsAttributes(key) && count >= 64 && ![objects[0] attributesLoaded]) {
    /* Read here this once; the folder's next listings bring them along. */
    GWNoteAttributeOrderInFolder([(GWItem *)objects[0] folderPath]);
  }
  KeyMaker maker = { .key = key };
  maker.folderSizes = key == GWSortBySize && [folderSizes count] > 0 ? folderSizes : nil;
  BOOL ranked = YES;
  NSUInteger capacity = count * 24, used = 0;
  NSMutableData *characterData = [NSMutableData dataWithLength:capacity * sizeof(unichar)];
  for (NSUInteger i = 0; i < count; i++) {
    GWItem *item = objects[i];
    NSUInteger length;
    NSString *shown = [item sortNameLength:&length];
    if (used + length > capacity) {
      capacity = MAX(capacity * 2, used + length);
      [characterData setLength:capacity * sizeof(unichar)];
    }
    unichar *characters = (unichar *)[characterData mutableBytes] + used;
    [shown getCharacters:characters range:NSMakeRange(0, length)];
    if (!FoldASCII(characters, length, NULL)) {
      NSString *folded = [item foldedDisplayName];
      length = [folded length];
      if (used + length > capacity) {
        capacity = MAX(capacity * 2, used + length);
        [characterData setLength:capacity * sizeof(unichar)];
      }
      characters = (unichar *)[characterData mutableBytes] + used;
      [folded getCharacters:characters range:NSMakeRange(0, length)];
    }
    entries[i].item = item;
    /* The buffer may still move: its offset for now. */
    entries[i].folded = (const unichar *)(uintptr_t)used;
    entries[i].length = (unsigned)length;
    ranked = PrimaryKey(&maker, item, &entries[i].primary) && ranked;
    used += length;
  }
  if (maker.tooManyOwners) {
    /* More accounts than the table holds: pair by pair, as rare as it is. */
    return [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
      return GWCompareItems(a, b, key, ascending);
    }];
  }
  if (!ranked) {
    RankOwners(&maker);
  }
  const unichar *base = [characterData bytes];
  for (NSUInteger i = 0; i < count; i++) {
    entries[i].folded = base + (uintptr_t)entries[i].folded;
    if (!ranked) {
      PrimaryKey(&maker, entries[i].item, &entries[i].primary);
    }
  }
  SortOrder order = { key == GWSortByName, ascending };
  SortEntries(entries, entries + count, count, order);
  for (NSUInteger i = 0; i < count; i++) {
    objects[i] = entries[i].item;
  }
  return [NSArray arrayWithObjects:objects count:count];
}
