/*
 * GWVolumeNaming.h - the one place that knows what a disk is called and
 * gives it a new name.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * A disk goes by its file system label, as on the classic desktop, not by
 * the name of the folder it is mounted on. Workspace hands the shared
 * instance to FSNodeRep, so every view asks it through -[FSNode name].
 */

#import <Foundation/Foundation.h>
/* FSNodeRep.h declares AppKit types (cell image positions). */
#import <AppKit/AppKit.h>

#import "FSNodeRep.h"

@interface GWVolumeNaming : NSObject <FSNVolumeNaming> {
  NSLock *_lock;
  NSArray *_labelDirectories;
  /* Mount point -> mount table entry, read when first needed after a
     change of the mount table. */
  NSDictionary *_mounts;
  /* Mount point -> label, or NSNull for a file system without one. */
  NSMutableDictionary *_labels;
}

+ (GWVolumeNaming *)sharedNaming;

/* Reads labels from the entries of "directories" (tests give their own);
 * the shared instance uses the system's label directories. */
- (id)initWithLabelDirectories:(NSArray *)directories;

/* The label a label directory's entry name stands for: udev writes the
 * bytes it does not keep as \xNN (a space is "\x20"). */
+ (NSString *)labelFromDirectoryEntryName:(NSString *)entryName;

/* The label of the file system on "device": the label directory entry
 * that is, or links to, that device; nil when there is none. */
- (NSString *)labelOfDevice:(NSString *)device;

/* The mount point's table entry has changed (something was mounted or
 * unmounted): labels are read again. */
- (void)mountTableDidChange;

- (BOOL)canRenameVolumeAtPath:(NSString *)path;

/* Writes "name" as the label of the file system mounted at "path", asking
 * for the administrator password; posts FSNVolumeNameDidChangeNotification
 * on success. */
- (BOOL)renameVolumeAtPath:(NSString *)path toName:(NSString *)name error:(NSString **)message;

@end
