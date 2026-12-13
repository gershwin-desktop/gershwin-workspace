/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* What one class of users may do with an item, as the Info window offers
 * it.  Execute is not a choice of its own: a folder that can be read can be
 * opened, and a program stays a program whatever access is chosen. */
typedef enum {
  InfoAccessNone = 0,
  InfoAccessReadOnly,
  InfoAccessWriteOnly,
  InfoAccessReadWrite
} InfoAccess;

/* The value is the shift of the class's bits in the permission mode. */
typedef enum { InfoClassOthers = 0, InfoClassGroup = 3, InfoClassOwner = 6 } InfoClass;

/* The facts the Info window shows about one item.  Free of AppKit so the
 * rules can be tested headless; sizes of folders are SummaryInfoModel's. */
@interface InfoModel : NSObject {
  NSString *_path;
  NSDictionary *_attributes;
  unsigned long long _volumeCapacity;
  unsigned long long _volumeAvailable;
  BOOL _isVolumeRoot;
}

/* nil when nothing is at the path; a link is described, not followed. */
+ (instancetype)modelForPath:(NSString *)path;

/* YES when the path is the root of a mounted file system: it lies on another
 * device than its parent, or it is "/", which is its own parent. */
+ (BOOL)getCapacity:(unsigned long long *)capacity
          available:(unsigned long long *)available
     ofVolumeAtPath:(NSString *)path;

+ (InfoAccess)accessInPermissions:(unsigned long)mode forClass:(InfoClass)c;
/* The mode with the class's read and write bits set to the access.  For a
 * folder the search bit follows read, so a readable folder can be opened;
 * a file keeps its execute bit. */
+ (unsigned long)permissions:(unsigned long)mode
                  withAccess:(InfoAccess)access
                    forClass:(InfoClass)c
                 isDirectory:(BOOL)dir;

/* What the Format line of a disk says for a file system type as the mount
 * table names it: the name people know the format by ("MS-DOS (FAT)" for
 * "vfat"); an unknown type stands as it is. */
+ (NSString *)formatDescriptionForFileSystemType:(NSString *)type;

/* Reads the attributes again; NO when the item is gone. */
- (BOOL)reload;

@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) BOOL isDirectory;
@property (nonatomic, readonly) BOOL isSymbolicLink;
@property (nonatomic, readonly) BOOL isVolumeRoot;
@property (nonatomic, readonly) unsigned long long volumeCapacity;
@property (nonatomic, readonly) unsigned long long volumeAvailable;
/* Size of a file; folders are summed by SummaryInfoModel. */
@property (nonatomic, readonly) unsigned long long fileSize;
@property (nonatomic, readonly) NSString *owner;
@property (nonatomic, readonly) NSString *group;
@property (nonatomic, readonly) NSDate *creationDate;
@property (nonatomic, readonly) NSDate *modificationDate;
@property (nonatomic, readonly) unsigned long permissions;
@property (nonatomic, readonly) NSString *linkDestination;
/* A symbolic link or a Finder alias file. */
@property (nonatomic, readonly) BOOL isAlias;
/* Where an alias leads: a link's destination as written, an alias file's
 * original; nil for anything else or an alias file whose original is gone. */
@property (nonatomic, readonly) NSString *originalPath;
/* The version an application gives (its short version, else the release
 * it was built as); nil for anything else. */
@property (nonatomic, readonly) NSString *applicationVersion;

- (InfoAccess)accessForClass:(InfoClass)c;
/* What the user running Workspace can do, whatever class grants it. */
- (InfoAccess)userAccess;
/* Only the owner and root may change who has access. */
- (BOOL)userCanChangePermissions;
- (BOOL)setAccess:(InfoAccess)access forClass:(InfoClass)c error:(NSError **)error;

@end
