/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One live model per folder path, shared by every window, view and the
 * desktop showing that folder (Core.md section 1).  Presentations observe
 * it and never read the folder themselves. */

#import <Foundation/Foundation.h>
#import "GWSort.h"

@class GWItem, GWItemIdentity, GWFolderModel, GWHiddenPolicy;

/* One batch of changes (S-CORE-035).  Removed items are those of the
 * previous snapshot; renames pair the identity before with the item after
 * and do not appear as a removal plus an insertion. */
@interface GWFolderChange : NSObject
@property (nonatomic, readonly, copy) NSArray *insertedItems;
@property (nonatomic, readonly, copy) NSArray *removedItems;
@property (nonatomic, readonly, copy) NSArray *changedItems;
@property (nonatomic, readonly, copy) NSDictionary *renamedItems; /* GWItemIdentity -> GWItem */
@property (nonatomic, readonly) BOOL orderChanged;
/* What a view needs to apply the batch to its own rows without reading the
 * whole folder again (S-CORE-140).  previousItems are the model's items
 * before the batch; removedIndexes say where removedItems were in them,
 * insertedIndexes where insertedItems are in the model's items now, each
 * list in the order of its indexes.  The other items, changed and renamed
 * ones too, keep their order among themselves unless orderChanged says
 * otherwise.  A batch that only says items look different (cut, busy) has
 * no previousItems: the items and their order are what they were. */
@property (nonatomic, readonly, copy) NSArray *previousItems;
@property (nonatomic, readonly, copy) NSIndexSet *removedIndexes;
@property (nonatomic, readonly, copy) NSIndexSet *insertedIndexes;
- (instancetype)initWithInserted:(NSArray *)inserted
                         removed:(NSArray *)removed
                         changed:(NSArray *)changed
                         renamed:(NSDictionary *)renamed
                    orderChanged:(BOOL)orderChanged;
- (instancetype)initWithInserted:(NSArray *)inserted
                         removed:(NSArray *)removed
                         changed:(NSArray *)changed
                         renamed:(NSDictionary *)renamed
                    orderChanged:(BOOL)orderChanged
                   previousItems:(NSArray *)previousItems
                  removedIndexes:(NSIndexSet *)removedIndexes
                 insertedIndexes:(NSIndexSet *)insertedIndexes;
@property (nonatomic, readonly, getter=isEmpty) BOOL empty;
@end

@protocol GWFolderModelObserver <NSObject>
/* Sent once per batch, to every observer, before any of them acts on its
 * selection (S-CORE-035). */
- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change;
@optional
/* The folder, or an ancestor, is gone; sent once (S-CORE-044, S-CORE-045). */
- (void)folderModelDidVanish:(GWFolderModel *)model;
/* The folder was renamed or moved and the model now shows newPath
 * (S-CORE-043). */
- (void)folderModel:(GWFolderModel *)model didMoveFromPath:(NSString *)oldPath;
@end

/* What the model needs from the platform's change notification service:
 * one watch per folder (S-CORE-034).  The handler runs on the main thread
 * with the names that changed, an empty set when the folder itself changed
 * (S-CORE-038), or nil when events were lost or the backend cannot name
 * them, which asks for a full comparison (S-CORE-037, S-CORE-040). */
typedef void (^GWChangeHandler)(NSSet *changedNames);

@protocol GWChangeSource <NSObject>
- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler;
- (void)unwatch:(id)token;
@end

@interface GWFolderModel : NSObject

/* The shared model of path, created on first request (S-CORE-001).  It
 * lives while it has observers and watches its folder only meanwhile. */
+ (instancetype)modelForPath:(NSString *)path;

/* The same for a window that observes the model: a slow or hung folder
 * does not hold it up, the items come later as a batch (S-CORE-047). */
+ (instancetype)modelShownForPath:(NSString *)path;

/* Reports names in folder that the application itself changed, as its
 * change source would, so the folder's model does not wait for a change
 * service that may be late under load.  An empty set means the whole
 * folder.  Folders without a model are left alone. */
+ (void)noteChangedNames:(NSSet *)names inFolder:(NSString *)folder;

/* The change source every model uses; tests install their own. */
+ (void)setChangeSource:(id<GWChangeSource>)source;
+ (id<GWChangeSource>)changeSource;

@property (nonatomic, readonly, copy) NSString *path;

/* Whether this user may write into the folder, as of the last listing
 * (S-CORE-038 relists on a change of the folder itself).  Menu validation
 * asks on every event, which must not wait for a slow disk. */
@property (nonatomic, readonly, getter=isWritable) BOOL writable;

