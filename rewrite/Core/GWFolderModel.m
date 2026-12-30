/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderModel.h"
#import "GWAdministrator.h"
#import "GWAskWithin.h"
#import "GWEventsChangeSource.h"
#import "GWFileCopier.h"
#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWOperationQueue.h"
#import "GWPollingChangeSource.h"
#import "GWSettings.h"
#import "GWStallGuard.h"

#import <objc/runtime.h>

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* A burst of file operations lands in one batch (S-CORE-035): the change
 * source reports a burst once it is over, so the model gathers the reports
 * of one turn of the run loop (the source's and the application's own for
 * the same change) and looks at once.  Reports that keep coming are looked
 * at no more often than this, so a folder that never rests costs a few
 * looks a second, not one per report. */
static const NSTimeInterval GWCoalescingGap = 0.05;

/* More names than this in one report and the folder is read whole, off
 * the main thread, rather than entry by entry.  A copy into the folder
 * reports some hundreds of names per look; reading those costs less than
 * reading all the folder holds by then. */
static const NSUInteger GWNamedUpdateLimit = 1024;

/* The first screen of a big folder (S-CORE-141): this many items, more than
 * any window shows at once, are published as soon as their names are read,
 * before the rest of the folder is tested and sorted.  A folder of fewer
 * than four times as many entries is listed in one go: it is there about as
 * soon. */
static const NSUInteger GWFirstScreenItems = 1024;

/* From this many entries on the hidden test, one read per entry, is shared
 * with a second thread. */
static const NSUInteger GWSharedTestLimit = 8192;

/* The registry holds models weakly: a model lives only while someone
 * observes it or holds it.  (A weak map table is not reliable on every
 * GNUstep runtime, so the weak reference sits in a small box.) */
@interface GWModelBox : NSObject
@property (nonatomic, weak) GWFolderModel *model;
@end

@implementation GWModelBox
@end

#pragma mark - Comparing two states of a folder

/* Counted for the tests: see +placementComparisonCount. */
static NSUInteger PlacementComparisons;

static NSComparisonResult Compare(GWItem *a, GWItem *b, GWSortKey key, BOOL ascending)
{
  PlacementComparisons++;
  return GWCompareItems(a, b, key, ascending);
}

/* Where item is in items, which are in the order of key: a binary search,
 * then a look among the neighbors that compare equal.  An item whose place
 * no longer follows the order (a label set since the last sort) is still
 * found, by looking at every item. */
static NSUInteger IndexOfItem(NSArray *items, GWItem *item, GWSortKey key, BOOL ascending)
{
  NSUInteger count = [items count], low = 0, high = count;
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    GWItem *other = [items objectAtIndex:middle];
    if (other == item) {
      return middle;
    }
    NSComparisonResult order = Compare(other, item, key, ascending);
    if (order == NSOrderedSame) {
      for (NSUInteger i = middle; i-- > low;) {
        GWItem *near = [items objectAtIndex:i];
        if (near == item) {
          return i;
        }
        if (Compare(near, item, key, ascending) != NSOrderedSame) {
          break;
        }
      }
      for (NSUInteger i = middle + 1; i < high; i++) {
        GWItem *near = [items objectAtIndex:i];
        if (near == item) {
          return i;
        }
        if (Compare(near, item, key, ascending) != NSOrderedSame) {
          break;
        }
      }
      break;
    }
    if (order == NSOrderedAscending) {
      low = middle + 1;
    }
    else {
      high = middle;
    }
  }
  return [items indexOfObjectIdenticalTo:item];
}

/* Where item goes into items: after everything that is not behind it. */
static NSUInteger PlaceForItem(NSArray *items, GWItem *item, GWSortKey key, BOOL ascending)
{
  NSUInteger low = 0, high = [items count];
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    if (Compare([items objectAtIndex:middle], item, key, ascending) == NSOrderedDescending) {
      high = middle;
    }
    else {
      low = middle + 1;
    }
  }
  return low;
}

static NSHashTable *PointerSet(NSArray *objects)
{
  NSHashTable *set = [[NSHashTable alloc] initWithOptions:NSPointerFunctionsObjectPointerPersonality
                                                 capacity:[objects count]];
  for (id object in objects) {
    [set addObject:object];
  }
  return set;
}

/* What tells one state of a folder from the next, with the next state. */
@interface GWModelDiff : NSObject {
@public
  NSArray *_previous;
  NSArray *_items;
  NSMutableArray *_inserted;
  NSMutableArray *_removed;
  NSMutableArray *_changed;    /* the fresh items */
  NSMutableArray *_changedOld; /* the items they replace, in the same order */
  NSMutableArray *_renamedOld;
  NSMutableArray *_renamedNew;
  NSIndexSet *_removedIndexes;
  NSIndexSet *_insertedIndexes;
  BOOL _orderChanged;
  /* The items whose inode number a new file took: they go in a change of
   * their own, before this one, as the observers key their selection by
   * identity and would never see the identity go. */
  GWModelDiff *_first;
  /* When the folder had no items before, the lookup tables of the new
   * state, so the main thread does not build them. */
  NSMutableDictionary *_byName;
}
@end

@implementation GWModelDiff

- (instancetype)init
{
  self = [super init];
  _inserted = [NSMutableArray array];
  _removed = [NSMutableArray array];
  _changed = [NSMutableArray array];
  _changedOld = [NSMutableArray array];
  _renamedOld = [NSMutableArray array];
  _renamedNew = [NSMutableArray array];
  _removedIndexes = _insertedIndexes = [NSIndexSet indexSet];
  return self;
}

- (BOOL)isEmpty
{
  return [_inserted count] == 0 && [_removed count] == 0 && [_changed count] == 0 &&
         [_renamedNew count] == 0 && !_orderChanged;
}

@end

/* What a comparison starts from.  Read on any thread: everything in it is
 * a value that no longer changes. */
@interface GWModelState : NSObject {
@public
  NSArray *_items;
  NSDictionary *_byName;
  GWSortKey _sortKey;
  BOOL _ascending;
  NSDate *_listedAt;
}
@end

@implementation GWModelState
@end

/* Few enough changes that placing each one by the order costs less than
 * sorting the folder again. */
static BOOL IsSmallChange(NSUInteger changes, NSUInteger count)
{
  return changes <= 16 || changes * 8 < count;
}

/* Removes the items whose inode numbers were taken, as a state of its own. */
static GWModelDiff *DiffRemoving(NSArray *gone, GWModelState *state)
{
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
  for (GWItem *item in gone) {
    NSUInteger index = IndexOfItem(state->_items, item, state->_sortKey, state->_ascending);
    if (index != NSNotFound) {
      [indexes addIndex:index];
    }
  }
  NSMutableArray *kept = [state->_items mutableCopy];
  [kept removeObjectsAtIndexes:indexes];
  diff->_previous = state->_items;
  diff->_items = kept;
  diff->_removed = [gone mutableCopy];
  diff->_removedIndexes = indexes;
  diff->_insertedIndexes = [NSIndexSet indexSet];
  return diff;
}

/* Finishes diff, whose lists of inserted, removed, changed and renamed
 * items are made: the next items in order, where the removed ones were and
 * the inserted ones are, and whether the others changed their order.
 * resort asks for a new sort whatever the lists say (another order). */
