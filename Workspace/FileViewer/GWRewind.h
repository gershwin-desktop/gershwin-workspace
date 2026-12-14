/*
 * GWRewind.h - past versions of a folder from its ZFS snapshots.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_REWIND_H
#define GW_REWIND_H

#import <Foundation/Foundation.h>

/* The NextBSD job that takes and prunes the snapshots of home folders
 * (org.nextbsd.rewind) and reads ~/Library/Rewind/Schedule. */
extern NSString *const GWRewindToolPath;

/* One snapshot of the dataset a folder is on, with that folder as it was
 * then. */
@interface GWRewindSnapshot : NSObject
{
  NSString *_name;
  NSString *_folderPath;
  NSDate *_date;
}

- (id)initWithName:(NSString *)name folderPath:(NSString *)folderPath;

/* The snapshot's name, as in <dataset>@<name>. */
- (NSString *)name;

/* When it was taken, for snapshots named rewind-YYYYMMDD-HHMMSS (local
 * time, as the rewind job names them); nil for any other name. */
- (NSDate *)date;
- (BOOL)isRewindSnapshot;

/* The folder as it was in this snapshot, below .zfs/snapshot/<name>. */
- (NSString *)folderPath;

@end

/* The time a rewind-YYYYMMDD-HHMMSS name stands for, or nil when the name
 * is not exactly of that form or not a real date. */
NSDate *GWRewindDateFromSnapshotName(NSString *name);

/* The root of the dataset path is on, the folder holding .zfs/snapshot, or
 * nil when there is none on the same file system, or when path already is
 * inside a snapshot (snapshots are read-only and have no snapshots). */
NSString *GWRewindSnapshotRoot(NSString *path);

/* The snapshots in which folder existed: dated ones newest first, then the
 * others by name.  Empty when the folder is not on a dataset with
 * snapshots. */
NSArray *GWRewindSnapshotsOfFolder(NSString *folder);

/* Where restoring an item named name into folder puts it: its own name
 * while free, else "<name> (restored)", "<name> (restored 2)", ... before
 * the extension, so nothing in the folder is ever replaced. */
NSString *GWRewindRestorePath(NSString *name, NSString *folder);

/* Copies the item at snapshotItem into folder, at GWRewindRestorePath.
 * Returns the new path, or nil with error set. */
NSString *GWRewindRestoreItem(NSString *snapshotItem, NSString *folder, NSError **error);

/* The schedule the rewind job reads from <home>/Library/Rewind/Schedule:
 * key=value lines; the last line for a key counts and a value outside the
 * allowed ones means the default, exactly as the job reads it. */
@interface GWRewindSchedule : NSObject
{
  NSString *_home;
  BOOL _enabled;
  NSString *_frequency;
  NSString *_time;
  int _keepDays;
  BOOL _thin;
  BOOL _beforeUpdate;
  BOOL _removeWhenLow;
  NSArray *_otherLines;
}

/* Whether the schedule means anything for home: it is a dataset of its own
 * (home/.zfs/snapshot) and the rewind job is installed at toolPath. */
+ (BOOL)isAvailableForHome:(NSString *)home toolPath:(NSString *)toolPath;

/* The schedule as the file in home has it, the job's defaults where it
 * says nothing. */
- (id)initWithHome:(NSString *)home;

- (NSString *)schedulePath;

- (BOOL)isEnabled;
- (void)setEnabled:(BOOL)flag;
/* One of 15m, hourly, daily, weekly. */
- (NSString *)frequency;
- (void)setFrequency:(NSString *)frequency;
/* HH:MM, when daily and weekly snapshots are taken. */
- (NSString *)time;
- (void)setTime:(NSString *)time;
/* One of 7, 14, 30, 90. */
- (int)keepDays;
- (void)setKeepDays:(int)days;
- (BOOL)thinsOut;
- (void)setThinsOut:(BOOL)flag;
- (BOOL)snapshotsBeforeUpdate;
- (void)setSnapshotsBeforeUpdate:(BOOL)flag;
- (BOOL)removesOldestWhenLow;
- (void)setRemovesOldestWhenLow:(BOOL)flag;

+ (NSArray *)frequencies;
+ (NSArray *)keepDayChoices;

/* Writes every setting, keeping the lines for keys this does not know.
 * Values that are not allowed are refused with NO and nothing written. */
- (BOOL)writeWithError:(NSError **)error;

/* Asks the job for a snapshot on its next run (Library/Rewind/SnapshotNow). */
- (BOOL)requestSnapshotNowWithError:(NSError **)error;

/* What the job last wrote to Library/Rewind/Status (count, latest, used),
 * or nil when it has written nothing. */
- (NSDictionary *)status;

@end

#endif
