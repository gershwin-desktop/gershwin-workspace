/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Everything an Info window shows about one item, read once (Operations.md
 * 2.6, note 2): attributes, Finder information, Unix facts and, for a disk,
 * its capacity.  The window never calls the file system itself, so each
 * rule of S-INSP-102 to S-INSP-110 is a value here and a row there.
 *
 * The writers below are the metadata layer the Info windows edit through
 * (note 4).  Each one leaves a locked item locked (S-INSP-206). */

#import "GWItem.h"
#import <Foundation/Foundation.h>

/* What one class of users may do with an item (S-INSP-108). */
typedef NS_ENUM(NSInteger, GWAccess) {
  GWAccessNone = 0,
  GWAccessReadOnly,
  GWAccessWriteOnly, /* a drop box */
  GWAccessReadWrite
};

typedef NS_ENUM(NSInteger, GWAccessClass) {
  GWAccessClassOwner = 0,
  GWAccessClassGroup,
  GWAccessClassOthers
};

/* "Read & Write", "Read only", "Write only (Drop Box)", "No Access". */
NSString *GWAccessTitle(GWAccess access);
/* The access the read and write bits of one class give. */
GWAccess GWAccessFromMode(unsigned mode, GWAccessClass accessClass);
/* mode with the read and write bits of one class set for access.  A folder
 * is searched by its read access, and a write-only folder keeps its search
 * bit, so a drop box still receives files (S-INSP-210).  A file's execute
 * bit is left as it is. */
unsigned GWModeSettingAccess(unsigned mode, GWAccessClass accessClass, GWAccess access,
                             BOOL folder);
/* Three or four octal digits, as "755" or "4755"; NO for anything else. */
BOOL GWParseOctalMode(NSString *text, unsigned *mode);
/* The four digits of the permission and special bits, "0755". */
NSString *GWOctalModeText(unsigned mode);

/* The name people know for a file-system type ("MS-DOS (FAT)" for vfat and
 * msdosfs), or nil when it is not known (S-INSP-103). */
NSString *GWVolumeFormatName(NSString *fileSystemType);
/* A count with thousands separators: "1,234,567". */
NSString *GWGroupedNumber(unsigned long long value);
/* A size as the Info windows write it: thousands, rounded, "Zero bytes", "4 KB",
 * "1.5 MB".  brief drops the decimal from three digits on, as the header does. */
NSString *GWInfoSizeText(unsigned long long bytes, BOOL brief);
/* What a folder's Size row says until its count is done. */
extern NSString *const GWInfoSizePendingText;
/* "12 bytes", "1 byte". */
NSString *GWInfoBytesText(unsigned long long bytes);
/* "1.2 MB on disk (1234567 bytes)" (S-INSP-104). */
NSString *GWSizeOnDiskText(unsigned long long onDisk, unsigned long long bytes);
/* The information property list of a bundle in either layout, read as a
 * plain file: an NSBundle stays in the toolkit's table for good, so a
 * bundle that is only looked at is never made one (Q-B-0125). */
NSDictionary *GWBundleInfoAtPath(NSString *path);
/* A bundle's short version, else its build version; nil for neither. */
NSString *GWBundleVersionAtPath(NSString *path);

@interface GWItemInfo : NSObject

/* nil when the item does not exist or cannot be examined. */
+ (instancetype)infoForPath:(NSString *)path;

/* The comment of the item at path, as -comment gives it, read without the
 * rest of the information: a list writes it in every row.  nil when there
 * is no such item. */
+ (NSString *)commentForPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly, copy) NSString *name;
/* As the item is shown: a disk by its label, the root as "System Disk". */
@property (nonatomic, readonly, copy) NSString *displayName;

@property (nonatomic, readonly) BOOL isFolder;
@property (nonatomic, readonly) BOOL isSymbolicLink;
/* A Finder alias file or a symbolic link (S-INSP-102). */
@property (nonatomic, readonly) BOOL isAlias;
@property (nonatomic, readonly) BOOL isVolumeRoot;
@property (nonatomic, readonly) BOOL isApplication;