static void OrderDiff(GWModelDiff *diff, GWModelState *state, BOOL resort)
{
  NSArray *old = state->_items;
  GWSortKey key = state->_sortKey;
  BOOL ascending = state->_ascending;
  NSMutableArray *pulled = [NSMutableArray arrayWithArray:diff->_removed];
  [pulled addObjectsFromArray:diff->_changedOld];
  [pulled addObjectsFromArray:diff->_renamedOld];
  NSMutableArray *added = [NSMutableArray arrayWithArray:diff->_inserted];
  [added addObjectsFromArray:diff->_changed];
  [added addObjectsFromArray:diff->_renamedNew];
  NSMutableArray *moved = [NSMutableArray arrayWithArray:diff->_changed];
  [moved addObjectsFromArray:diff->_renamedNew];
  diff->_previous = old;
  if (!resort && [pulled count] + [added count] == 0) {
    diff->_items = old;
    diff->_removedIndexes = diff->_insertedIndexes = [NSIndexSet indexSet];
    return;
  }

  if (!resort && IsSmallChange([pulled count] + [added count], [old count])) {
    /* Each item is taken out and put in by the order: nothing is done per
     * item of the folder but moving the references along. */
    NSMutableIndexSet *pulledIndexes = [NSMutableIndexSet indexSet];
    NSMutableIndexSet *removedIndexes = [NSMutableIndexSet indexSet];
    NSMutableArray *ranksBefore = [NSMutableArray array];
    NSUInteger removedCount = [diff->_removed count];
    NSMutableArray *oldIndexes = [NSMutableArray array];
    for (NSUInteger i = 0; i < [pulled count]; i++) {
      NSUInteger index = IndexOfItem(old, [pulled objectAtIndex:i], key, ascending);
      if (index == NSNotFound) {
        /* Not among the items: the lists do not describe this state. */
        resort = YES;
        break;
      }
      [pulledIndexes addIndex:index];
      [oldIndexes addObject:@(index)];
      if (i < removedCount) {
        [removedIndexes addIndex:index];
      }
    }
    if (!resort) {
      for (NSUInteger i = removedCount; i < [pulled count]; i++) {
        NSUInteger index = [[oldIndexes objectAtIndex:i] unsignedIntegerValue];
        [ranksBefore
            addObject:@(index - [removedIndexes countOfIndexesInRange:NSMakeRange(0, index)])];
      }
      NSMutableArray *next = [old mutableCopy];
      [next removeObjectsAtIndexes:pulledIndexes];
      /* In their own order, so that an item put in never moves one put in
       * before it. */
      NSArray *sortedAdded = GWSortedItems(added, key, ascending);
      NSMapTable *places =
          [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
                                    valueOptions:NSPointerFunctionsStrongMemory
                                        capacity:[added count]];
      NSUInteger shift = 0;
      NSMutableArray *slots = [NSMutableArray arrayWithCapacity:[sortedAdded count]];
      for (GWItem *item in sortedAdded) {
        [slots addObject:@(PlaceForItem(next, item, key, ascending))];
      }
      for (NSUInteger i = 0; i < [sortedAdded count]; i++) {
        GWItem *item = [sortedAdded objectAtIndex:i];
        NSUInteger place = [[slots objectAtIndex:i] unsignedIntegerValue] + shift++;
        [next insertObject:item atIndex:place];
        [places setObject:@(place) forKey:item];
      }
      /* The inserted and the removed items in the order of their places,
       * as the index sets name them. */
      NSMutableIndexSet *insertedIndexes = [NSMutableIndexSet indexSet];
      NSHashTable *insertedSet = PointerSet(diff->_inserted);
      [diff->_inserted removeAllObjects];
      for (GWItem *item in sortedAdded) {
        if ([insertedSet containsObject:item]) {
          [insertedIndexes addIndex:[[places objectForKey:item] unsignedIntegerValue]];
          [diff->_inserted addObject:item];
        }
      }
      [diff->_removed removeAllObjects];
      [removedIndexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        [diff->_removed addObject:[old objectAtIndex:index]];
      }];
      BOOL orderChanged = NO;
      for (NSUInteger i = 0; i < [moved count]; i++) {
        NSUInteger place = [[places objectForKey:[moved objectAtIndex:i]] unsignedIntegerValue];
        NSUInteger rank = place - [insertedIndexes countOfIndexesInRange:NSMakeRange(0, place)];
        if (rank != [[ranksBefore objectAtIndex:i] unsignedIntegerValue]) {
          orderChanged = YES;
          break;
        }
      }
      /* Handed out as the model's items: a value that no longer changes. */
      diff->_items = [next copy];
      diff->_removedIndexes = removedIndexes;
      diff->_insertedIndexes = insertedIndexes;
      diff->_orderChanged = orderChanged;
      return;
    }
  }

  /* Many changes, or another order: one sort of everything. */
  NSHashTable *pulledSet = PointerSet(pulled);
  NSHashTable *removedSet = PointerSet(diff->_removed);
  NSMutableArray *all = [NSMutableArray arrayWithCapacity:[old count] + [added count]];
  NSMutableIndexSet *removedIndexes = [NSMutableIndexSet indexSet];
  NSMutableArray *removedInOrder = [NSMutableArray arrayWithCapacity:[diff->_removed count]];
  NSMutableArray *insertedInOrder = [NSMutableArray arrayWithCapacity:[diff->_inserted count]];
  NSUInteger position = 0;
  for (GWItem *item in old) {
    if ([pulledSet count] == 0 || ![pulledSet containsObject:item]) {
      [all addObject:item];
    }
    else if ([removedSet containsObject:item]) {
      [removedIndexes addIndex:position];
      [removedInOrder addObject:item];
    }
    position++;
  }
  [all addObjectsFromArray:added];
  NSArray *next = GWSortedItems(all, key, ascending);
  NSHashTable *insertedSet = PointerSet(diff->_inserted);
  NSMutableIndexSet *insertedIndexes = [NSMutableIndexSet indexSet];
  /* Whether the items both states share are in another order: the old
   * items that stay, each as what it is now, against the next ones. */
  NSMapTable *successors =
      [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
                                valueOptions:NSPointerFunctionsObjectPointerPersonality
                                    capacity:[moved count]];
  NSUInteger changedCount = [diff->_changed count];
  for (NSUInteger i = 0; i < [moved count]; i++) {
    GWItem *before = i < changedCount ? [diff->_changedOld objectAtIndex:i]
                                      : [diff->_renamedOld objectAtIndex:i - changedCount];
    [successors setObject:[moved objectAtIndex:i] forKey:before];
  }
  BOOL orderChanged = NO;
  NSUInteger at = 0, oldCount = [old count];
  position = 0;
  for (GWItem *item in next) {
    if ([insertedSet count] > 0 && [insertedSet containsObject:item]) {
      [insertedIndexes addIndex:position++];
      [insertedInOrder addObject:item];
      continue;
    }
    position++;
    if (orderChanged) {
      continue;
    }
    while (at < oldCount && [removedSet count] > 0 &&
           [removedSet containsObject:[old objectAtIndex:at]]) {
      at++;
    }
    GWItem *before = at < oldCount ? [old objectAtIndex:at] : nil;
    at++;
    if (before != item && [successors objectForKey:before] != item) {
      orderChanged = YES;
    }
  }
  diff->_items = next;
  diff->_removed = removedInOrder;
  diff->_inserted = insertedInOrder;
  diff->_removedIndexes = removedIndexes;
  diff->_insertedIndexes = insertedIndexes;
  diff->_orderChanged = orderChanged;
}

/* Pairs what went with what came under the same identity: a rename, not
 * two events, unless the entry was written after the last listing saw the
 * old one: then the old file went and the system gave its inode number to
 * a new one, which must not inherit its selection, place or decoration.
 * Returns the state the rest of the comparison starts from. */
static GWModelState *PairRenames(GWModelDiff *diff, GWModelState *state)
{
  if ([diff->_removed count] == 0 || [diff->_inserted count] == 0) {
    return state;
  }
  NSMutableDictionary *removedByIdentity = [NSMutableDictionary dictionary];
  for (GWItem *old in diff->_removed) {
    [removedByIdentity setObject:old forKey:old.identity];
  }
  NSMutableArray *replaced = [NSMutableArray array];
  NSMutableArray *inserted = [NSMutableArray array];
  for (GWItem *item in diff->_inserted) {
    GWItem *before = [removedByIdentity objectForKey:item.identity];
    if (before == nil) {
      [inserted addObject:item];
      continue;
    }
    [removedByIdentity removeObjectForKey:before.identity];
    [diff->_removed removeObjectIdenticalTo:before];
    if (state->_listedAt != nil && [item wasModifiedAfter:state->_listedAt]) {
      [replaced addObject:before];
      [inserted addObject:item];
    }
    else {
      [before copyModelDecorationTo:item];
      [diff->_renamedOld addObject:before];
      [diff->_renamedNew addObject:item];
    }
  }
  diff->_inserted = inserted;
  if ([replaced count] == 0) {
    return state;
  }
  diff->_first = DiffRemoving(replaced, state);
  GWModelState *after = [[GWModelState alloc] init];
  after->_items = diff->_first->_items;
  after->_byName = state->_byName;
  after->_sortKey = state->_sortKey;
  after->_ascending = state->_ascending;
  after->_listedAt = state->_listedAt;
  return after;
}

/* Compares a whole listing with state.  shown are the fresh items the
 * folder shows now; hints are names that count as changed whatever the
 * comparison finds.  entries, when given, maps every listed name to its
 * fresh item; an entry that did not change gets the item the model
 * already has, so that a folder is not kept twice. */
/* The lookup tables of the state diff leads to, made where the diff is. */
static void MakeTables(GWModelDiff *diff)
{
  NSUInteger count = [diff->_items count];
  diff->_byName = [NSMutableDictionary dictionaryWithCapacity:count];
  for (GWItem *item in diff->_items) {
    [diff->_byName setObject:item forKey:item.name];
  }
}

/* tables asks for the lookup tables of the new state whatever the old one
 * held: the caller knows that the model takes the diff as it is. */
static GWModelDiff *DiffOfListing(NSArray *shown, NSSet *hints, GWModelState *state,
                                  NSMutableDictionary *entries, BOOL resort, BOOL tables)
{
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  NSDictionary *byName = state->_byName;
  BOOL hinted = [hints count] > 0;
  NSUInteger matches = 0;
  NSHashTable *matched =
      [[NSHashTable alloc] initWithOptions:NSPointerFunctionsObjectPointerPersonality
                                  capacity:[byName count] > 0 ? [shown count] : 0];
  for (GWItem *fresh in shown) {
    GWItem *old = [byName count] > 0 ? [byName objectForKey:fresh.name] : nil;
    if (old == nil || ![old.identity isEqual:fresh.identity]) {
      [diff->_inserted addObject:fresh];
      continue;
    }
    [matched addObject:old];
    matches++;
    if (old == fresh) {
      continue;
    }
    if ((hinted && [hints containsObject:fresh.name]) || [old isStaleComparedTo:fresh]) {
      [old copyModelDecorationTo:fresh];
      [diff->_changed addObject:fresh];
      [diff->_changedOld addObject:old];
    }
    else if (entries != nil) {
      /* Under the name object the model already holds: setting alone would
       * keep the key just read, fifty thousand small strings that outlive
       * the listing among whatever else is allocated meanwhile, and the
       * memory around them could not be given back. */
      [entries removeObjectForKey:old.name];
      [entries setObject:old forKey:old.name];
    }
  }
  if (matches < [state->_items count]) {
    for (GWItem *old in state->_items) {
      if (![matched containsObject:old]) {
        [diff->_removed addObject:old];
      }
    }
  }
  BOOL fromNothing = [state->_items count] == 0;
  state = PairRenames(diff, state);
  OrderDiff(diff, state, resort);
  if (fromNothing || tables) {
    MakeTables(diff);
  }
  return diff;
}

