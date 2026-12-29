/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The stored view state of one folder (Views.md 1.4 and 4.4): the window
 * record (bwsp), the icon and list view options (icvp, lsvp) and the view
 * style (vstl) under the folder's name in its parent's store, the icon
 * positions (Iloc) in the folder's own store, the per-volume cache where a
 * store cannot be written, and the remainder in the user defaults.
 *
 * Reading never writes (S-VIEW-036).  A save writes only what was changed
 * through this object, over what is on disk at that time, so records other
 * programs wrote meanwhile survive (S-VIEW-328). */

#import <Foundation/Foundation.h>

/* Record codes, as the store names them. */
extern NSString *const GWViewRecordWindow; /* bwsp */
extern NSString *const GWViewRecordIcons;  /* icvp */
extern NSString *const GWViewRecordList;   /* lsvp */

/* How often stored positions went to the file system, for the tests that
 * pin what making a state may read (S-VIEW-420). */
typedef struct {
  unsigned long scans;   /* passes over a folder's entries */
  unsigned long entries; /* entries asked for their own position */
  unsigned long waited;  /* of those, on the main thread */
} GWPositionReadCounts;
extern GWPositionReadCounts GWPositionReads;

/* The positions a state hands out are read when first asked for, the ones
 * the entries carry themselves from what the folder's listing found
 * (S-VIEW-420).  While that listing is still being read a view asks this
 * instead of the count: how many positions the stores alone hold, which
 * asks no entry and waits for no listing. */
@interface NSDictionary (GWStoredPositions)
- (NSUInteger)countInStores;
@end

@interface GWFolderViewState : NSObject

/* Reads the state of the folder at path for a spatial or a browsing
 * window; defaults may be nil for the standard user defaults. */
- (instancetype)initWithFolder:(NSString *)path
                       spatial:(BOOL)spatial
                      defaults:(NSUserDefaults *)defaults;

/* The same for an extra browsing window of a folder another window already
 * shows: the number (1, 2, ...) gives it settings of its own; 0 is the first
 * window of the folder (S-VIEW-333). */
- (instancetype)initWithFolder:(NSString *)path
                       spatial:(BOOL)spatial
                  uniqueNumber:(NSUInteger)number
                      defaults:(NSUserDefaults *)defaults;
@property (nonatomic, readonly) NSUInteger uniqueNumber;

/* YES when the folder is on a share that did not answer while the state
 * was read (GWStallGuard): the state holds the defaults and what the user
 * defaults keep, and saving never writes into the folder, which would
 * replace what it stores with those defaults. */
@property (nonatomic, readonly) BOOL folderUnread;

@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL spatial;

/* Turns a state read for the other kind of window into one for this kind
 * (S-VIEW-324): the records of the store are the same for both, only the
 * values kept in the defaults differ, so those alone are read again.  Before
 * any change was made. */
- (void)adoptSpatial:(BOOL)spatial;

/* Whether any record was found for the folder (store, cache or defaults). */
@property (nonatomic, readonly) BOOL hasStoredState;

/* The stored WindowBounds as the record holds it, in points, origin bottom
 * left: the content rectangle's origin and width, and its height plus the
 * 22 points of Finder's title bar.  Callers convert with
 * GWContentRectFromStoredBounds and GWStoredBoundsFromContentRect
 * (S-VIEW-329); the state keeps the record's value untouched. */
- (BOOL)getWindowFrame:(NSRect *)frame;
- (void)setWindowFrame:(NSRect)frame;

/* The window rectangle of a legacy fwi0 record, else of the folder's own
 * Finder information (frRect), read only when no modern record gives the
 * bounds (S-VIEW-325, S-VIEW-327): the content rectangle, origin top left,
 * y down, in screen points as both store it; convert with
 * GWContentRectFromLegacyRect (S-VIEW-329).  It is never written. */
- (BOOL)getLegacyWindowRect:(NSRect *)rect;

/* ShowToolbar of the window record: 1 browsing, 0 spatial, -1 none stored
 * (S-VIEW-302). */
@property (nonatomic, readonly) NSInteger storedShowToolbar;
/* The user chose this kind of window for the folder: the next save writes
 * ShowToolbar even when nothing else changed, so a window switched and
 * closed at once still opens as that kind (S-VIEW-304). */
- (void)noteKindChosen;
@property (nonatomic) CGFloat sidebarWidth;

/* "icon", "list", "column" or "flow"; nil when nothing chose one. */
@property (nonatomic, copy) NSString *viewType;

/* The folder's own view style (vstl), as a view type: what "Always open
 * in" stored, here or by another system.  nil when the folder has none, or
 * one the views cannot show.  A view chosen in a window without the box is
 * no style of the folder (S-PREF-304). */
