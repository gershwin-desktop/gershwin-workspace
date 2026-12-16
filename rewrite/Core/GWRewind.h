/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rewind (Views.md section 4.8, S-VIEW-341, S-VIEW-350 to S-VIEW-362): the
 * past versions of a folder that ZFS snapshots hold, restoring from them
 * without replacing anything, and the schedule file of the system job that
 * takes them.  Foundation only, so it is tested on plain folders laid out
 * as .zfs/snapshot. */

#import <Foundation/Foundation.h>

/* The installed snapshot job (S-VIEW-352). */
extern NSString *const GWRewindJobPath;

/* The folder holding .zfs/snapshot for folder, on folder's own file
 * system, or nil (S-VIEW-350).  Cheap: no snapshot is looked into. */
NSString *GWRewindSnapshotRoot(NSString *folder);

/* The local time a name of the form rewind-YYYYMMDD-HHMMSS stands for, or
 * nil when it is not exactly that or no real time (S-VIEW-351). */
NSDate *GWRewindDateOfSnapshotName(NSString *name);

/* One snapshot that holds a copy of the folder asked about. */
@interface GWRewindSnapshot : NSObject
@property (nonatomic, readonly, copy) NSString *name;
/* The folder as the snapshot holds it. */
@property (nonatomic, readonly, copy) NSString *folderPath;
/* nil for an undated name. */
@property (nonatomic, readonly) NSDate *date;
/* The date in the user's locale, else the raw name (S-VIEW-354). */
- (NSString *)title;
@end

/* The snapshots holding folder, dated ones newest first, then the others
 * by name (S-VIEW-351).  Looks into every snapshot, so never on the main
 * thread (S-VIEW-357). */
NSArray *GWRewindSnapshotsOfFolder(NSString *folder);

/* The names a snapshot's copy of a folder shows: no dot names, in the
 * localized case-insensitive order (S-VIEW-354). */
NSArray *GWRewindItemNames(NSString *snapshotFolder);

/* Where an item named name lands in folder: its own name while no entry
 * takes it, else "STEM (restored).EXT", "STEM (restored 2).EXT" and so on
 * (S-VIEW-341). */
NSString *GWRewindRestorePath(NSString *name, NSString *folder);

/* Copies the item name of snapshotFolder into folder (S-VIEW-358).
 * Answers the new path, or nil with a sentence in error; a partial copy is
 * removed again. */
NSString *GWRewindRestoreItem(NSString *name, NSString *snapshotFolder, NSString *folder,
                              NSString **error);

/* The schedule the job reads from Library/Rewind/Schedule in a home
 * folder (S-VIEW-359 to S-VIEW-362). */
@interface GWRewindSchedule : NSObject

/* The home folder is a snapshot root of its own and the job at jobPath is
 * installed (S-VIEW-352). */
+ (BOOL)isAvailableForHome:(NSString *)home jobPath:(NSString *)jobPath;

/* "15m", "hourly", "daily", "weekly": the order of the pop-up. */
+ (NSArray *)frequencies;
/* 7, 14, 30, 90: the order of the pop-up. */
+ (NSArray *)keepChoices;

/* The file as the job reads it, defaults where it says nothing. */
- (instancetype)initWithHome:(NSString *)home;

@property (nonatomic) BOOL enabled;
@property (nonatomic, copy) NSString *frequency;
@property (nonatomic, copy) NSString *time;
@property (nonatomic) NSInteger keepDays;
@property (nonatomic) BOOL thin;
@property (nonatomic) BOOL beforeUpdate;
@property (nonatomic) BOOL removeWhenLow;

/* Every value is one the job accepts. */
- (BOOL)isValid;
/* Writes the file atomically, keeping the lines of other keys; refuses an
 * invalid schedule without writing (S-VIEW-361). */
- (BOOL)writeWithError:(NSString **)error;
/* Asks the job for a snapshot on its next run (S-VIEW-362). */
- (BOOL)requestSnapshotNowWithError:(NSString **)error;
/* What the job last reported, nil when nothing (S-VIEW-362). */
- (NSDictionary *)status;
/* The sheet's status line for status (S-VIEW-359); empty for nil. */
+ (NSString *)textForStatus:(NSDictionary *)status;

@end

/* The spinner and status line of the Rewind window, shared by a listing
 * and a restore that may overlap (S-VIEW-356). */
@interface GWRewindActivity : NSObject
@property (nonatomic, readonly, getter=isBusy) BOOL busy;
@property (nonatomic, readonly, getter=isListing) BOOL listing;
@property (nonatomic, readonly, getter=isRestoring) BOOL restoring;
@property (nonatomic, readonly, copy) NSString *status;
- (void)listingStarted;
- (void)listingEndedWithCount:(NSUInteger)snapshots;
- (void)restoreStarted;
- (void)restoreEndedWithCount:(NSUInteger)restored;
@end