/* The diff that shows items, the first of a folder in its final order, in
 * a model that shows nothing (S-CORE-141). */
static GWModelDiff *DiffOfFirstItems(NSArray *items, GWModelState *state)
{
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  diff->_previous = state->_items;
  diff->_items = items;
  diff->_inserted = [items mutableCopy];
  diff->_insertedIndexes = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [items count])];
  MakeTables(diff);
  return diff;
}

/* diff leads from the first items of a folder to all of them; the same
 * from a model that never showed the first ones.  nil when diff does more
 * than add items, which only a new comparison can tell from nothing. */
static GWModelDiff *DiffFromNothing(GWModelDiff *diff, GWModelState *state)
{
  if ([diff->_removed count] > 0 || [diff->_changed count] > 0 || [diff->_renamedNew count] > 0 ||
      diff->_orderChanged || diff->_first != nil || diff->_byName == nil) {
    return nil;
  }
  GWModelDiff *whole = [[GWModelDiff alloc] init];
  whole->_previous = state->_items;
  whole->_items = diff->_items;
  whole->_inserted = [diff->_items mutableCopy];
  whole->_insertedIndexes =
      [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [diff->_items count])];
  whole->_byName = diff->_byName;
  return whole;
}

/* Compares only the entries a report named with state.  named maps each
 * name to the fresh item the folder shows under it now, or to NSNull when
 * it shows none.  byIdentity gives the model's table of the items it has,
 * asked for only when an item came.
 * nil when the names alone do not tell what happened: an item came whose
 * identity the folder already has under a name the report left out (the
 * other half of a rename, or a second name of one file). */
static GWModelDiff *DiffOfNamedEntries(NSDictionary *named, GWModelState *state,
                                       NSDictionary * (^byIdentity)(void))
{
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  for (NSString *name in named) {
    id fresh = [named objectForKey:name];
    GWItem *old = [state->_byName objectForKey:name];
    if (fresh == [NSNull null]) {
      if (old != nil) {
        [diff->_removed addObject:old];
      }
    }
    else if (old != nil && [old.identity isEqual:[fresh identity]]) {
      [old copyModelDecorationTo:fresh];
      [diff->_changed addObject:fresh];
      [diff->_changedOld addObject:old];
    }
    else {
      GWItem *holder = [byIdentity() objectForKey:[fresh identity]];
      if (holder != nil && [named objectForKey:holder.name] == nil) {
        return nil;
      }
      if (old != nil) {
        [diff->_removed addObject:old];
      }
      [diff->_inserted addObject:fresh];
    }
  }
  state = PairRenames(diff, state);
  OrderDiff(diff, state, NO);
  return diff;
}

/* How long the main thread waits for a listing before it goes on: enough
 * for a local folder, short of what a user notices. */
static NSTimeInterval GWListingWait = 0.05;
/* (Tests) How long a listing rests after it handed over its first screen. */
static NSTimeInterval FirstScreenPause;

/* One listing, made on a thread of its own and taken once on the main one. */
@interface GWListingJob : NSObject {
@public
  NSCondition *_condition;
  NSString *_path;
  NSDate *_started; /* every entry listed was there by then */
  NSUInteger _generation;
  GWHiddenPolicy *_policy;
  GWSortKey _sortKey;
  BOOL _done, _taken;
  BOOL _readable; /* the folder could be read */
  NSSet *_hiddenNames;
  /* A whole listing: what the model was when it started, every entry by
   * name and what tells the listing from that state. */
  GWModelState *_state;
  NSUInteger _stateVersion;
  NSSet *_hints;
  NSMutableDictionary *_entriesByName;
  GWModelDiff *_diff;
  /* A look at named entries only: the names, and for each the item that
   * is there now and the item the folder shows, or NSNull. */
  NSSet *_names;
  NSMutableDictionary *_namedEntries;
  NSMutableDictionary *_namedShown;
  BOOL _needsListing; /* the names alone cannot tell */
  BOOL _writable;
  BOOL _takesItems;
  NSArray *_stamp;
  BOOL _denied;
  /* The first listing of a folder a window shows: the first screen is
   * handed over as _firstDiff before the rest is read (S-CORE-141), and
   * _diff then leads on from it.  _firstTaken (main thread) says the model
   * showed it. */
  BOOL _wantsFirst;
  GWModelDiff *_firstDiff;
  BOOL _firstTaken;
  __weak GWFolderModel *_model;
}
@end

@interface GWFolderModel ()
- (void)takeFirstItems:(GWListingJob *)job;
@end

@implementation GWListingJob

- (void)firstItemsReady
{
  [_model takeFirstItems:self];
}

@end

static NSMutableDictionary *LiveModels; /* path -> GWModelBox */
/* Items whose file says another kind than their order went by, until the
 * main thread replaces them (S-CORE-132). */
static NSLock *OutdatedLock;
static NSMutableArray *Outdated;
static id<GWChangeSource> ChangeSource;

static GWFolderModel *RegisteredModel(NSString *path)
{
  return [(GWModelBox *)[LiveModels objectForKey:path] model];
}

static void Register(GWFolderModel *model, NSString *path)
{
  GWModelBox *box = [[GWModelBox alloc] init];
  box.model = model;
  [LiveModels setObject:box forKey:path];
}

/* Whether a descriptor held on a folder of this device keeps a volume from
 * being unmounted.  The system disk and the home folder's disk cannot go. */
static BOOL CanBeUnmounted(dev_t device)
{
  struct stat other;
  if (stat("/", &other) == 0 && other.st_dev == device) {
    return NO;
  }
  return stat([NSHomeDirectory() fileSystemRepresentation], &other) != 0 || other.st_dev != device;
}

/* Every model still alive; boxes of models that are gone are dropped. */
static NSArray *AllLiveModels(void)
{
  NSMutableArray *models = [NSMutableArray array];
  for (NSString *path in [LiveModels allKeys]) {
    GWFolderModel *model = RegisteredModel(path);
    if (model != nil) {
      [models addObject:model];
    }
    else {
      [LiveModels removeObjectForKey:path];
    }
  }
  return models;
}

static BOOL FolderIsWritable(NSString *path)
{
  return access([path fileSystemRepresentation], W_OK) == 0;
}

/* The times a folder's entries moved last: an entry added, removed or
 * renamed changes both.  nil when the folder cannot be looked at. */
static NSArray *FolderStamp(const struct stat *info)
{
#if defined(__linux__)
  struct timespec modified = info->st_mtim, changed = info->st_ctim;
#else
  struct timespec modified = info->st_mtimespec, changed = info->st_ctimespec;
#endif
  return @[
    @((long long)modified.tv_sec), @((long)modified.tv_nsec), @((long long)changed.tv_sec),
    @((long)changed.tv_nsec)
  ];
}

/* Everything a listing reads from the folder: the entries (NSNull when it
 * cannot be read), the names it hides, whether it is writable, whether it
 * takes items, the folder's stamp from before the entries were read and
 * whether it is there but this user may not read it.  One unit, so it can
 * be read on any thread. */
static NSArray *ReadFolder(NSString *path)
{
  struct stat info;
  BOOL stamped = stat([path fileSystemRepresentation], &info) == 0;
  NSArray *entries = [GWFolderListing itemsInFolder:path];
  BOOL denied = entries == nil && stamped && (errno == EACCES || errno == EPERM);
  return @[
    entries ?: [NSNull null], [NSSet setWithArray:[GWHiddenPolicy hiddenNamesInFolder:path]],
    @(FolderIsWritable(path)), @(GWFolderTakesItems(path)),
    stamped ? FolderStamp(&info) : (id)[NSNull null], @(denied)
  ];
}

static NSMutableArray *ShownInRange(NSArray *entries, NSRange range, GWHiddenPolicy *policy,
                                    NSSet *hidden)
{
  NSMutableArray *shown = [NSMutableArray arrayWithCapacity:range.length];
  for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
    GWItem *item = [entries objectAtIndex:i];
    if ([policy showsItem:item folderHiddenNames:hidden]) {
      [shown addObject:item];
    }
  }
  return shown;
}

/* The fresh items of entries that policy shows, in the order of entries.
 * The test reads each entry's flags, which is most of what a listing costs
 * (S-CORE-130): on a worker thread the entries of a big folder are shared
 * with a second thread, so the listing lands in about half the time. */