@property (nonatomic, readonly, copy) NSString *storedViewStyle;

/* The view a window shows a folder in (S-VIEW-373): the folder's own
 * style; without one, a browsing window moving to the folder keeps shown,
 * the view it shows; a new window takes remembered, what its kind of
 * window last showed the folder in; icons when nothing chose a view. */
+ (NSString *)viewTypeForStoredStyle:(NSString *)style
                       shownViewType:(NSString *)shown
                  rememberedViewType:(NSString *)remembered;

/* The user chose type for the folder (toolbar, View menu, keys): it becomes
 * the folder's style as well, as "Always open in" makes it (S-VIEW-373). */
- (void)chooseViewType:(NSString *)type;

/* "Always open in" (S-PREF-304): whether the folder's record holds its
 * view style.  YES writes viewType as the style on the next save, NO drops
 * the style from the record; it is the only way a style is written for a
 * folder that had none. */
@property (nonatomic) BOOL alwaysOpensInViewType;

/* The full record of code (bwsp, icvp or lsvp) as a new folder gets it:
 * every key the format's readers need (S-VIEW-328). */
+ (NSDictionary *)defaultRecordForCode:(NSString *)code;

/* One value of a view options record (icvp or lsvp), stored or default. */
- (id)option:(NSString *)key ofRecord:(NSString *)code;
- (void)setOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code;
/* Stores the list sort and columns of the folder, unless the window shows a
 * search: its sort is its own and the folder keeps its own (S-SRCH-403).
 * YES when stored. */
- (BOOL)storeListSortColumn:(NSString *)column
                    columns:(NSDictionary *)columns
             whileSearching:(BOOL)searching;
/* Whether the value of key came from a store or was set, not from the
 * default record Finder writes. */
- (BOOL)hasStoredOption:(NSString *)key ofRecord:(NSString *)code;
/* The icon size a window of the folder draws, and the options panel shows: the stored one (16 at
 * least), else the application's appSize (S-VIEW-349). */
- (double)iconSizeWithDefault:(double)appSize;

/* The background picture of the icon view (S-VIEW-334): the file named by
 * the alias record in the icon options, so the choice travels with the
 * folder; nil when there is none or its file is not on this system.  A path
 * stores its alias and the picture background, nil or "" the default
 * background; an alias this system cannot resolve stays in the record. */
@property (nonatomic, copy) NSString *backgroundPicture;

/* Icon positions: name -> NSValue of the icon centre in store
 * coordinates (origin top left, y down).  Making the state reads none: the
 * dictionary handed out reads them when it is first asked anything (its
 * count, a name), so a window that never looks at the positions reads
 * nothing, and for a folder likely to show freely placed icons they are read
 * ahead on a worker thread (S-VIEW-420). */
@property (nonatomic, readonly, copy) NSDictionary *iconPositions;
- (void)setIconPositions:(NSDictionary *)positions;

/* Settings Finder does not store: kept in the defaults under the folder's
 * key (S-VIEW-326, S-VIEW-333). */
- (id)remainderValueForKey:(NSString *)key;
- (void)setRemainderValue:(id)value forKey:(NSString *)key;

@property (nonatomic, readonly, getter=isDirty) BOOL dirty;

/* Writes what changed.  bars is the snapshot of the global bar flags
 * written into the window record (S-VIEW-316). */
- (void)saveWithBarSnapshot:(NSDictionary *)bars;

/* Whether folder stores are written on a volume of type: not on a network
 * share while the user's DSDontWriteNetworkStores is set, whose settings go
 * to the per-volume cache instead (S-VIEW-326); defaults may be nil. */
+ (BOOL)writesStoresOnFileSystemType:(NSString *)type defaults:(NSUserDefaults *)defaults;

/* The per-volume cache file that serves path. */
+ (NSString *)cacheFileForPath:(NSString *)path;
/* The cache file of the volume mounted at mountPoint holding a file system of type; the
 * device number is no input, as it changes on every insert (Q-C-0165). */
+ (NSString *)cacheFileForVolumeAtMountPoint:(NSString *)mountPoint fileSystemType:(NSString *)type;
/* The defaults key of a viewer of path (S-VIEW-333). */
+ (NSString *)defaultsKeyForPath:(NSString *)path spatial:(BOOL)spatial;
/* The key of the window with a uniquing number; 0 gives the plain key, so the
 * settings stored before extra windows had their own are still found. */
+ (NSString *)defaultsKeyForPath:(NSString *)path
                         spatial:(BOOL)spatial
                    uniqueNumber:(NSUInteger)number;
/* The lowest number (from 0) that none of the open windows of a folder
 * uses, given the NSNumbers of those windows. */
+ (NSUInteger)uniqueNumberAvoiding:(NSArray *)used;

@end