@property (nonatomic, readonly, copy) NSString *kindDescription;
@property (nonatomic, readonly) unsigned long long size;
@property (nonatomic, readonly) unsigned long long sizeOnDisk;
@property (nonatomic, readonly, strong) NSDate *modificationDate;
/* nil where the system records no birth time. */
@property (nonatomic, readonly, strong) NSDate *creationDate;
/* Applications only: the short version, else the release. */
@property (nonatomic, readonly, copy) NSString *version;
/* Aliases and links: where they lead, as written for a link; nil when the
 * original of an alias is unknown. */
@property (nonatomic, readonly, copy) NSString *originalPath;

/* Finder information (S-INSP-102, 105, 203, 207, 208). */
@property (nonatomic, readonly) GWLabel label;
@property (nonatomic, readonly) BOOL extensionHidden;
@property (nonatomic, readonly) BOOL stationery;
@property (nonatomic, readonly, copy) NSString *comment;
/* The tags, colour tags included, in the order stored; empty for none. */
@property (nonatomic, readonly, copy) NSArray *tags;
/* A file with an extension (a folder's extension is part of what it is). */
@property (nonatomic, readonly) BOOL hasHideableExtension;
/* Comment, label, stationery and hidden extension can be written. */
@property (nonatomic, readonly) BOOL canWriteFinderInfo;
@property (nonatomic, readonly) BOOL canRename;

/* The user-immutable flag (S-INSP-205). */
@property (nonatomic, readonly) BOOL lockingSupported;
@property (nonatomic, readonly) BOOL locked;

/* Ownership and permissions (S-INSP-108 to 110, 210). */
@property (nonatomic, readonly) unsigned mode; /* permission and special bits */
@property (nonatomic, readonly, copy) NSString *ownerName;
@property (nonatomic, readonly, copy) NSString *groupName;
@property (nonatomic, readonly) GWAccess currentUserAccess;
@property (nonatomic, readonly) BOOL canChangePermissions;

/* Disks only (S-INSP-103); format nil when unknown. */
@property (nonatomic, readonly, copy) NSString *volumeFormat;
@property (nonatomic, readonly) unsigned long long volumeCapacity;
@property (nonatomic, readonly) unsigned long long volumeAvailable;
@property (nonatomic, readonly) unsigned long long volumeUsed;

/* The rows of the General section before its controls, as pairs of caption
 * and text (S-INSP-102, 103).  The Size row of a folder reads sizeText. */
- (NSArray *)generalRowsWithFolderSize:(NSString *)sizeText;
/* The rows of the Unix section; unknown facts are left out (S-INSP-110). */
- (NSArray *)unixRows;
/* The header's size: the list view's text, "--" for a folder. */
- (NSString *)headerSizeText;
/* Whether the item is the same one: same identity and same dates. */
- (BOOL)isSameStateAs:(GWItemInfo *)other;

@end

/* The metadata writers.  Each answers NO with a reason, nil when none is
 * known; a locked item is unlocked for the write and locked again. */
@interface GWItemInfo (Writing)
+ (BOOL)setComment:(NSString *)comment ofPath:(NSString *)path error:(NSString **)error;
/* Only the comment records in folder's store, one write for all: names to
 * comments, an empty comment removing the name's record (S-OPS-320). */
+ (BOOL)setCommentRecords:(NSDictionary *)comments inFolder:(NSString *)folder;
+ (BOOL)setFinderFlag:(unsigned)flag on:(BOOL)on ofPath:(NSString *)path error:(NSString **)error;
+ (BOOL)setMode:(unsigned)mode ofPath:(NSString *)path error:(NSString **)error;
/* The colour label in the Finder flags (S-CORE-026, S-INSP-203); the other
 * bytes of the Finder information are kept. */
+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path error:(NSString **)error;
/* Replaces the tags; an empty array or nil removes them. */
+ (BOOL)setTags:(NSArray *)tags ofPath:(NSString *)path error:(NSString **)error;
/* Without privilege where the system allows it; elevated answers YES for a
 * change that needs the privileged helper (Linux). */
+ (BOOL)setLocked:(BOOL)locked
            ofPath:(NSString *)path
    needsElevation:(BOOL *)elevated
             error:(NSString **)error;
/* Runs block with the item unlocked when it is locked (S-INSP-206). */
+ (BOOL)performUnlocked:(NSString *)path block:(BOOL (^)(void))block;
/* The privileged helper's work: path must be absolute and name a regular
 * file or folder (never a link) owned by invokingUser; the item is opened
 * once and the open descriptor changed.  Answers 0 or an errno value. */