static NSMutableArray *ShownAmong(NSArray *entries, GWHiddenPolicy *policy, NSSet *hidden)
{
  NSUInteger count = [entries count];
  if (count < GWSharedTestLimit || [NSThread isMainThread]) {
    return ShownInRange(entries, NSMakeRange(0, count), policy, hidden);
  }
  NSUInteger half = count / 2;
  NSCondition *condition = [[NSCondition alloc] init];
  __block NSMutableArray *behind = nil;
  GWDetach(
      ^{
        NSMutableArray *found =
            ShownInRange(entries, NSMakeRange(half, count - half), policy, hidden);
        [condition lock];
        behind = found;
        [condition signal];
        [condition unlock];
      },
      nil);
  NSMutableArray *shown = ShownInRange(entries, NSMakeRange(0, half), policy, hidden);
  [condition lock];
  while (behind == nil) {
    [condition wait];
  }
  [condition unlock];
  [shown addObjectsFromArray:behind];
  return shown;
}

static NSUInteger ListingCount;
static NSUInteger NamedUpdateCount;

/* Runs on a worker thread: reads the folder and works out what tells it
 * from the state the model had, so the main thread only takes the result. */
static void ReadListing(GWListingJob *job)
{
  @autoreleasepool {
    NSDate *started = [NSDate date];
    NSArray *read = ReadFolder(job->_path);
    id entries = [read objectAtIndex:0];
    NSSet *hidden = [read objectAtIndex:1];
    NSMutableDictionary *byName = nil;
    GWModelDiff *diff = nil;
    if (entries != [NSNull null]) {
      GWModelState *state = job->_state;
      GWHiddenPolicy *policy = job->_policy;
      NSArray *first = job->_wantsFirst ? GWFirstItemsByName(entries, GWFirstScreenItems,
                                                             ^BOOL(GWItem *item) {
                                                               return [policy showsItem:item
                                                                      folderHiddenNames:hidden];
                                                             })
                                        : nil;
      if ([first count] > 0) {
        /* The window has its first screen while the rest is looked at. */
        GWModelDiff *firstDiff = DiffOfFirstItems(first, state);
        NSMutableDictionary *firstByName =
            [NSMutableDictionary dictionaryWithCapacity:[first count]];
        for (GWItem *item in first) {
          [firstByName setObject:item forKey:item.name];
        }
        GWModelState *after = [[GWModelState alloc] init];
        after->_items = first;
        after->_byName = firstByName;
        after->_sortKey = state->_sortKey;
        after->_ascending = state->_ascending;
        after->_listedAt = state->_listedAt;
        [job->_condition lock];
        job->_firstDiff = firstDiff;
        [job->_condition signal];
        [job->_condition unlock];
        [job performSelectorOnMainThread:@selector(firstItemsReady)
                              withObject:nil
                           waitUntilDone:NO];
        state = after;
        if (FirstScreenPause > 0) {
          [NSThread sleepForTimeInterval:FirstScreenPause];
        }
      }
      byName = [NSMutableDictionary dictionaryWithCapacity:[entries count]];
      for (GWItem *item in entries) {
        [byName setObject:item forKey:item.name];
      }
      diff = DiffOfListing(ShownAmong(entries, policy, hidden), job->_hints, state, byName, NO,
                           state != job->_state);
      /* A listing reads no attributes of an entry (S-CORE-130): a view asks
       * them of the rows near its viewport, through the decoration queue.
       * They are read here, off the main thread, only where something is
       * known to want them of every item: the few items that came or
       * changed in a folder already shown (a view places them in its order),
       * a folder some view orders by date, size or owner, and a volume that
       * may stall, which the main thread must never ask. */
      if ([job->_state->_items count] > 0 || GWFolderHasAttributeOrder(job->_path) ||
          [GWStallGuard mayStallAtPath:job->_path]) {
        for (NSArray *list in @[ diff->_inserted, diff->_changed ]) {
          for (GWItem *item in list) {
            (void)[item modificationSeconds];
          }
        }
      }
    }
    BOOL writable = [[read objectAtIndex:2] boolValue];
    BOOL takesItems = [[read objectAtIndex:3] boolValue];
    id stamp = [read objectAtIndex:4];
    BOOL denied = [[read objectAtIndex:5] boolValue];
    [job->_condition lock];
    job->_stamp = stamp == [NSNull null] ? nil : stamp;
    job->_denied = denied;
    job->_started = started;
    job->_readable = entries != [NSNull null];
    job->_entriesByName = byName;
    job->_diff = diff;
    job->_hiddenNames = hidden;
    job->_writable = writable;
    job->_takesItems = takesItems;
    job->_done = YES;
    [job->_condition signal];
    [job->_condition unlock];
  }
}

static GWItemKind KindOfMode(mode_t mode)
{
  return S_ISDIR(mode)   ? GWItemKindFolder
         : S_ISREG(mode) ? GWItemKindFile
         : S_ISLNK(mode) ? GWItemKindSymbolicLink
                         : GWItemKindOther;
}

/* Runs on a worker thread: looks only at the entries a report named, so a
 * change of one file in a folder of ten thousand costs one look, not a
 * listing.  What a listing would tell differently is left to a listing:
 * a folder that cannot be looked at, and an entry on another device (a
 * mount point, whose listed identity is not the one it shows itself). */
static void ReadNamedEntries(GWListingJob *job)
{
  @autoreleasepool {
    NSDate *started = [NSDate date];
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    NSMutableDictionary *shown = [NSMutableDictionary dictionary];
    struct stat folder;
    BOOL needsListing = stat([job->_path fileSystemRepresentation], &folder) != 0;
    for (NSString *name in needsListing ? nil : job->_names) {
      struct stat st;
      NSString *path = [job->_path stringByAppendingPathComponent:name];
      if (lstat([path fileSystemRepresentation], &st) != 0) {
        if (errno != ENOENT) {
          needsListing = YES;
          break;
        }
        [entries setObject:[NSNull null] forKey:name];
        [shown setObject:[NSNull null] forKey:name];
        continue;
      }
      if (st.st_dev != folder.st_dev) {
        needsListing = YES;
        break;
      }
      GWItemIdentity *identity = [GWItemIdentity identityWithDevice:(unsigned long long)st.st_dev
                                                              inode:(unsigned long long)st.st_ino];
      GWItem *item = [[GWItem alloc] initWithFolder:job->_path
                                               name:name
                                               kind:KindOfMode(st.st_mode)
                                           identity:identity];
      [entries setObject:item forKey:name];
      BOOL shows = [job->_policy showsItem:item folderHiddenNames:job->_hiddenNames];
      [shown setObject:shows ? item : (id)[NSNull null] forKey:name];
      if (shows) {
        /* What placing the item in the order and telling a rename from a
         * reused inode number read of it is read here. */
        (void)[item wasModifiedAfter:started];
        (void)GWCompareItems(item, item, job->_sortKey, YES);
      }
    }
    [job->_condition lock];
    job->_stamp = needsListing ? nil : FolderStamp(&folder);
    job->_started = started;
    job->_namedEntries = entries;
    job->_namedShown = shown;
    job->_needsListing = needsListing;
    job->_done = YES;
    [job->_condition signal];
    [job->_condition unlock];
  }
}

@interface GWFolderModel ()
- (void)folderUnreadable;
@end

/* What the model says of an array it hands out as its items: views are
 * given the array, not the model. */
@interface GWItemsNote : NSObject {
@public
  GWSortKey _sortKey;
  BOOL _ascending;
  BOOL _partial;
}
@end

@implementation GWItemsNote
@end

static const char ItemsNoteKey;

@implementation GWFolderModel {
  NSMutableDictionary *_entriesByName; /* every listed item, hidden or not */
  NSSet *_folderHiddenNames;
  GWHiddenPolicy *_policy;
  /* The shown items by name and by identity, kept up with every change by
   * touching only what changed. */
  NSMutableDictionary *_itemsByName;
  NSMutableDictionary *_itemsByIdentity;
  /* A listing being compared on its thread reads _itemsByName as it was
   * when the listing started: while one does, a change goes to a copy. */
  BOOL _namesShared;
  NSUInteger _statesOut;
  /* Counts what a comparison depends on: the items, the order and the
   * hidden policy.  A comparison made of an older state is made again. */
  NSUInteger _stateVersion;
  NSHashTable *_observers;
  GWFolderModel *_keepAlive; /* a model lives while somebody observes it */
  id _watchToken;
  int _folderDescriptor;
  dev_t _device; /* the watched folder's identity */
  ino_t _inode;
  NSMutableSet *_pendingNames;
  BOOL _pendingWhole; /* a report named nothing: the whole folder is compared */
  BOOL _flushScheduled;
  double _lastFlush;
  BOOL _vanished;
  NSMutableDictionary *_expectedPositions;
  /* (T-036) Listings read off the main thread carry the generation they
   * were started in; any later listing makes them stale (S-CORE-047). */
  NSUInteger _generation;
  NSMutableSet *_hintsInFlight;
  /* When the listing the items come from started: every item was there
   * by then. */
  NSDate *_listedAt;
  /* Listed in this turn of the run loop, so nothing can have been missed
   * yet: the first observer of a model just made needs no second listing
   * of what may be tens of thousands of entries. */
  BOOL _listedThisTurn;
  /* The folder's volume did not answer (GWStallGuard): the model shows
   * what it had, and lists and watches again once the volume answers. */
  BOOL _awaitingVolume;
  BOOL _loaded;  /* a listing has landed */
  BOOL _watches; /* observed, so to be watched once the folder answers */
  /* The folder's stamp when the listing the items come from read it: a
   * watch that starts later compares it, so a change in between is not
   * lost. */
  NSArray *_listedStamp;
  /* A report came while a listing was being read; it is listed again once
   * that one lands, with these names as hints. */
  BOOL _relistWhenDone;
  NSMutableSet *_deferredHints;
  BOOL _deferredWhole;
  /* Some item may be marked busy: only then is there anything to clear
   * when the busy items change. */
  BOOL _mayHaveBusyItems;
  /* The items are the first of a listing still being read (S-CORE-141). */
  BOOL _partial;
  /* Made for a window, which shows a first screen before the rest. */
  BOOL _showsFirst;
}

