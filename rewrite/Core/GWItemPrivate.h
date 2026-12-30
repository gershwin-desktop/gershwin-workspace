/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Between the item, the listing, the sort and the folder model only; not
 * installed. */

#import "GWItem.h"

/* Name order pieces shared by the sort and the item's cached key. */
NSString *GWFoldedName(NSString *name);
NSComparisonResult GWCompareFoldedNames(NSString *a, NSString *b);
/* YES when name is its own folded form, so nothing need be kept for it. */
BOOL GWNameIsFolded(NSString *name);

/* The index of the period that starts name's extension, 0 for none. */
NSUInteger GWExtensionStart(NSString *name);

/* The text of a kind code and its place among all kinds in name order;
 * kinds with the same text share a rank (S-CORE-131). */
NSString *GWKindText(unsigned char code);
unsigned char GWKindRank(unsigned char code);
/* The account name of a user number, the number where there is none. */
NSString *GWOwnerName(unsigned owner);

/* The first items of the order by name, A to Z, when all of items were
 * sorted: at least wanted of them where that many are shown, each tested
 * with shows, in their final order (S-CORE-141).  Only these are tested and
 * read; the others are neither looked at nor sorted.  nil when items are
 * so few that sorting them all costs no more. */
NSArray *GWFirstItemsByName(NSArray *items, NSUInteger wanted, BOOL (^shows)(GWItem *item));

/* How often items went to the file system, for the tests that pin what a
 * listing, a hidden test or a sort may read (S-CORE-130).  Not exact when
 * several threads read at once. */
typedef struct {
  unsigned long flags;      /* reads of the information attribute */
  unsigned long sidecars;   /* looks for a "._" sidecar */
  unsigned long attributes; /* lstat calls */
  unsigned long headers;    /* files opened for their executable role */
  unsigned long classic;    /* files examined for their classic role */
  unsigned long folds;      /* names folded the slow way, through the toolkit */
  /* Of the reads of the information attribute, those that went to the
   * system: none after a folder's file system said it keeps no attributes. */
  unsigned long attributeCalls;
  unsigned long paths; /* path strings made for listed items */
} GWItemReadCounts;
extern GWItemReadCounts GWItemReads;

/* What the items of one listing share. */
@interface GWItemFolder : NSObject
- (instancetype)initWithPath:(NSString *)path device:(unsigned long long)device;
/* The folder holds the helper folders of classic files (".finf"). */
@property (nonatomic) BOOL hasClassicHelpers;
@end

@interface GWItem (GWPrivate)

/* An entry as the listing read it.  name is kept, not copied. */
- (instancetype)initInFolder:(GWItemFolder *)folder
                        name:(NSString *)name
                        kind:(GWItemKind)kind
                       inode:(unsigned long long)inode
                     dotName:(BOOL)dotName;
/* The listing saw a "._name" file beside the entry; before the items are
 * handed out. */
- (void)noteSidecarListed;
/* The name starts with a period. */
- (BOOL)hasDotName;
/* Made by a listing, which yields no name that is always hidden. */
- (BOOL)wasListed;

/* Name order of the displayed names (S-CORE-050). */
- (NSComparisonResult)compareDisplayName:(GWItem *)other;
/* The displayed name folded for name order; kept only where it differs
 * from the displayed name. */
- (NSString *)foldedDisplayName;

/* The string whose first *length characters are the displayed name: the
 * name itself (short of an extension that is hidden) or the launcher's
 * name.  Makes nothing, which a sort of every item needs. */
- (NSString *)sortNameLength:(NSUInteger *)length;

/* Sort keys as numbers, each from its tier (S-CORE-050). */
- (unsigned char)kindCode;
/* The file says another kind than the one its orders went by (S-CORE-132). */
- (BOOL)kindIsOutdated;
/* The same entry with everything this item has read, whose orders go by
 * the kind the file says.  Main thread. */
- (GWItem *)copyWithSettledKind;
/* Called, on whatever thread found it, with an item whose kind turned
 * out to be outdated; once per item. */
+ (void)setOutdatedKindHandler:(void (^)(GWItem *item))handler;
- (long long)modificationSeconds;
- (long long)creationSeconds;
- (unsigned)ownerNumber;

/* The flags tier was read; asking never reads. */
- (BOOL)flagsLoaded;
/* The entry carries a place for its icon in its own information (the
 * flags tier, so the read that tells a hidden entry tells this too). */
- (BOOL)hasOwnPosition;
/* The attributes tier was read; asking never reads. */
- (BOOL)attributesLoaded;
/* The folder the item is in, without making the item's path. */
- (NSString *)folderPath;

/* YES when a fresh item for the same entry shows that what this item has
 * read moved on since: the flags where it read those, content, size or
 * metadata where it read the attributes, or a sidecar that came or went.
 * Items nobody looked at cannot be stale, so they are not compared.  Reads
 * the same tiers of fresh. */
- (BOOL)isStaleComparedTo:(GWItem *)fresh;

/* YES when the entry's content was last written after date.  A file
 * renamed keeps its modification time; one made under a reused inode
 * number has a newer one. */
- (BOOL)wasModifiedAfter:(NSDate *)date;

/* Carries the decoration only the model knows (badge, cut) over to the
 * item that replaces this one. */
- (void)copyModelDecorationTo:(GWItem *)other;

@end