+ (int)helperSetLocked:(BOOL)locked ofPath:(NSString *)path invokingUser:(uid_t)invokingUser;
@end

/* The bits of the Finder flags word, the big-endian word at byte 8 of the
 * Finder information. */
enum {
  GWFinderFlagLabelMask = 0x000E,
  GWFinderFlagExtensionHidden = 0x0010,
  GWFinderFlagHasCustomIcon = 0x0400,
  GWFinderFlagStationery = 0x0800,
  GWFinderFlagNameLocked = 0x1000,
  GWFinderFlagHasBundle = 0x2000,
  GWFinderFlagInvisible = 0x4000,
  GWFinderFlagIsAlias = 0x8000
};
/* The one package rule (Q-A-0270): a folder is a package by the extension of
 * its name, or by the has-bundle Finder flag whatever its name. */
BOOL GWNameIsPackage(NSString *name);
BOOL GWPathIsPackage(NSString *path);
/* Whether the item at path is opened for its contents: a file or folder,
 * also through links.  A FIFO, socket or device is not, as reading a FIFO
 * waits for a writer that may never come (Q-A-0224).  A missing path is
 * answered YES, for the system to report. */
BOOL GWPathOpensContents(NSString *path);
/* The flags of the Finder information; 0 when it is too short to hold them. */
unsigned GWFinderFlagsOf(NSData *finderInfo);
/* The 32 bytes of finderInfo (zeros where it has none) with the bits of mask
 * set as in flags. */
NSData *GWFinderInfoWithFlags(NSData *finderInfo, unsigned flags, unsigned mask);
/* The 32 bytes of finderInfo with fdLocation (the icon position) set to
 * point, in whole points truncated toward zero; the other bytes stay. */
NSData *GWFinderInfoWithLocation(NSData *finderInfo, NSPoint point);
/* Whether finderInfo holds an icon position, and which: (0, 0) is what
 * other systems write by default, so it means none. */
BOOL GWFinderInfoLocation(NSData *finderInfo, NSPoint *point);

/* Counts below items in the background (S-INSP-104, 401): regular files'
 * bytes and blocks, without following links, and the items below. */
@interface GWSizeCounter : NSObject
- (instancetype)initWithPaths:(NSArray *)paths;
/* handler runs once on the main thread, unless cancelled first. */
- (void)startWithHandler:(void (^)(GWSizeCounter *counter))handler;
- (void)cancel;
/* Counts on the calling thread; for tests and small selections. */
- (void)runSynchronously;
@property (nonatomic, readonly) unsigned long long bytes;
@property (nonatomic, readonly) unsigned long long bytesOnDisk;
/* Every entry below the paths as a window lists it, the paths themselves
 * not counted: names that are never shown (the store, sidecars), and what
 * is below them, are left out (S-INSP-104). */
@property (nonatomic, readonly) NSUInteger items;
@property (nonatomic, readonly) BOOL finished;
@end

/* The extended attribute access the writers above use, shared with the
 * other metadata of Core (aliases, Operations.md part 5).  name is the
 * attribute's own name ("com.apple.FinderInfo"), without a namespace; a
 * link is never followed.  The reader answers nil for a missing or
 * unreadable attribute.  The writer answers 0 or an errno value (ENOTSUP
 * where the system keeps no attributes) and removes the attribute for nil
 * data. */
NSData *GWReadExtendedAttribute(NSString *path, NSString *name);
int GWWriteExtendedAttribute(NSString *path, NSString *name, NSData *data);

/* The 32 bytes of Finder information of an item: the extended attribute,
 * else entry 9 of its "._" sidecar, so systems and file systems without
 * attributes (OpenBSD, FAT) keep labels and alias flags too (S-CORE-026,
 * S-ALIAS-002).  nil when the item has none. */
NSData *GWReadFinderInfo(NSString *path);
/* Writes them as the attribute; where the system or the file system
 * refuses attributes, into the sidecar, keeping the resource fork and the
 * attributes it holds.  Answers 0 or an errno value. */
int GWWriteFinderInfo(NSString *path, NSData *info);