/* Listings still being read, and reports still waiting out their
 * coalescing delay; touched on the main thread only. */
static NSUInteger LoadsInFlight;
/* The end of the turn that listed a model is noted once for all models. */
static BOOL AgeingScheduled;

@synthesize items = _items;

#pragma mark - Registry

+ (void)initialize
{
  if (self != [GWFolderModel class]) {
    return;
  }
  LiveModels = [NSMutableDictionary dictionary];
  OutdatedLock = [[NSLock alloc] init];
  [GWItem setOutdatedKindHandler:^(GWItem *item) {
    [OutdatedLock lock];
    BOOL first = Outdated == nil;
    if (first) {
      Outdated = [NSMutableArray array];
    }
    [Outdated addObject:item];
    [OutdatedLock unlock];
    if (first) {
      [GWFolderModel performSelectorOnMainThread:@selector(settleOutdatedKinds)
                                      withObject:nil
                                   waitUntilDone:NO];
    }
  }];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(settingsChanged:)
                 name:GWSettingsDidChangeNotification
               object:[GWSettings sharedSettings]];
  [center addObserver:self
             selector:@selector(cutSetChanged:)
                 name:GWCutSetDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(busyItemsChanged:)
                 name:GWOperationBusyItemsDidChangeNotification
               object:nil];
}

+ (instancetype)modelForPath:(NSString *)path
{
  return [self modelForPath:path waits:YES];
}

+ (instancetype)modelShownForPath:(NSString *)path
{
  return [self modelForPath:path waits:NO];
}

+ (instancetype)modelForPath:(NSString *)path waits:(BOOL)waits
{
  NSString *key = [path stringByStandardizingPath];
  GWFolderModel *model = RegisteredModel(key);
  if (model == nil) {
    model = [[self alloc] initWithPath:key waits:waits];
    Register(model, key);
  }
  return model;
}

+ (void)noteChangedNames:(NSSet *)names inFolder:(NSString *)folder
{
  [RegisteredModel([folder stringByStandardizingPath]) sourceReported:names];
}

+ (void)setChangeSource:(id<GWChangeSource>)source
{
  ChangeSource = source;
}

+ (id<GWChangeSource>)changeSource
{
  if (ChangeSource == nil) {
    ChangeSource = [GWEventsChangeSource isAvailable] ? [[GWEventsChangeSource alloc] init]
                                                       : [[GWPollingChangeSource alloc] init];
  }
  return ChangeSource;
}

+ (void)settingsChanged:(NSNotification *)note
{
  if (![[note.userInfo objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupHiddenFiles]) {
    return;
  }
  GWHiddenPolicy *policy = [GWHiddenPolicy currentPolicy];
  for (GWFolderModel *model in AllLiveModels()) {
    [model applyHiddenPolicy:policy];
  }
}

+ (void)cutSetChanged:(NSNotification *)note
{
  NSSet *paths = [note.userInfo objectForKey:GWCutSetPathsKey];
  for (GWFolderModel *model in AllLiveModels()) {
    [model cutStateChangedForPaths:paths];
  }
}

+ (void)busyItemsChanged:(NSNotification *)note
{
  for (GWFolderModel *model in AllLiveModels()) {
    [model busyStateChanged];
  }
}

#pragma mark - Life cycle

- (instancetype)initWithPath:(NSString *)path waits:(BOOL)waits
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
    _folderDescriptor = -1;
    _observers = [NSHashTable weakObjectsHashTable];
    _expectedPositions = [NSMutableDictionary dictionary];
    _policy = [GWHiddenPolicy currentPolicy];
    _sortKey = [[GWSettings sharedSettings] defaultSortKey];
    _ascending = YES;
    if (waits) {
      [self loadSilently];
      _loaded = YES;
    }
    else {
      _showsFirst = YES;
      [self forgetItems];
      [self listNow];
      if (_loaded) {
        [self noteListedThisTurn];
      }
    }
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [self stopWatching];
}

- (NSArray *)liveObservers
{
  return [_observers allObjects];
}

- (void)addObserver:(id<GWFolderModelObserver>)observer
{
  if ([_observers containsObject:observer]) {
    return;
  }
  if ([[self liveObservers] count] == 0) {
    _keepAlive = self;
    /* Nobody was told about changes meanwhile: catch up before anyone listens. */
    if (!_listedThisTurn && !_listing) {
      [self listNow];
    }
    /* Watching a folder that has not answered yet would wait for it. */
    _watches = YES;
    if (!_listing) {
      [self startWatching];
    }
  }
  _listedThisTurn = NO;
  [_observers addObject:observer];
}

- (void)removeObserver:(id<GWFolderModelObserver>)observer
{
  [_observers removeObject:observer];
  if ([[self liveObservers] count] == 0) {
    _watches = NO;
    [self stopWatching];
    _keepAlive = nil;
  }
}

#pragma mark - Watching

- (void)startWatching
{
  if (_watchToken != nil || _vanished) {
    return;
  }
  /* Registering a watch looks the folder up, which waits on a volume that
   * does not answer; the watch starts once it does. */
  BOOL known = YES;
  GWGuardedFileExists(_path, NULL, &known);
  if (!known) {
    [self awaitVolume];
    return;
  }
  __weak GWFolderModel *weakSelf = self;
  _watchToken = [[GWFolderModel changeSource] watchPath:_path
                                                handler:^(NSSet *names) {
                                                  [weakSelf sourceReported:names];
                                                }];
  struct stat info;
  if (stat([_path fileSystemRepresentation], &info) != 0) {
    _inode = 0;
    return;
  }
  _device = info.st_dev;
  _inode = info.st_ino;
  /* The watch sees what happens from now on; what happened since the
   * items were listed (a large folder is read for a while before its
   * watch starts) shows in the folder's times. */
  if (_loaded && !_listing && _listedStamp != nil && ![_listedStamp isEqual:FolderStamp(&info)]) {
    [self sourceReported:nil];
  }
  /* An open descriptor follows the folder when it moves (S-CORE-043), but
   * never on a volume, which it would keep busy. */
  if (!CanBeUnmounted(info.st_dev)) {
    _folderDescriptor = open([_path fileSystemRepresentation], O_RDONLY | O_CLOEXEC);
  }
}

- (void)stopWatching
{
  if (_watchToken != nil) {
    [[GWFolderModel changeSource] unwatch:_watchToken];
    _watchToken = nil;
  }
  if (_folderDescriptor >= 0) {
    close(_folderDescriptor);
    _folderDescriptor = -1;
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(flushPending)
                                             object:nil];
  if (_flushScheduled) {
    _flushScheduled = NO;
    LoadsInFlight--;
  }
  if (_relistWhenDone) {
    _relistWhenDone = NO;
    LoadsInFlight--;
  }
  _pendingNames = nil;
  _pendingWhole = NO;
  _deferredHints = nil;
  _deferredWhole = NO;
}

- (void)sourceReported:(NSSet *)names
{
  if (_pendingNames == nil) {
    _pendingNames = [NSMutableSet set];
  }
  /* Saving the folder's store must not stir the windows (S-CORE-007). */
  BOOL onlyUnlisted = [names count] > 0;
  for (NSString *name in names) {
    if (![GWHiddenPolicy isAlwaysHiddenName:name]) {
      [_pendingNames addObject:name];
      onlyUnlisted = NO;
    }
  }
  if (onlyUnlisted) {
    return;
  }
  if ([names count] == 0) {
    _pendingWhole = YES;
  }
  if (!_flushScheduled) {
    _flushScheduled = YES;
    LoadsInFlight++;
    /* At once after a quiet time; a report that follows another closely
     * waits out the gap, and those that come meanwhile go with it. */
    NSTimeInterval wait = _lastFlush + GWCoalescingGap - GWMonotonicNow();
    GWPerformInUserModes(self, @selector(flushPending), nil, MAX(0, MIN(wait, GWCoalescingGap)));
  }
}

/* (T-036) A watcher's report is read off the main thread, so a folder of
 * tens of thousands of entries leaves the window usable (S-CORE-047).  The
 * hints wait in _hintsInFlight until a listing that is not stale lands. */
