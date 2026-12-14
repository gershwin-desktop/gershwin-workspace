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

/* The special mode bits; the values are those of the mode. */
typedef enum {
  InfoSpecialSetUID = 04000,
  InfoSpecialSetGID = 02000,
  InfoSpecialSticky = 01000
} InfoSpecial;

/* Keys of +unixInfoForPath:error:.  Values are NSNumber (unsigned long long)
 * except the times (NSDate) and the link target (NSString). */
extern NSString *const InfoUnixInode;
extern NSString *const InfoUnixDeviceMajor;
extern NSString *const InfoUnixDeviceMinor;
extern NSString *const InfoUnixLinkCount;
extern NSString *const InfoUnixSize;
/* st_blocks * 512 */
extern NSString *const InfoUnixAllocatedBytes;
extern NSString *const InfoUnixBlockCount;
extern NSString *const InfoUnixBlockSize;
/* Only present for character and block device files. */
extern NSString *const InfoUnixRdevMajor;
extern NSString *const InfoUnixRdevMinor;
extern NSString *const InfoUnixAccessTime;
extern NSString *const InfoUnixModifyTime;
extern NSString *const InfoUnixChangeTime;
/* Only present where the system and file system record it. */
extern NSString *const InfoUnixBirthTime;
/* Only present for a symbolic link. */
extern NSString *const InfoUnixLinkTarget;

/* lstat() facts, special bits and the octal mode are POSIX; Windows has
 * none of them, so that part of the window is compiled out there. */
#if !defined(_WIN32)
#define INFO_HAS_UNIX 1
#endif

/* ACLs exist on Linux (libacl) and FreeBSD (libc); the ACL part of the
 * window is compiled out elsewhere (OpenBSD has none). */
/* Disabled until the ACL part of the window is reworked: the code stays,
 * but INFO_HAS_ACL is never defined, so no ACL control appears and nothing
 * links libacl.  To re-enable, drop the "0 &&" and restore -lacl in the
 * Inspector and Tests/Inspector makefiles. */
#if 0 && defined(INFO_HAS_UNIX) && (defined(__linux__) || defined(__FreeBSD__))
#define INFO_HAS_ACL 1
#endif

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

/* The octal text of a mode as the mode field shows it: three digits, four
 * when a special bit is set. */
+ (NSString *)octalStringForMode:(unsigned long)mode;
/* NO unless the text is three or four octal digits; the mode then holds
 * the value. */
+ (BOOL)parseOctalMode:(NSString *)text mode:(unsigned long *)mode;
/* The execute (search) bit of a class. */
+ (BOOL)executeInMode:(unsigned long)mode forClass:(InfoClass)c;
+ (unsigned long)mode:(unsigned long)mode withExecute:(BOOL)execute forClass:(InfoClass)c;
+ (unsigned long)mode:(unsigned long)mode withSpecial:(InfoSpecial)bit enabled:(BOOL)enabled;

#ifdef INFO_HAS_UNIX
/* The facts lstat() gives (see the keys above); nil with an error when the
 * item cannot be examined.  Nothing is guessed: a key is absent when the
 * system does not know the value. */
+ (NSDictionary *)unixInfoForPath:(NSString *)path error:(NSError **)error;
#endif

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
/* Sets the whole mode, special bits included. */
- (BOOL)setPermissions:(unsigned long)mode error:(NSError **)error;
- (BOOL)setExecute:(BOOL)execute forClass:(InfoClass)c error:(NSError **)error;
- (BOOL)setSpecial:(InfoSpecial)bit enabled:(BOOL)enabled error:(NSError **)error;
#ifdef INFO_HAS_UNIX
- (NSDictionary *)unixInfoWithError:(NSError **)error;
#endif

#ifdef INFO_HAS_ACL
/* The access ACL as text, one entry per line; trivial is YES when it only
 * restates the mode.  NO with an error when it cannot be read (a file
 * system without ACLs, a symbolic link). */
- (BOOL)getACLText:(NSString **)text trivial:(BOOL *)trivial error:(NSError **)error;
- (BOOL)setACLText:(NSString *)text error:(NSError **)error;
#endif

@end