/* Whether new items can be put into the folder, as an administrator where
 * the user alone may not (GWFolderTakesItems), as of the last listing. */
@property (nonatomic, readonly) BOOL takesItems;

/* The shown items in the folder's order (S-CORE-002). */
@property (nonatomic, readonly, copy) NSArray *items;
@property (nonatomic) GWSortKey sortKey;
@property (nonatomic) BOOL ascending;

/* The position of an item in items, or NSNotFound; found by the order,
 * not by a search through the items (S-CORE-048). */
- (NSUInteger)indexOfItemWithIdentity:(GWItemIdentity *)identity;
- (GWItem *)itemWithIdentity:(GWItemIdentity *)identity;
- (GWItem *)itemNamed:(NSString *)name;

- (void)addObserver:(id<GWFolderModelObserver>)observer;
- (void)removeObserver:(id<GWFolderModelObserver>)observer;

/* Lists the folder again and publishes what differs from the snapshot.  A
 * slow or hung folder is read on its own thread and published when it
 * answers (S-CORE-047); until then listing is YES. */
- (void)reload;
@property (nonatomic, readonly, getter=isListing) BOOL listing;

/* The items are the first of a listing that is still being read: the
 * start of the folder in its final order, enough for any window, shown
 * before the rest is there (S-CORE-141).  listing is YES meanwhile; the
 * rest arrives as one batch of insertions. */
@property (nonatomic, readonly, getter=isPartial) BOOL partial;

/* What a model says of the array it handed out as its items, for a view
 * that holds the array and not the model (S-CORE-141).  Ordered: the array
 * is in the order of key and direction, by the model's own sort, so nobody
 * needs to compare its items to find out.  Partial: it is the first screen
 * of a listing still being read.  NO for any other array, a copy changed
 * or sorted anew included. */
+ (BOOL)items:(NSArray *)items areOrderedByKey:(GWSortKey)key ascending:(BOOL)ascending;
+ (BOOL)itemsArePartial:(NSArray *)items;

/* The names of the entries of the folder at path that carry a place for
 * their icon in their own information, from what the folder's listing read
 * (S-VIEW-420); nil when no model has the folder listed or it cannot tell
 * without reading the folder through.  Main thread. */
+ (NSArray *)namesWithOwnPositionInFolder:(NSString *)path;

/* (T-036) Whether a listing the watcher asked for is still being read off
 * the main thread (S-CORE-047); test drivers wait for it. */
+ (BOOL)isLoading;

/* (Tests) How often a whole folder was read, and how often only the
 * entries a report named were looked at instead (S-CORE-140). */
+ (NSUInteger)listingCount;
+ (NSUInteger)namedUpdateCount;
/* (Tests) Comparisons of two items made to place items and to find
 * positions: a change of one item must not cost as many as the folder
 * has items. */
+ (NSUInteger)placementComparisonCount;

/* (Tests) How long the main thread waits for a listing before it goes on
 * without it (0.05 s), and how long a listing rests after it handed over
 * its first screen (0), so a test sees both batches of a big folder. */
+ (void)setListingWait:(NSTimeInterval)wait firstScreenPause:(NSTimeInterval)pause;

/* Applies a new hidden policy and publishes the difference as an ordinary
 * batch (S-CORE-011).  Sent to every live model when the settings change. */
- (void)applyHiddenPolicy:(GWHiddenPolicy *)policy;

/* Positions wanted for items that a drop or paste is bringing in; applied
 * when the watcher reports them (S-CORE-042).  name -> NSValue (NSPoint). */
- (void)expectItemsAtPositions:(NSDictionary *)positions;
- (NSValue *)takeExpectedPositionForName:(NSString *)name;

@end

/* Posted after the cut set changes; every live model reports the items
 * that left or joined the set as changed (S-CORE-031).  The info holds the
 * affected paths under GWCutSetPathsKey. */
extern NSString *const GWCutSetDidChangeNotification;
extern NSString *const GWCutSetPathsKey;

/* The items the user cut, shared by all models (S-CORE-031). */
@interface GWCutSet : NSObject
+ (instancetype)sharedCutSet;
@property (nonatomic, copy) NSSet *paths;
- (void)clear;
/* Starting a paste into folder: the cut paths, with the cut set cleared so
 * the items are no longer dimmed (S-CORE-100).  Items cut from the Trash are
 * handed out like any other and are moved to where they are pasted.  nil when
 * nothing is cut; an empty array, with the cut set kept, when the cut items
 * already are in folder: pasting there does nothing (S-CORE-115). */
- (NSArray *)takePathsForPasteInto:(NSString *)folder;
@end