- (void)flushPending
{
  NSSet *names = _pendingNames ?: [NSSet set];
  BOOL whole = _pendingWhole;
  _pendingNames = nil;
  _pendingWhole = NO;
  _flushScheduled = NO;
  _lastFlush = GWMonotonicNow();
  LoadsInFlight--;
  if (_vanished) {
    return;
  }
  /* A listing being read is not thrown away for a newer report: under a
   * steady stream of changes no listing would ever land.  The folder is
   * looked at again once it has. */
  if (_listing) {
    if (_deferredHints == nil) {
      _deferredHints = [NSMutableSet set];
    }
    [_deferredHints unionSet:names];
    _deferredWhole = _deferredWhole || whole;
    if (!_relistWhenDone) {
      _relistWhenDone = YES;
      LoadsInFlight++;
    }
    return;
  }
  [self lookAtNames:names whole:whole];
}

/* Looks at the named entries alone when the report names a few and the
 * model has a listing to change (S-CORE-140); otherwise reads the folder.
 * The folder's own list of hidden names changes what every entry shows. */
- (void)lookAtNames:(NSSet *)names whole:(BOOL)whole
{
  if (!whole && _loaded && [names count] > 0 && [names count] <= GWNamedUpdateLimit &&
      ![names containsObject:@".hidden"] && ![GWStallGuard isStalledAtPath:_path]) {
    [self startJob:[self jobForNames:names]];
    return;
  }
  [self listWithHints:names];
}

- (void)listWithHints:(NSSet *)names
{
  if (_hintsInFlight == nil) {
    _hintsInFlight = [NSMutableSet set];
  }
  [_hintsInFlight unionSet:names];
  [self startListing];
}

/* The model as a comparison on another thread may read it. */
- (GWModelState *)stateForWorker:(BOOL)worker
{
  GWModelState *state = [[GWModelState alloc] init];
  state->_items = _items;
  state->_byName = _itemsByName;
  state->_sortKey = _sortKey;
  state->_ascending = _ascending;
  state->_listedAt = _listedAt;
  if (worker) {
    _namesShared = YES;
    _statesOut++;
  }
  return state;
}

- (GWListingJob *)newJob
{
  GWListingJob *job = [[GWListingJob alloc] init];
  job->_condition = [[NSCondition alloc] init];
  job->_path = _path;
  job->_generation = ++_generation;
  job->_policy = _policy;
  job->_sortKey = _sortKey;
  job->_stateVersion = _stateVersion;
  return job;
}

- (GWListingJob *)jobForNames:(NSSet *)names
{
  GWListingJob *job = [self newJob];
  job->_names = [names copy];
  job->_hiddenNames = _folderHiddenNames;
  NamedUpdateCount++;
  return job;
}

- (GWListingJob *)startListing
{
  GWListingJob *job = [self newJob];
  job->_state = [self stateForWorker:YES];
  job->_hints = [_hintsInFlight copy];
  /* The first screen comes ahead only where it is cheap to tell: a folder
   * nothing is shown of yet, in the order by name, A to Z. */
  job->_wantsFirst =
      _showsFirst && !_loaded && [_items count] == 0 && _sortKey == GWSortByName && _ascending;
  job->_model = self;
  ListingCount++;
  [self startJob:job];
  return job;
}

- (void)startJob:(GWListingJob *)job
{
  _listing = YES;
  LoadsInFlight++;
  GWDetach(
      ^{
        if (job->_names != nil) {
          ReadNamedEntries(job);
        }
        else {
          ReadListing(job);
        }
      },
      ^{
        [self finishListing:job];
      });
}

- (void)finishListing:(GWListingJob *)job
{
  if (job->_taken) {
    return;
  }
  job->_taken = YES;
  LoadsInFlight--;
  if (job->_state != nil && --_statesOut == 0) {
    _namesShared = NO;
  }
  if (job->_generation != _generation || _vanished) {
    return;
  }
  _listing = NO;
  if (job->_names != nil) {
    if (![self applyNamedEntries:job]) {
      /* The names alone could not tell: the folder is read, and what was
       * reported meanwhile waits for that. */
      [self listWithHints:job->_names];
      return;
    }
  }
  else {
    [self applyListing:job];
  }
  if (_relistWhenDone && !_vanished) {
    _relistWhenDone = NO;
    LoadsInFlight--;
    NSSet *names = _deferredHints ?: [NSSet set];
    BOOL whole = _deferredWhole;
    _deferredHints = nil;
    _deferredWhole = NO;
    [self lookAtNames:names whole:whole];
  }
}

/* The first screen of a listing still being read (S-CORE-141).  Nothing
 * else of the listing is taken yet: the model goes on listing. */
- (void)takeFirstItems:(GWListingJob *)job
{
  if (job->_taken || job->_firstTaken || job->_generation != _generation || _vanished ||
      job->_stateVersion != _stateVersion) {
    return;
  }
  [job->_condition lock];
  GWModelDiff *first = job->_firstDiff;
  [job->_condition unlock];
  if (first == nil) {
    return;
  }
  job->_firstTaken = YES;
  _partial = YES;
  [self install:first publishing:YES];
  /* The rest was compared with what the model is now. */
  job->_stateVersion = _stateVersion;
}

- (void)applyListing:(GWListingJob *)job
{
  BOOL first = !_loaded;
  BOOL wasPartial = _partial;
  _loaded = YES;
  _partial = NO;
  _writable = job->_writable;
  _takesItems = job->_takesItems;
  _listedStamp = job->_stamp;
  _hintsInFlight = nil;
  /* A folder that could not be read the first time shows as empty; one
   * that stops being readable is gone or moved, unless it is still there
   * and only its permissions keep this user out: then its window stays and
   * shows nothing, until it may be read again. */
  if (!job->_readable && !first && !job->_denied) {
    [self folderUnreadable];
  }
  else {
    GWModelDiff *diff = job->_diff;
    NSMutableDictionary *entries = job->_entriesByName ?: [NSMutableDictionary dictionary];
    if (diff != nil && job->_firstDiff != nil && !job->_firstTaken) {
      /* The listing landed before its first screen was shown. */
      diff = DiffFromNothing(diff, job->_state);
    }
    if (diff == nil || job->_stateVersion != _stateVersion) {
      /* Nothing was read, or the model is no longer what the listing was
       * compared with (another order, another policy, a change applied
       * meanwhile): compared again, with what it is now. */
      diff = DiffOfListing(ShownAmong([entries allValues], _policy, job -> _hiddenNames),
                           job->_hints, [self stateForWorker:NO], entries, NO, NO);
    }
    _folderHiddenNames = job->_hiddenNames ?: [NSSet set];
    _entriesByName = entries;
    BOOL same = [diff isEmpty];
    [self install:diff publishing:YES];
    _listedAt = job->_started;
    if (wasPartial && same && !_vanished) {
      /* The first screen was all there is to show: the observers hear that
       * the items are no longer the start of something. */
      [self noteItems];
      [self publish:[[GWFolderChange alloc] initWithInserted:nil
                                                     removed:nil
                                                     changed:nil
                                                     renamed:nil
                                                orderChanged:NO]];
    }
  }
  /* Any listing that lands, not only the late one that was waited for:
   * a newer listing can overtake it and land at once. */
  if (_watches) {
    [self startWatching];
  }
  /* Observers showing "Loading" hear of an empty folder too. */
  if (first && [_items count] == 0 && !_vanished) {
    [self publish:[[GWFolderChange alloc] initWithInserted:nil
                                                   removed:nil
                                                   changed:nil
                                                   renamed:nil
                                              orderChanged:NO]];
  }
}

/* NO when the folder has to be read after all. */
- (BOOL)applyNamedEntries:(GWListingJob *)job
{
  if (job->_needsListing || job->_stateVersion != _stateVersion) {
    return NO;
  }
  GWModelDiff *diff =
      DiffOfNamedEntries(job->_namedShown, [self stateForWorker:NO], ^NSDictionary * {
        return [self itemsByIdentity];
      });
  if (diff == nil) {
    return NO;
  }
  for (NSString *name in job->_namedEntries) {
    id entry = [job->_namedEntries objectForKey:name];
    if (entry == [NSNull null]) {
      [_entriesByName removeObjectForKey:name];
    }
    else {
      [_entriesByName setObject:entry forKey:name];
    }
  }
  _listedStamp = job->_stamp;
  [self install:diff publishing:YES];
  _listedAt = job->_started;
  return YES;
}

+ (BOOL)isLoading
{
  return LoadsInFlight > 0;
}

+ (NSUInteger)listingCount
{
  return ListingCount;
}

+ (NSUInteger)namedUpdateCount
{
  return NamedUpdateCount;
}

+ (NSUInteger)placementComparisonCount
{
  return PlacementComparisons;
}

+ (void)setListingWait:(NSTimeInterval)wait firstScreenPause:(NSTimeInterval)pause
{
  GWListingWait = wait;
  FirstScreenPause = pause;
}

#pragma mark - Reading the folder

- (void)reload
{
  [self listNow];
}

- (void)loadSilently
{
  _listedAt = [NSDate date];
  NSArray *read = [self readFolder];
  [self forgetItems];
  _listedStamp = nil;
  if (read != nil) {
    id entries = [read objectAtIndex:0];
    for (GWItem *item in entries == [NSNull null] ? @[] : entries) {
      [_entriesByName setObject:item forKey:item.name];
    }
    _folderHiddenNames = [read objectAtIndex:1];
    _writable = [[read objectAtIndex:2] boolValue];
    _takesItems = [[read objectAtIndex:3] boolValue];
    id stamp = [read objectAtIndex:4];
    _listedStamp = stamp == [NSNull null] ? nil : stamp;
  }
  [self install:DiffOfListing([self shownEntries], nil, [self stateForWorker:NO], nil, NO, NO)
      publishing:NO];
  [self noteListedThisTurn];
}

/* Held by the class, not the models, so a model that nobody keeps still
 * goes away. */
+ (void)listingsAged
{
  AgeingScheduled = NO;
  for (GWFolderModel *model in AllLiveModels()) {
    model->_listedThisTurn = NO;
  }
}

- (NSArray *)shownEntries
{
  return ShownAmong([_entriesByName allValues], _policy, _folderHiddenNames);
}

/* The model of a folder nothing is known of. */
- (void)forgetItems
{
  _entriesByName = [NSMutableDictionary dictionary];
  _folderHiddenNames = [NSSet set];
  _items = @[];
  _itemsByName = [NSMutableDictionary dictionary];
  _itemsByIdentity = nil;
  _namesShared = NO;
  _stateVersion++;
}

/* Makes the model what diff says and tells the observers.  Only what
 * changed is touched: the tables are not built again, and the items that
 * stay are the objects they were. */
- (void)install:(GWModelDiff *)diff publishing:(BOOL)publishing
{
  if (diff->_first != nil) {
    [self install:diff->_first publishing:publishing];
  }
  if ([diff isEmpty]) {
    return;
  }
  NSArray *lists = @[ diff->_inserted, diff->_changed, diff->_renamedNew ];
  if (diff->_byName != nil && ([_items count] == 0 || _items == diff->_previous)) {
    _itemsByName = diff->_byName;
    _itemsByIdentity = nil;
    _namesShared = NO;
  }
  else {
    if (_namesShared) {
      _itemsByName = [_itemsByName mutableCopy];
      _namesShared = NO;
    }
    for (NSArray *gone in @[ diff->_removed, diff->_changedOld, diff->_renamedOld ]) {
      for (GWItem *item in gone) {
        if ([_itemsByName objectForKey:item.name] == item) {
          [_itemsByName removeObjectForKey:item.name];
        }
        if (_itemsByIdentity != nil && [_itemsByIdentity objectForKey:item.identity] == item) {
          [_itemsByIdentity removeObjectForKey:item.identity];
        }
      }
    }
    for (NSArray *come in lists) {
      for (GWItem *item in come) {
        [_itemsByName setObject:item forKey:item.name];
        if (_itemsByIdentity != nil) {
          [_itemsByIdentity setObject:item forKey:item.identity];
        }
      }
    }
  }
  /* Cut and busy are the model's to say, by where an item is now. */
  NSSet *cut = [[GWCutSet sharedCutSet] paths];
  BOOL allBusy = NO;
  NSSet *busyNames = [GWOperationQueue busyNamesInFolder:_path allBusy:&allBusy];
  BOOL anyBusy = allBusy || [busyNames count] > 0;
  _mayHaveBusyItems = _mayHaveBusyItems || anyBusy;
  for (NSArray *come in lists) {
    if (come == diff->_inserted && [cut count] == 0 && !anyBusy) {
      continue;
    }
    for (GWItem *item in come) {
      item.cut = [cut count] > 0 && [cut containsObject:item.path];
      item.busy = allBusy || (anyBusy && [busyNames containsObject:item.name]);
    }
  }
  _items = diff->_items;
  _stateVersion++;
  [self noteItems];
  if (!publishing) {
    return;
  }
  NSMutableDictionary *renamed = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [diff->_renamedNew count]; i++) {
    [renamed setObject:[diff->_renamedNew objectAtIndex:i]
                forKey:[[diff->_renamedOld objectAtIndex:i] identity]];
  }
  [self publish:[[GWFolderChange alloc] initWithInserted:diff->_inserted
                                                 removed:diff->_removed
                                                 changed:diff->_changed
                                                 renamed:renamed
                                            orderChanged:diff->_orderChanged
                                           previousItems:diff->_previous
                                          removedIndexes:diff->_removedIndexes
                                         insertedIndexes:diff->_insertedIndexes]];
}

/* Says of the items array what a view that is handed it alone may rely on
 * (S-CORE-141): the order it is in, and whether more of a first listing
 * follows. */
- (void)noteItems
{
  if ([_items count] == 0) {
    return;
  }
  GWItemsNote *note = [[GWItemsNote alloc] init];
  note->_sortKey = _sortKey;
  note->_ascending = _ascending;
  note->_partial = _partial;
  objc_setAssociatedObject(_items, &ItemsNoteKey, note, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

+ (BOOL)items:(NSArray *)items areOrderedByKey:(GWSortKey)key ascending:(BOOL)ascending
{
  NSUInteger count = [items count];
  if (count < 2) {
    return YES;
  }
  GWItemsNote *note = objc_getAssociatedObject(items, &ItemsNoteKey);
  return note != nil && note->_sortKey == key && note->_ascending == ascending;
}

+ (BOOL)itemsArePartial:(NSArray *)items
{
  GWItemsNote *note = [items count] > 0 ? objc_getAssociatedObject(items, &ItemsNoteKey) : nil;
  return note != nil && note->_partial;
}

- (BOOL)isPartial
{
  return _partial;
}

/* Reads the folder, waiting only briefly: a folder that answers at once is
 * published before this returns.  Hints waiting for a listing in flight are
 * names the source said changed; they count as changed even if nothing
 * visible differs. */
- (void)listNow
{
  if (_vanished) {
    return;
  }
  /* A share that does not answer is not asked again until it does: a
   * listing would only block another thread on it (GWStallGuard). */
  if ([GWStallGuard isStalledAtPath:_path]) {
    [self awaitVolume];
    return;
  }
  /* (T-036) A listing read now makes one still in flight stale. */
  GWListingJob *job = [self startListing];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:GWListingWait];
  [job->_condition lock];
  while (!job->_done && [job->_condition waitUntilDate:until]) {
  }
  BOOL done = job->_done;
  [job->_condition unlock];
  if (done) {
    [self finishListing:job];
  }
  else {
    /* A big folder: what there is of it by now (S-CORE-141). */
    [self takeFirstItems:job];
  }
}

/* ReadFolder on the main thread, or nil when the folder's volume does not
 * answer: then the model waits for it rather than the application. */
- (NSArray *)readFolder
{
  NSString *path = _path;
  NSArray *read = nil;
  if (![GWStallGuard
          performWork:^id {
            return ReadFolder(path);
          }
              forPath:path
               result:&read
                 late:nil]) {
    [self awaitVolume];
    return nil;
  }
  return read;
}

- (void)awaitVolume
{
  if (_awaitingVolume) {
    return;
  }
  _awaitingVolume = YES;
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(volumeRecovered:)
                                               name:GWStallGuardVolumeDidRecoverNotification
                                             object:nil];
}

/* The volume answers again: what was missed is listed off the main thread,
 * as a watcher's report would be, and the watch starts. */
- (void)volumeRecovered:(NSNotification *)note
{
  if (!_awaitingVolume || [GWStallGuard isStalledAtPath:_path]) {
    return;
  }
  _awaitingVolume = NO;
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:GWStallGuardVolumeDidRecoverNotification
                                                object:nil];
  if ([[self liveObservers] count] > 0) {
    [self startWatching];
  }
  [self sourceReported:nil];
}

- (void)noteListedThisTurn
{
  _listedThisTurn = YES;
  if (!AgeingScheduled) {
    AgeingScheduled = YES;
    GWPerformInUserModes([GWFolderModel class], @selector(listingsAged), nil, 0);
  }
}

#pragma mark - Publishing

- (void)publish:(GWFolderChange *)change
{
  /* Every observer hears the batch before any of them reacts to it by
   * changing its selection, because they are all told in this one loop. */
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    [observer folderModel:self didChange:change];
  }
}

#pragma mark - Folder gone or moved

- (void)folderUnreadable
{
  NSString *now = [self pathOfOpenFolder];
  if (now != nil && [self isMoveTarget:now]) {
    [self followFolderTo:now];
  }
  else {
    [self vanish];
  }
}

/* Where the folder is now: from the descriptor opened while watching, only
 * where the system can name a descriptor's path; on a volume, where no
 * descriptor is held, by its identity among its former neighbours.  A
 * folder not found counts as gone. */
- (NSString *)pathOfOpenFolder
{
  if (_folderDescriptor < 0) {
    return [self pathOfRenamedFolder];
  }
#if defined(__linux__)
  char buffer[4096];
  NSString *link = [NSString stringWithFormat:@"/proc/self/fd/%d", _folderDescriptor];
  ssize_t length = readlink([link fileSystemRepresentation], buffer, sizeof(buffer) - 1);
  if (length <= 0) {
    return nil;
  }
  buffer[length] = '\0';
  NSString *path = [NSString stringWithUTF8String:buffer];
  return [path hasSuffix:@" (deleted)"] ? nil : path;
#else
  return nil;
#endif
}

- (NSString *)pathOfRenamedFolder
{
  if (_inode == 0) {
    return nil;
  }
  NSString *parent = [[_path stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath];
  DIR *directory = opendir([parent fileSystemRepresentation]);
  if (directory == NULL) {
    return nil;
  }
  NSString *found = nil;
  struct dirent *entry;
  while (found == nil && (entry = readdir(directory)) != NULL) {
    struct stat info;
    if (entry->d_ino == _inode &&
        fstatat(dirfd(directory), entry->d_name, &info, AT_SYMLINK_NOFOLLOW) == 0 &&
        info.st_dev == _device && S_ISDIR(info.st_mode)) {
      found = [parent
          stringByAppendingPathComponent:[[NSFileManager defaultManager]
                                             stringWithFileSystemRepresentation:entry->d_name
                                                                         length:strlen(
                                                                                    entry
                                                                                        ->d_name)]];
    }
  }
  closedir(directory);
  return found;
}

- (BOOL)isMoveTarget:(NSString *)now
{
  NSString *parent = [[_path stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath];
  NSString *resolvedOld = [parent stringByAppendingPathComponent:[_path lastPathComponent]];
  return ![now isEqualToString:resolvedOld];
}

- (void)followFolderTo:(NSString *)newPath
{
  NSString *oldPath = _path;
  BOOL watching = _watchToken != nil;
  [self stopWatching];
  [LiveModels removeObjectForKey:oldPath];
  _path = [newPath copy];
  if (RegisteredModel(_path) == nil) {
    Register(self, _path);
  }
  /* Items carry their folder's path, so they are made again; a listing of
   * the old path still out is stale. */
  _generation++;
  _listing = NO;
  [self loadSilently];
  if (watching) {
    [self startWatching];
  }
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    if ([observer respondsToSelector:@selector(folderModel:didMoveFromPath:)]) {
      [observer folderModel:self didMoveFromPath:oldPath];
    }
  }
  /* A rename further up raises no event on the folders below it: they are
   * told to look where they went (S-CORE-043). */
  NSString *below = [oldPath stringByAppendingString:@"/"];
  for (GWFolderModel *model in AllLiveModels()) {
    if ([model.path hasPrefix:below]) {
      [model folderUnreadable];
    }
  }
}

- (void)vanish
{
  _vanished = YES;
  [self stopWatching];
  [LiveModels removeObjectForKey:_path];
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    if ([observer respondsToSelector:@selector(folderModelDidVanish:)]) {
      [observer folderModelDidVanish:self];
    }
  }
}

#pragma mark - Order, policy, lookup

/* The items in the order the model now has, as a change of order. */
- (void)sortAgain
{
  _stateVersion++;
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  OrderDiff(diff, [self stateForWorker:NO], YES);
  [self install:diff publishing:YES];
}

/* The items a file was read of and says another kind than the order of
 * its folder went by: each model replaces its own by one that goes by the
 * kind read, as a change, so every view places it anew (S-CORE-132). */
+ (void)settleOutdatedKinds
{
  [OutdatedLock lock];
  NSArray *items = Outdated;
  Outdated = nil;
  [OutdatedLock unlock];
  NSMutableDictionary *byFolder = [NSMutableDictionary dictionary];
  for (GWItem *item in items) {
    NSString *folder = [item folderPath];
    NSMutableArray *list = [byFolder objectForKey:folder];
    if (list == nil) {
      list = [NSMutableArray array];
      [byFolder setObject:list forKey:folder];
    }
    [list addObject:item];
  }
  for (NSString *folder in byFolder) {
    [RegisteredModel(folder) replaceOutdated:[byFolder objectForKey:folder]];
  }
}

- (void)replaceOutdated:(NSArray *)items
{
  GWModelDiff *diff = [[GWModelDiff alloc] init];
  for (GWItem *item in items) {
    BOOL shown = [_itemsByName objectForKey:item.name] == item;
    if (!shown && [_entriesByName objectForKey:item.name] != item) {
      continue;
    }
    GWItem *settled = [item copyWithSettledKind];
    [_entriesByName setObject:settled forKey:settled.name];
    if (shown) {
      [diff->_changedOld addObject:item];
      [diff->_changed addObject:settled];
    }
  }
  if ([diff->_changed count] == 0) {
    return;
  }
  _stateVersion++;
  OrderDiff(diff, [self stateForWorker:NO], NO);
  [self install:diff publishing:YES];
}

- (void)setSortKey:(GWSortKey)sortKey
{
  if (sortKey != _sortKey) {
    _sortKey = sortKey;
    [self sortAgain];
  }
}

- (void)setAscending:(BOOL)ascending
{
  if (ascending != _ascending) {
    _ascending = ascending;
    [self sortAgain];
  }
}

- (void)applyHiddenPolicy:(GWHiddenPolicy *)policy
{
  _policy = policy;
  _stateVersion++;
  [self install:DiffOfListing([self shownEntries], nil, [self stateForWorker:NO], _entriesByName,
                              NO, NO)
      publishing:YES];
}

/* The shown items by identity.  Made when an item is first asked for by
 * its identity (a selection, a change to the folder) and kept up from
 * then on: a folder that is only listed and looked at holds neither the
 * table nor an identity object for each of its items (S-CORE-133). */
- (NSMutableDictionary *)itemsByIdentity
{
  if (_itemsByIdentity == nil) {
    _itemsByIdentity = [NSMutableDictionary dictionaryWithCapacity:[_items count]];
    for (GWItem *item in _items) {
      [_itemsByIdentity setObject:item forKey:item.identity];
    }
  }
  return _itemsByIdentity;
}

- (NSUInteger)indexOfItemWithIdentity:(GWItemIdentity *)identity
{
  GWItem *item = [[self itemsByIdentity] objectForKey:identity];
  return item != nil ? IndexOfItem(_items, item, _sortKey, _ascending) : NSNotFound;
}

- (GWItem *)itemWithIdentity:(GWItemIdentity *)identity
{
  return [[self itemsByIdentity] objectForKey:identity];
}

- (GWItem *)itemNamed:(NSString *)name
{
  return [_itemsByName objectForKey:name];
}

#pragma mark - Own positions

/* Asked when a view first places the folder's icons.  The flags a listing
 * read to tell the hidden entries say which entries carry a place, so the
 * folder is not read through a second time for that (S-VIEW-420). */
+ (NSArray *)namesWithOwnPositionInFolder:(NSString *)path
{
  if (![NSThread isMainThread]) {
    return nil;
  }
  GWFolderModel *model = RegisteredModel([path stringByStandardizingPath]);
  if (model == nil || !model->_loaded || model->_vanished || model->_awaitingVolume) {
    return nil;
  }
  /* The entries nobody tested (those hidden by their name alone) are read
   * here when they are few; a folder full of them is left to the caller. */
  NSUInteger unread = 0;
  NSMutableArray *names = [NSMutableArray array];
  for (GWItem *item in [model->_entriesByName objectEnumerator]) {
    if (![item flagsLoaded] && ++unread > 64) {
      return nil;
    }
    if ([item hasOwnPosition]) {
      [names addObject:item.name];
    }
  }
  return names;
}

#pragma mark - Cut state and expected positions

- (void)cutStateChangedForPaths:(NSSet *)paths
{
  NSSet *cut = [[GWCutSet sharedCutSet] paths];
  NSMutableArray *changed = [NSMutableArray array];
  for (NSString *path in paths) {
    if (![[path stringByDeletingLastPathComponent] isEqualToString:_path]) {
      continue;
    }
    GWItem *item = [_itemsByName objectForKey:[path lastPathComponent]];
    if (item != nil) {
      item.cut = [cut containsObject:path];
      [changed addObject:item];
    }
  }
  if ([changed count] > 0) {
    [self publish:[[GWFolderChange alloc] initWithInserted:nil
                                                   removed:nil
                                                   changed:changed
                                                   renamed:nil
                                              orderChanged:NO]];
  }
}

/* Any item may have become busy or free: an operation's items include
 * everything inside the folders it works on (S-OPS-007a).  A folder that
 * no operation touches, now or before, has nothing to look at: with many
 * windows open and ten thousand items busy elsewhere, each announcement
 * must cost such a folder nothing. */
- (void)busyStateChanged
{
  BOOL allBusy = NO;
  NSSet *busyNames = [GWOperationQueue busyNamesInFolder:_path allBusy:&allBusy];
  BOOL mayHave = allBusy || [busyNames count] > 0;
  if (!mayHave && !_mayHaveBusyItems) {
    return;
  }
  _mayHaveBusyItems = mayHave;
  NSMutableArray *changed = [NSMutableArray array];
  for (GWItem *item in _items) {
    BOOL busy = allBusy || (busyNames != nil && [busyNames containsObject:item.name]);
    if (busy != item.busy) {
      item.busy = busy;
      [changed addObject:item];
    }
  }
  if ([changed count] > 0) {
    [self publish:[[GWFolderChange alloc] initWithInserted:nil
                                                   removed:nil
                                                   changed:changed
                                                   renamed:nil
                                              orderChanged:NO]];
  }
}

- (void)expectItemsAtPositions:(NSDictionary *)positions
{
  [_expectedPositions addEntriesFromDictionary:positions];
}

- (NSValue *)takeExpectedPositionForName:(NSString *)name
{
  NSValue *position = [_expectedPositions objectForKey:name];
  [_expectedPositions removeObjectForKey:name];
  return position;
}

@end
