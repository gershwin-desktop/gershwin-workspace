/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Written from the stat(2), statx(2), statvfs(3), fts(3), chmod(2),
 * chflags(2), ioctl_iflags(2), xattr(7) and extattr(2) manuals.
 */

#if defined(__linux__) && !defined(_GNU_SOURCE)
/* statx(2) and its birth time are GNU extensions. */
#define _GNU_SOURCE
#endif

#import "GWItemInfo.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWCollectionRules.h"
#import "GWDSStore.h"
#import "GWExtendedAttributes.h"
#import "GWFileCopier.h"
#import "GWHiddenPolicy.h"
#import "GWLocalization.h"
#import "GWStallGuard.h"

#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/types.h>
#include <unistd.h>
#if defined(__linux__)
#include <linux/fs.h>
#include <mntent.h>
#include <sys/ioctl.h>
#include <sys/sysmacros.h>
#else
#include <sys/mount.h>
#include <sys/param.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs, which has the same f_mntonname,
 * f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#endif
#if defined(__linux__)
#define GW_TIME(st, field) ((st).st_##field##tim)
#else
#define GW_TIME(st, field) ((st).st_##field##timespec)
#endif

static NSString *const CommentRecordCode = @"cmmt";

enum { FinderInfoLength = 32, FinderFlagsOffset = 8 };

#pragma mark - Extended attributes

/* Over GWCore's one attribute layer (GWExtendedAttributes), which adds the
 * namespace, keeps links unfollowed and answers ENOTSUP where the system
 * keeps no attributes. */
static NSData *ReadAttribute(NSString *path, NSString *name)
{
  const char *file = [path fileSystemRepresentation];
  const char *key = [[@"user." stringByAppendingString:name] UTF8String];
  ssize_t length = GWXattrGet(file, key, NULL, 0);
  if (length <= 0) {
    return nil;
  }
  NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)length];
  length = GWXattrGet(file, key, [data mutableBytes], [data length]);
  if (length < 0) {
    return nil;
  }
  [data setLength:(NSUInteger)length];
  return data;
}

/* The answer for an attribute that is not there: ENODATA on Linux,
 * ENOATTR on the BSDs. */
static BOOL IsMissingAttribute(int code)
{
#if defined(ENODATA)
  if (code == ENODATA) {
    return YES;
  }
#endif
#if defined(ENOATTR)
  if (code == ENOATTR) {
    return YES;
  }
#endif
  return NO;
}

/* data nil removes the attribute; a missing one is no failure then. */
static int WriteAttribute(NSString *path, NSString *name, NSData *data)
{
  const char *file = [path fileSystemRepresentation];
  const char *key = [[@"user." stringByAppendingString:name] UTF8String];
  if (data == nil) {
    if (GWXattrRemove(file, key) != 0 && !IsMissingAttribute(errno)) {
      return errno;
    }
    return 0;
  }
  return GWXattrSet(file, key, [data bytes], [data length]) == 0 ? 0 : errno;
}

/* The errno value behind a metadata write that failed. */
static int FailureCode(NSError *error)
{
  if ([[error domain] isEqualToString:NSPOSIXErrorDomain] && [error code] != 0) {
    return (int)[error code];
  }
  return EIO;
}

static NSString *ErrorText(int code)
{
  return code != 0 ? [NSString stringWithUTF8String:strerror(code)] : nil;
}

#pragma mark - Functions

NSString *GWAccessTitle(GWAccess access)
{
  switch (access) {
    case GWAccessReadWrite:
      return GWLocalized(@"Read & Write", @"access");
    case GWAccessReadOnly:
      return GWLocalized(@"Read only", @"access");
    case GWAccessWriteOnly:
      return GWLocalized(@"Write only (Drop Box)", @"access");
    case GWAccessNone:
      break;
  }
  return GWLocalized(@"No Access", @"access");
}

static unsigned ClassShift(GWAccessClass accessClass)
{
  return accessClass == GWAccessClassOwner ? 6 : (accessClass == GWAccessClassGroup ? 3 : 0);
}

GWAccess GWAccessFromMode(unsigned mode, GWAccessClass accessClass)
{
  unsigned bits = (mode >> ClassShift(accessClass)) & 7;
  BOOL read = (bits & 4) != 0;
  BOOL write = (bits & 2) != 0;
  if (read && write) {
    return GWAccessReadWrite;
  }
  if (read) {
    return GWAccessReadOnly;
  }
  return write ? GWAccessWriteOnly : GWAccessNone;
}

unsigned GWModeSettingAccess(unsigned mode, GWAccessClass accessClass, GWAccess access, BOOL folder)
{
  unsigned shift = ClassShift(accessClass);
  unsigned bits = (mode >> shift) & 7;
  BOOL read = access == GWAccessReadOnly || access == GWAccessReadWrite;
  BOOL write = access == GWAccessWriteOnly || access == GWAccessReadWrite;
  bits = (bits & 1) | (read ? 4 : 0) | (write ? 2 : 0);
  if (folder) {
    /* A folder is entered by whoever may read it, and a drop box must
     * still be entered to receive what is dropped into it. */
    bits = (bits & 6) | ((read || write) ? 1 : 0);
  }
  return (mode & ~(7u << shift)) | (bits << shift);
}

BOOL GWParseOctalMode(NSString *text, unsigned *mode)
{
  NSString *digits = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  NSUInteger length = [digits length];
  if (length < 3 || length > 4) {
    return NO;
  }
  unsigned value = 0;
  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [digits characterAtIndex:i];
    if (c < '0' || c > '7') {
      return NO;
    }
    value = value * 8 + (unsigned)(c - '0');
  }
  if (mode != NULL) {
    *mode = value;
  }
  return YES;
}

NSString *GWOctalModeText(unsigned mode)
{
  /* Three digits as people type them; a fourth only for the special bits. */
  return (mode & 07000) != 0 ? [NSString stringWithFormat:@"%04o", mode & 07777]
                             : [NSString stringWithFormat:@"%03o", mode & 0777];
}

NSString *GWVolumeFormatName(NSString *fileSystemType)
{
  /* Systems name some formats differently; both spellings map to one
   * name, and a format nobody would recognize is not shown at all. */
  static NSDictionary *names;
  if (names == nil) {
    names = @{
      @"vfat" : @"MS-DOS (FAT)",
      @"msdos" : @"MS-DOS (FAT)",
      @"msdosfs" : @"MS-DOS (FAT)",
      @"exfat" : @"ExFAT",
      @"ntfs" : @"Windows NT File System (NTFS)",
      @"ntfs3" : @"Windows NT File System (NTFS)",
      @"iso9660" : @"ISO 9660",
      @"cd9660" : @"ISO 9660",
      @"udf" : @"Universal Disk Format (UDF)",
      @"hfs" : @"HFS",
      @"hfsplus" : @"HFS Plus",
      @"apfs" : @"APFS",
      @"ext2" : @"Linux Ext2",
      @"ext3" : @"Linux Ext3",
      @"ext4" : @"Linux Ext4",
      @"btrfs" : @"Btrfs",
      @"xfs" : @"XFS",
      @"zfs" : @"ZFS",
      @"ufs" : @"UNIX File System (UFS)",
      @"ffs" : @"UNIX File System (UFS)",
      @"nfs" : @"Network File System (NFS)",
      @"nfs4" : @"Network File System (NFS)",
      @"cifs" : @"Windows File Sharing (SMB)",
      @"smbfs" : @"Windows File Sharing (SMB)",
      @"tmpfs" : @"Memory (tmpfs)"
    };
  }
  if (fileSystemType == nil) {
    return nil;
  }
  return [names objectForKey:[fileSystemType lowercaseString]];
}

NSString *GWGroupedNumber(unsigned long long value)
{
  NSString *digits = [NSString stringWithFormat:@"%llu", value];
  NSString *separator = [[NSLocale currentLocale] objectForKey:NSLocaleGroupingSeparator];
  NSMutableString *grouped = [NSMutableString string];
  NSUInteger length = [digits length];
  for (NSUInteger i = 0; i < length; i++) {
    if (i > 0 && (length - i) % 3 == 0) {
      [grouped appendString:[separator length] > 0 ? separator : @","];
    }
    [grouped appendFormat:@"%C", [digits characterAtIndex:i]];
  }
  return grouped;
}

NSDictionary *GWBundleInfoAtPath(NSString *path)
{
  NSArray *plists = @[
    @"Resources/Info-gnustep.plist", @"Contents/Info.plist", @"Resources/Info.plist",
    @"Info-gnustep.plist", @"Info.plist"
  ];
  for (NSString *relative in plists) {
    NSDictionary *info =
        [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:relative]];
    if ([info isKindOfClass:[NSDictionary class]]) {
      return info;
    }
  }
  return nil;
}

NSString *GWBundleVersionAtPath(NSString *path)
{
  NSDictionary *info = GWBundleInfoAtPath(path);
  for (NSString *key in
       @[ @"CFBundleShortVersionString", @"CFBundleVersion", @"ApplicationRelease" ]) {
    id version = [info objectForKey:key];
    if ([version isKindOfClass:[NSString class]] && [version length] > 0) {
      return version;
    }
  }
  return nil;
}

NSString *const GWInfoSizePendingText =
    GWLocalizedNoop(@"Calculating...", @"size of a folder being counted");

/* Kilobytes and up count in thousands and are rounded, not rounded up: a 12
 * byte file that takes one 4096 byte block is "4 KB". */
NSString *GWInfoSizeText(unsigned long long bytes, BOOL brief)
{
  if (bytes == 0) {
    return GWLocalized(@"Zero bytes", @"size of an empty file");
  }
  if (bytes < 1000) {
    return GWInfoBytesText(bytes);
  }
  NSArray *units = @[ @"KB", @"MB", @"GB", @"TB", @"PB" ];
  double value = bytes / 1e3;
  NSUInteger unit = 0;
  while (round(value) >= 1000 && unit + 1 < [units count]) {
    value /= 1000;
    unit++;
  }
  /* Kilobytes are whole; the brief form (the header) also drops the
   * decimal from three digits on. */
  BOOL decimal = unit > 0 && !(brief && round(value) >= 100);
  NSString *text = decimal ? [NSString stringWithFormat:@"%.1f", value]
                           : [NSString stringWithFormat:@"%.0f", value];
  if ([text hasSuffix:@".0"]) {
    text = [text substringToIndex:[text length] - 2];
  }
  NSString *separator = [[NSLocale currentLocale] objectForKey:NSLocaleDecimalSeparator];
  if ([separator length] > 0) {
    text = [text stringByReplacingOccurrencesOfString:@"." withString:separator];
  }
  return [NSString stringWithFormat:@"%@ %@", text, [units objectAtIndex:unit]];
}

NSString *GWInfoBytesText(unsigned long long bytes)
{
  return bytes == 1 ? GWLocalized(@"1 byte", @"size")
                    : [NSString stringWithFormat:GWLocalized(@"%llu bytes", @"size"), bytes];
}

/* A disk's figure with its exact byte count, "1.1 GB (1061441536 bytes)". */
static NSString *GWVolumeSizeText(unsigned long long bytes)
{
  return [NSString stringWithFormat:@"%@ (%@)", GWInfoSizeText(bytes, NO), GWInfoBytesText(bytes)];
}

NSString *GWSizeOnDiskText(unsigned long long onDisk, unsigned long long bytes)
{
  return [NSString
      stringWithFormat:GWLocalized(@"%@ on disk (%@)", @"size of a file in the Info window"),
                       GWInfoSizeText(onDisk, NO), GWInfoBytesText(bytes)];
}

static NSString *DateText(NSDate *date, NSDateFormatterStyle style)
{
  if (date == nil) {
    return @"";
  }
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setFormatterBehavior:NSDateFormatterBehavior10_4];
  [formatter setDateStyle:style];
  [formatter setTimeStyle:NSDateFormatterShortStyle];
  return [formatter stringFromDate:date];
}

static NSDate *DateFromSpec(struct timespec spec)
{
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)spec.tv_sec +
                                               (NSTimeInterval)spec.tv_nsec / 1e9];
}

#pragma mark - Locking

/* The item opened for a flag change: never through a link, and without
 * blocking on a device or a FIFO. */
static int OpenForFlags(NSString *path)
{
  return open([path fileSystemRepresentation], O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
}

/* -1 when the file system has no immutable flag to read. */
static int ReadLocked(NSString *path, const struct stat *st)
{
#if defined(__linux__)
  if (S_ISLNK(st->st_mode)) {
    return -1;
  }
  int fd = OpenForFlags(path);
  if (fd < 0) {
    return -1;
  }
  int flags = 0;
  int result = ioctl(fd, FS_IOC_GETFLAGS, &flags);
  close(fd);
  if (result != 0) {
    return -1;
  }
  return (flags & FS_IMMUTABLE_FL) != 0 ? 1 : 0;
#elif defined(UF_IMMUTABLE)
  return (st->st_flags & UF_IMMUTABLE) != 0 ? 1 : 0;
#else
  return -1;
#endif
}

/* Changes the flag on an open descriptor; 0 or an errno value. */
static int SetLockedOnDescriptor(int fd, BOOL locked)
{
#if defined(__linux__)
  int flags = 0;
  if (ioctl(fd, FS_IOC_GETFLAGS, &flags) != 0) {
    return errno;
  }
  flags = locked ? (flags | FS_IMMUTABLE_FL) : (flags & ~FS_IMMUTABLE_FL);
  return ioctl(fd, FS_IOC_SETFLAGS, &flags) == 0 ? 0 : errno;
#elif defined(UF_IMMUTABLE)
  struct stat st;
  if (fstat(fd, &st) != 0) {
    return errno;
  }
  unsigned long flags = locked ? (st.st_flags | UF_IMMUTABLE) : (st.st_flags & ~UF_IMMUTABLE);
  return fchflags(fd, flags) == 0 ? 0 : errno;
#else
  return ENOTSUP;
#endif
}

#pragma mark - The model

@implementation GWItemInfo {
  struct stat _stat;
  NSData *_finderInfo;
  NSString *_linkTarget;
  NSDate *_accessDate;
  NSDate *_changeDate;
  BOOL _userMetadataRead;
}

@synthesize comment = _comment;
@synthesize tags = _tags;
@synthesize ownerName = _ownerName;
@synthesize groupName = _groupName;

+ (instancetype)infoForPath:(NSString *)path
{
  struct stat st;
  if (path == nil || lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  return [[self alloc] initWithPath:path stat:&st];
}

+ (NSString *)commentForPath:(NSString *)path
{
  struct stat st;
  if (path == nil || lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  /* A link's comment is none, as -readUserMetadata has it. */
  if (S_ISLNK(st.st_mode)) {
    return @"";
  }
  return [[GSFileMetadata metadataForFileAtPath:path] finderComment] ?: @"";
}

- (instancetype)initWithPath:(NSString *)path stat:(const struct stat *)st
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _path = [path copy];
  _name = [[path lastPathComponent] copy];
  _stat = *st;
  _isFolder = S_ISDIR(st->st_mode);
  _isSymbolicLink = S_ISLNK(st->st_mode);
  _size = (unsigned long long)st->st_size;
  _sizeOnDisk = (unsigned long long)st->st_blocks * 512;
  _mode = (unsigned)(st->st_mode & 07777);
  _modificationDate = DateFromSpec(GW_TIME(*st, m));
  _accessDate = DateFromSpec(GW_TIME(*st, a));
  _changeDate = DateFromSpec(GW_TIME(*st, c));
  [self readBirthTime];
  [self readFinderInformation];
  [self readVolume];
  [self readOwnership];
  [self readKind];
  int locked = ReadLocked(path, st);
  _lockingSupported = locked >= 0;
  _locked = locked > 0;
  return self;
}

- (void)readBirthTime
{
#if defined(__linux__) && defined(STATX_BTIME)
  struct statx sx;
  if (statx(AT_FDCWD, [_path fileSystemRepresentation], AT_SYMLINK_NOFOLLOW, STATX_BTIME, &sx) ==
          0 &&
      (sx.stx_mask & STATX_BTIME) != 0) {
    _creationDate =
        [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)sx.stx_btime.tv_sec +
                                              (NSTimeInterval)sx.stx_btime.tv_nsec / 1e9];
  }
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  /* A file system that keeps no birth time reports zero or less. */
  if (_stat.st_birthtimespec.tv_sec > 0) {
    _creationDate = DateFromSpec(_stat.st_birthtimespec);
  }
#endif
}

- (void)readFinderInformation
{
  if (_isSymbolicLink) {
    char buffer[PATH_MAX];
    ssize_t length = readlink([_path fileSystemRepresentation], buffer, sizeof(buffer));
    /* A target that fills the buffer may have been cut: refused, not
     * shown truncated. */
    if (length >= 0 && (size_t)length < sizeof(buffer)) {
      _linkTarget =
          [[NSFileManager defaultManager] stringWithFileSystemRepresentation:buffer
                                                                      length:(NSUInteger)length];
    }
    _originalPath = _linkTarget;
  }
  _finderInfo = _isSymbolicLink ? nil : GWReadFinderInfo(_path);
  unsigned flags = [self finderFlags];
  _label = (GWLabel)((flags & GWFinderFlagLabelMask) >> 1);
  _extensionHidden = (flags & GWFinderFlagExtensionHidden) != 0;
  _stationery = !_isFolder && (flags & GWFinderFlagStationery) != 0;
  _isAlias = _isSymbolicLink || (!_isFolder && (flags & GWFinderFlagIsAlias) != 0);
  /* An alias may keep its Finder information in a sidecar, and its
   * original is where the record leads, not a link text (S-ALIAS-206).
   * The flags just read are what +isAliasFileAtPath: would read again for a
   * regular file, so they decide without a second read. */
  if (!_isSymbolicLink && !_isFolder && S_ISREG(_stat.st_mode) &&
      (flags & GWFinderFlagIsAlias) != 0) {
    _isAlias = YES;
    _originalPath = [GWAlias originalOfItemAtPath:_path];
  }
}

/* The comment and tags as the attributes keep them, or the attributes in a
 * sidecar's entry 9 where the volume refuses attributes.  They are read
 * when first asked for: a Summary Info panel for thousands of items needs
 * neither, and reading them was a seventh of its time. */
- (void)readUserMetadata
{
  if (_userMetadataRead) {
    return;
  }
  _userMetadataRead = YES;
  GSFileMetadata *metadata = _isSymbolicLink ? nil : [GSFileMetadata metadataForFileAtPath:_path];
  _comment = [metadata finderComment] ?: @"";
  _tags = [metadata userTags] ?: @[];
}

- (NSString *)comment
{
  [self readUserMetadata];
  return _comment;
}

- (NSArray *)tags
{
  [self readUserMetadata];
  return _tags;
}

- (unsigned)finderFlags
{
  return GWFinderFlagsOf(_finderInfo);
}

- (void)readVolume
{
  NSString *parent = [_path stringByDeletingLastPathComponent];
  struct stat parentStat;
  _isVolumeRoot = [_path isEqualToString:@"/"] ||
                  (_isFolder && lstat([parent fileSystemRepresentation], &parentStat) == 0 &&
                   parentStat.st_dev != _stat.st_dev);
  _displayName = [_path isEqualToString:@"/"] ? @"System Disk" : _name;
  if (!_isVolumeRoot) {
    return;
  }
  struct statvfs vfs;
  if (statvfs([_path fileSystemRepresentation], &vfs) == 0) {
    unsigned long long unit = vfs.f_frsize > 0 ? vfs.f_frsize : vfs.f_bsize;
    _volumeCapacity = (unsigned long long)vfs.f_blocks * unit;
    _volumeAvailable = (unsigned long long)vfs.f_bavail * unit;
    /* What is not available to the user counts as used, so the three add up. */
    _volumeUsed = _volumeCapacity > _volumeAvailable ? _volumeCapacity - _volumeAvailable : 0;
  }
  _volumeFormat = GWVolumeFormatName([self fileSystemType]);
}

- (NSString *)fileSystemType
{
#if defined(__linux__)
  FILE *table = setmntent("/proc/self/mounts", "r");
  if (table == NULL) {
    return nil;
  }
  NSString *type = nil;
  struct mntent entry;
  /* A buffer of this read's own: other threads read the table at the
   * same time, and getmntent(3) shares one buffer per process. */
  char line[4 * PATH_MAX];
  const char *target = [_path fileSystemRepresentation];
  /* The last mount on a point is the one in effect. */
  while (getmntent_r(table, &entry, line, sizeof(line)) != NULL) {
    if (strcmp(entry.mnt_dir, target) == 0) {
      type = [NSString stringWithUTF8String:entry.mnt_type];
    }
  }
  endmntent(table);
  return type;
#else
  struct statfs fs;
  if (statfs([_path fileSystemRepresentation], &fs) != 0) {
    return nil;
  }
  return [NSString stringWithUTF8String:fs.f_fstypename];
#endif
}

/* The names are looked up when asked for: the user and group databases are
 * slow on some systems (a file read or a service call per lookup), and a
 * Summary Info panel for thousands of items asks for none of them.  The
 * reentrant lookups serve the reader thread of that panel as well. */
- (NSString *)ownerName
{
  if (_ownerName == nil) {
    char buffer[4096];
    struct passwd entry;
    struct passwd *user = NULL;
    if (getpwuid_r(_stat.st_uid, &entry, buffer, sizeof(buffer), &user) != 0) {
      user = NULL;
    }
    _ownerName = user != NULL && user->pw_name != NULL
                     ? [NSString stringWithUTF8String:user->pw_name]
                     : [NSString stringWithFormat:@"%u", (unsigned)_stat.st_uid];
  }
  return _ownerName;
}

- (NSString *)groupName
{
  if (_groupName == nil) {
    char buffer[4096];
    struct group entry;
    struct group *group = NULL;
    if (getgrgid_r(_stat.st_gid, &entry, buffer, sizeof(buffer), &group) != 0) {
      group = NULL;
    }
    _groupName = group != NULL && group->gr_name != NULL
                     ? [NSString stringWithUTF8String:group->gr_name]
                     : [NSString stringWithFormat:@"%u", (unsigned)_stat.st_gid];
  }
  return _groupName;
}

- (void)readOwnership
{
  const char *path = [_path fileSystemRepresentation];
  BOOL read = access(path, R_OK) == 0;
  BOOL write = access(path, W_OK) == 0;
  _currentUserAccess = read && write
                           ? GWAccessReadWrite
                           : (read ? GWAccessReadOnly : (write ? GWAccessWriteOnly : GWAccessNone));
  uid_t me = geteuid();
  BOOL mine = me == 0 || me == _stat.st_uid;
  /* A mode change would follow the link and alter its target. */
  _canChangePermissions = mine && !_isSymbolicLink;
  /* User attributes need write access, which a locked item lacks only
   * until the writer unlocks it.  Where attributes are refused the "._"
   * sidecar keeps the Finder information instead. */
  _canWriteFinderInfo = !_isSymbolicLink && (mine || write);
  _hasHideableExtension = !_isFolder && [[_name pathExtension] length] > 0;
  NSString *parent = [_path stringByDeletingLastPathComponent];
  _canRename = !_isVolumeRoot && ([self finderFlags] & GWFinderFlagNameLocked) == 0 &&
               access([parent fileSystemRepresentation], W_OK) == 0;
}

- (void)readKind
{
  NSString *extension = [[_name pathExtension] lowercaseString];
  _isApplication = _isFolder && [extension isEqualToString:@"app"];
  if (_isVolumeRoot) {
    _kindDescription = GWLocalized(@"Volume", @"kind of a disk");
  }
  else if (_isAlias) {
    _kindDescription = GWLocalized(@"Alias", @"kind of a file");
  }
  else {
    _kindDescription = [[GWItem itemAtPath:_path] kindDescription];
  }
  if (_isApplication) {
    _version = GWBundleVersionAtPath(_path);
  }
}

#pragma mark - Rows

- (NSString *)headerSizeText
{
  if (_isVolumeRoot) {
    return GWInfoSizeText(_volumeUsed, YES);
  }
  /* The list view's Size column text, so an item never shows two sizes
   * (Operations.md 2.6, note 5). */
  return _isFolder ? @"--" : GWInfoSizeText(_sizeOnDisk, YES);
}

- (NSArray *)generalRowsWithFolderSize:(NSString *)sizeText
{
  NSMutableArray *rows = [NSMutableArray array];
  void (^add)(NSString *, NSString *) = ^(NSString *caption, NSString *text) {
    [rows addObject:@[ caption, text ?: @"" ]];
  };
  add(GWLocalizedNoop(@"Kind:", @"caption in the Info window"), _kindDescription);
  if (_isVolumeRoot) {
    if (_volumeFormat != nil) {
      add(GWLocalizedNoop(@"Format:", @"caption in the Info window"), _volumeFormat);
    }
    add(GWLocalizedNoop(@"Capacity:", @"caption in the Info window"),
        GWVolumeSizeText(_volumeCapacity));
    add(GWLocalizedNoop(@"Available:", @"caption in the Info window"),
        GWVolumeSizeText(_volumeAvailable));
    add(GWLocalizedNoop(@"Used:", @"caption in the Info window"), GWVolumeSizeText(_volumeUsed));
  }
  else if (_isFolder) {
    add(GWLocalizedNoop(@"Size:", @"caption in the Info window"),
        sizeText ?: GWLocalizedKey(GWInfoSizePendingText));
  }
  else {
    add(GWLocalizedNoop(@"Size:", @"caption in the Info window"),
        GWSizeOnDiskText(_sizeOnDisk, _size));
  }
  add(GWLocalizedNoop(@"Where:", @"caption in the Info window"),
      [_path stringByDeletingLastPathComponent]);
  if (_creationDate != nil) {
    add(GWLocalizedNoop(@"Created:", @"caption in the Info window"),
        DateText(_creationDate, NSDateFormatterLongStyle));
  }
  add(GWLocalizedNoop(@"Modified:", @"caption in the Info window"),
      DateText(_modificationDate, NSDateFormatterLongStyle));
  if (_isApplication && _version != nil) {
    add(GWLocalizedNoop(@"Version:", @"caption in the Info window"), _version);
  }
  if (_isAlias) {
    add(GWLocalizedNoop(@"Original:", @"caption in the Info window"), _originalPath);
  }
  return rows;
}

- (NSArray *)unixRows
{
  NSMutableArray *rows = [NSMutableArray array];
  void (^add)(NSString *, NSString *) = ^(NSString *caption, NSString *text) {
    [rows addObject:@[ caption, text ]];
  };
  add(GWLocalizedNoop(@"Inode:", @"caption in the Info window"),
      [NSString stringWithFormat:@"%llu", (unsigned long long)_stat.st_ino]);
  add(GWLocalizedNoop(@"Device:", @"caption in the Info window"),
      [NSString stringWithFormat:@"%u, %u", (unsigned)major(_stat.st_dev),
                                 (unsigned)minor(_stat.st_dev)]);
  add(GWLocalizedNoop(@"Links:", @"caption in the Info window"),
      [NSString stringWithFormat:@"%llu", (unsigned long long)_stat.st_nlink]);
  add(GWLocalizedNoop(@"Size:", @"caption in the Info window"), GWInfoBytesText(_size));
  add(GWLocalizedNoop(@"On disk:", @"caption in the Info window"),
      [NSString
          stringWithFormat:GWLocalized(@"%@ in %llu blocks", @"Unix section of the Info window"),
                           GWInfoBytesText(_sizeOnDisk), (unsigned long long)_stat.st_blocks]);
  add(GWLocalizedNoop(@"Block size:", @"caption in the Info window"),
      GWInfoBytesText((unsigned long long)_stat.st_blksize));
  if (S_ISCHR(_stat.st_mode) || S_ISBLK(_stat.st_mode)) {
    add(GWLocalizedNoop(@"Device numbers:", @"caption in the Info window"),
        [NSString stringWithFormat:@"%u, %u", (unsigned)major(_stat.st_rdev),
                                   (unsigned)minor(_stat.st_rdev)]);
  }
  add(GWLocalizedNoop(@"Accessed:", @"caption in the Info window"),
      DateText(_accessDate, NSDateFormatterMediumStyle));
  add(GWLocalizedNoop(@"Modified:", @"caption in the Info window"),
      DateText(_modificationDate, NSDateFormatterMediumStyle));
  add(GWLocalizedNoop(@"Changed:", @"caption in the Info window"),
      DateText(_changeDate, NSDateFormatterMediumStyle));
  if (_creationDate != nil) {
    add(GWLocalizedNoop(@"Born:", @"caption in the Info window"),
        DateText(_creationDate, NSDateFormatterMediumStyle));
  }
  if (_linkTarget != nil) {
    add(GWLocalizedNoop(@"Link target:", @"caption in the Info window"), _linkTarget);
  }
  return rows;
}

- (BOOL)isSameStateAs:(GWItemInfo *)other
{
  if (other == nil) {
    return NO;
  }
  return _stat.st_dev == other->_stat.st_dev && _stat.st_ino == other->_stat.st_ino &&
         [_modificationDate isEqual:other->_modificationDate] &&
         [_changeDate isEqual:other->_changeDate] && [_path isEqualToString:other->_path];
}

@end

#pragma mark - Writing

@implementation GWItemInfo (Writing)

+ (BOOL)performUnlocked:(NSString *)path block:(BOOL (^)(void))block
{
  struct stat st;
  BOOL wasLocked = lstat([path fileSystemRepresentation], &st) == 0 && ReadLocked(path, &st) > 0;
  if (wasLocked) {
    [self setLocked:NO ofPath:path needsElevation:NULL error:NULL];
  }
  BOOL done = block();
  if (wasLocked) {
    [self setLocked:YES ofPath:path needsElevation:NULL error:NULL];
  }
  return done;
}

+ (BOOL)setComment:(NSString *)comment ofPath:(NSString *)path error:(NSString **)error
{
  __block int failure = 0;
  BOOL empty = [comment length] == 0;
  BOOL written = [self performUnlocked:path
                                 block:^BOOL {
                                   /* The attribute, or the sidecar where it is refused. */
                                   GSFileMetadata *metadata = [[GSFileMetadata alloc] init];
                                   NSError *problem = nil;
                                   [metadata setFinderComment:empty ? nil : comment];
                                   if (![metadata writeToFileAtPath:path error:&problem]) {
                                     failure = FailureCode(problem);
                                   }
                                   return failure == 0;
                                 }];
  if (!written) {
    if (error != NULL) {
      *error = ErrorText(failure);
    }
    return NO;
  }
  NSString *folder = [path stringByDeletingLastPathComponent];
  if (![self setCommentRecords:@{ [path lastPathComponent] : empty ? @"" : comment }
                      inFolder:folder]) {
    if (error != NULL) {
      *error = @"The comment could not be stored in the folder.";
    }
    return NO;
  }
  return YES;
}

/* Readers show a comment only when the folder's store has its record; a
 * store that cannot be read is never replaced, and one that would not
 * change is not written. */
+ (BOOL)setCommentRecords:(NSDictionary *)comments inFolder:(NSString *)folder
{
  NSString *storePath = [folder stringByAppendingPathComponent:@".DS_Store"];
  GWDSStore *store = [GWDSStore storeAtPath:storePath];
  if (store == nil) {
    return YES;
  }
  NSSet *codes = [NSSet setWithObject:CommentRecordCode];
  BOOL changed = NO;
  for (NSString *name in comments) {
    NSString *comment = [comments objectForKey:name];
    if ([comment length] == 0) {
      if ([store recordForName:name code:CommentRecordCode] != nil) {
        [store removeRecordsForName:name codes:codes];
        changed = YES;
      }
    }
    else if (![[store stringForName:name code:CommentRecordCode] isEqualToString:comment]) {
      [store setString:comment forName:name code:CommentRecordCode];
      changed = YES;
    }
  }
  return !changed || [store writeToPath:storePath];
}

/* Changes the Finder flags word: the bits of mask become those of value. */
+ (BOOL)setFinderFlags:(unsigned)value
                  mask:(unsigned)mask
                ofPath:(NSString *)path
                 error:(NSString **)error
{
  __block int failure = 0;
  BOOL written =
      [self performUnlocked:path
                      block:^BOOL {
                        failure = GWWriteFinderInfo(
                            path, GWFinderInfoWithFlags(GWReadFinderInfo(path), value, mask));
                        return failure == 0;
                      }];
  if (!written && error != NULL) {
    *error = ErrorText(failure);
  }
  return written;
}

+ (BOOL)setFinderFlag:(unsigned)flag on:(BOOL)on ofPath:(NSString *)path error:(NSString **)error
{
  return [self setFinderFlags:on ? flag : 0 mask:flag ofPath:path error:error];
}

+ (BOOL)setLabel:(GWLabel)label ofPath:(NSString *)path error:(NSString **)error
{
  __block int failure = 0;
  BOOL written = [self
      performUnlocked:path
                block:^BOOL {
                  /* The colour tag goes with the flag bits, so a system that
                   * shows tags shows the same colour; other tags stay. */
                  /* An item with no metadata yet reads as nil. */
                  GSFileMetadata *metadata =
                      [GSFileMetadata metadataForFileAtPath:path] ?: [[GSFileMetadata alloc] init];
                  NSError *problem = nil;
                  [metadata
                      setLabelNumber:[GSFileMetadata labelForFinderColor:(unsigned)label & 7u]];
                  if (![metadata writeToFileAtPath:path error:&problem]) {
                    failure = FailureCode(problem);
                  }
                  return failure == 0;
                }];
  if (!written && error != NULL) {
    *error = ErrorText(failure);
  }
  return written;
}

+ (BOOL)setTags:(NSArray *)tags ofPath:(NSString *)path error:(NSString **)error
{
  __block int failure = 0;
  BOOL written = [self performUnlocked:path
                                 block:^BOOL {
                                   GSFileMetadata *metadata = [[GSFileMetadata alloc] init];
                                   NSError *problem = nil;
                                   [metadata setUserTags:[tags count] > 0 ? tags : nil];
                                   if (![metadata writeToFileAtPath:path error:&problem]) {
                                     failure = FailureCode(problem);
                                   }
                                   return failure == 0;
                                 }];
  if (!written && error != NULL) {
    *error = ErrorText(failure);
  }
  return written;
}

+ (BOOL)setMode:(unsigned)mode ofPath:(NSString *)path error:(NSString **)error
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    if (error != NULL) {
      *error = ErrorText(errno);
    }
    return NO;
  }
  /* chmod would follow the link and change its target; a link has no
   * permissions of its own, and lstat succeeded, so errno says nothing. */
  if (S_ISLNK(st.st_mode)) {
    if (error != NULL) {
      *error = @"The permissions of a symbolic link cannot be changed.";
    }
    return NO;
  }
  __block int failure = 0;
  BOOL written =
      [self performUnlocked:path
                      block:^BOOL {
                        if (chmod([path fileSystemRepresentation], (mode_t)(mode & 07777)) != 0) {
                          failure = errno;
                          return NO;
                        }
                        return YES;
                      }];
  if (!written && error != NULL) {
    *error = ErrorText(failure);
  }
  return written;
}

+ (BOOL)setLocked:(BOOL)locked
            ofPath:(NSString *)path
    needsElevation:(BOOL *)elevated
             error:(NSString **)error
{
  if (elevated != NULL) {
    *elevated = NO;
  }
  int fd = OpenForFlags(path);
  if (fd < 0) {
    if (error != NULL) {
      *error = ErrorText(errno);
    }
    return NO;
  }
  int failure = SetLockedOnDescriptor(fd, locked);
  close(fd);
  if (failure == 0) {
    return YES;
  }
#if defined(__linux__)
  /* The immutable flag needs a capability an ordinary user lacks. */
  if (failure == EPERM && geteuid() != 0 && elevated != NULL) {
    *elevated = YES;
  }
#endif
  if (error != NULL) {
    *error = ErrorText(failure);
  }
  return NO;
}

+ (int)helperSetLocked:(BOOL)locked ofPath:(NSString *)path invokingUser:(uid_t)invokingUser
{
  if (![path isAbsolutePath]) {
    return EINVAL;
  }
  /* The checks and the change act on one open descriptor, so a path
   * swapped after the check cannot redirect the change. */
  int fd = OpenForFlags(path);
  if (fd < 0) {
    return errno;
  }
  struct stat st;
  int failure = 0;
  if (fstat(fd, &st) != 0) {
    failure = errno;
  }
  else if (!(S_ISREG(st.st_mode) || S_ISDIR(st.st_mode))) {
    failure = EINVAL;
  }
  else if (st.st_uid != invokingUser) {
    failure = EPERM;
  }
  else {
    failure = SetLockedOnDescriptor(fd, locked);
  }
  close(fd);
  return failure;
}

@end

#pragma mark - Size counting

@implementation GWSizeCounter {
  NSArray *_paths;
  void (^_handler)(GWSizeCounter *);
  volatile BOOL _cancelled;
}

- (instancetype)initWithPaths:(NSArray *)paths
{
  self = [super init];
  if (self != nil) {
    _paths = [paths copy];
  }
  return self;
}

- (void)startWithHandler:(void (^)(GWSizeCounter *))handler
{
  _handler = [handler copy];
  [NSThread detachNewThreadSelector:@selector(countInBackground) toTarget:self withObject:nil];
}

- (void)cancel
{
  _cancelled = YES;
  _handler = nil;
}

- (void)countInBackground
{
  @autoreleasepool {
    [self runSynchronously];
    [self performSelectorOnMainThread:@selector(deliver) withObject:nil waitUntilDone:NO];
  }
}

/* On the main thread: whoever waits is told there, and the handler (with
 * what it holds) is let go there too. */
- (void)deliver
{
  void (^handler)(GWSizeCounter *) = _handler;
  _handler = nil;
  if (!_cancelled && handler != nil) {
    handler(self);
  }
}

- (void)runSynchronously
{
  NSUInteger count = [_paths count];
  char **roots = calloc(count + 1, sizeof(char *));
  if (roots == NULL) {
    return;
  }
  for (NSUInteger i = 0; i < count; i++) {
    roots[i] = strdup([[_paths objectAtIndex:i] fileSystemRepresentation]);
  }
  unsigned long long bytes = 0;
  unsigned long long blocks = 0;
  NSUInteger items = 0;
  /* Links are not followed, so a link into another disk does not count
   * that disk. */
  FTS *walk = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
  if (walk != NULL) {
    FTSENT *entry;
    while (!_cancelled && (entry = fts_read(walk)) != NULL) {
      if (entry->fts_info == FTS_DP) {
        continue;
      }
      /* Items as the window lists them: what is never shown, and all
       * below it, is none, though its bytes are on the disk all the same. */
      entry->fts_number = 0;
      if (entry->fts_level > 0 && entry->fts_parent->fts_number != 0) {
        entry->fts_number = 1;
      }
      else if (entry->fts_level > 0) {
        @autoreleasepool {
          NSString *name = [[NSFileManager defaultManager]
              stringWithFileSystemRepresentation:entry->fts_name
                                          length:entry->fts_namelen];
          if ([GWHiddenPolicy isAlwaysHiddenName:name]) {
            entry->fts_number = 1;
          }
          else {
            items++;
          }
        }
      }
      if (entry->fts_info == FTS_F && entry->fts_statp != NULL) {
        bytes += (unsigned long long)entry->fts_statp->st_size;
        blocks += (unsigned long long)entry->fts_statp->st_blocks;
      }
    }
    fts_close(walk);
  }
  for (NSUInteger i = 0; i < count; i++) {
    free(roots[i]);
  }
  free(roots);
  _bytes = bytes;
  _bytesOnDisk = blocks * 512;
  _items = items;
  _finished = !_cancelled;
}

@end

#pragma mark - Shared attribute access

NSData *GWReadExtendedAttribute(NSString *path, NSString *name)
{
  return ReadAttribute(path, name);
}

int GWWriteExtendedAttribute(NSString *path, NSString *name, NSData *data)
{
  return WriteAttribute(path, name, data);
}

unsigned GWFinderFlagsOf(NSData *finderInfo)
{
  if ([finderInfo length] < FinderFlagsOffset + 2) {
    return 0;
  }
  const unsigned char *bytes = [finderInfo bytes];
  return ((unsigned)bytes[FinderFlagsOffset] << 8) | bytes[FinderFlagsOffset + 1];
}

NSData *GWFinderInfoWithFlags(NSData *finderInfo, unsigned flags, unsigned mask)
{
  NSMutableData *info = [NSMutableData dataWithLength:FinderInfoLength];
  [info replaceBytesInRange:NSMakeRange(0, MIN([finderInfo length], (NSUInteger)FinderInfoLength))
                  withBytes:[finderInfo bytes]];
  unsigned word = (GWFinderFlagsOf(info) & ~mask) | (flags & mask);
  unsigned char *bytes = [info mutableBytes];
  bytes[FinderFlagsOffset] = (unsigned char)(word >> 8);
  bytes[FinderFlagsOffset + 1] = (unsigned char)word;
  return info;
}

NSData *GWFinderInfoWithLocation(NSData *finderInfo, NSPoint point)
{
  NSMutableData *info = [NSMutableData dataWithLength:FinderInfoLength];
  [info replaceBytesInRange:NSMakeRange(0, MIN([finderInfo length], (NSUInteger)FinderInfoLength))
                  withBytes:[finderInfo bytes]];
  unsigned char *bytes = [info mutableBytes];
  /* v at bytes 10-11, h at bytes 12-13, big-endian. */
  int16_t v = (int16_t)point.y;
  int16_t h = (int16_t)point.x;
  bytes[10] = (unsigned char)((uint16_t)v >> 8);
  bytes[11] = (unsigned char)v;
  bytes[12] = (unsigned char)((uint16_t)h >> 8);
  bytes[13] = (unsigned char)h;
  return info;
}

BOOL GWFinderInfoLocation(NSData *finderInfo, NSPoint *point)
{
  if ([finderInfo length] < 14) {
    return NO;
  }
  const unsigned char *b = [finderInfo bytes];
  int16_t v = (int16_t)((b[10] << 8) | b[11]);
  int16_t h = (int16_t)((b[12] << 8) | b[13]);
  *point = NSMakePoint(h, v);
  return h != 0 || v != 0;
}

/* The extensions the old application treats as one item, measured by
 * what its column view shows for an empty folder of each name.  A
 * framework is looked into, as its headers and versions are browsed. */
BOOL GWNameIsPackage(NSString *name)
{
  /* A plain table: the rule is also asked on worker threads. */
  static const char *const extensions[] = {
    "app",   "bundle", "plugin",     "service",     "prefpane",    "gorm",
    "nib",   "rtfd",   "wdgt",       "xcodeproj",   "xcworkspace", "playground",
    "saver", "kext",   "mdimporter", "qlgenerator", "component",   "appex",
    "xpc",   "dsym",   "pages",      "key",         "numbers",     "photoslibrary"
  };
  const char *extension = [[[name pathExtension] lowercaseString] UTF8String];
  for (size_t i = 0; extension != NULL && i < sizeof(extensions) / sizeof(*extensions); i++) {
    if (strcmp(extension, extensions[i]) == 0) {
      return YES;
    }
  }
  return NO;
}

static BOOL PathIsPackage(NSString *path)
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] || !folder) {
    return NO;
  }
  return GWNameIsPackage(path) ||
         (GWFinderFlagsOf(GWReadFinderInfo(path)) & GWFinderFlagHasBundle) != 0;
}

BOOL GWPathIsPackage(NSString *path)
{
  /* Asked while lists and menus are drawn.  On a share that does not
   * answer, the name alone decides rather than the application waiting. */
  NSNumber *answer = nil;
  if (![GWStallGuard
          performWork:^id {
            return @(PathIsPackage(path));
          }
              forPath:path
               result:&answer
                 late:nil]) {
    return GWNameIsPackage(path);
  }
  return [answer boolValue];
}

BOOL GWPathOpensContents(NSString *path)
{
  struct stat st;
  if (stat([path fileSystemRepresentation], &st) != 0) {
    return YES;
  }
  return S_ISREG(st.st_mode) || S_ISDIR(st.st_mode);
}

NSData *GWReadFinderInfo(NSString *path)
{
  /* GWAlias reads the attribute first and the sidecar second. */
  NSData *info = [GWAlias finderInfoAtPath:path];
  return [info length] >= FinderInfoLength ? info : nil;
}

int GWWriteFinderInfo(NSString *path, NSData *info)
{
  /* GSFileMetadata writes the attribute, or the sidecar where attributes
   * are refused or the volume is read by systems that only see sidecars;
   * a sidecar there is updated, its fork and attributes kept. */
  GSFileMetadata *metadata = [[GSFileMetadata alloc] init];
  NSError *problem = nil;
  [metadata setFinderInfo:info];
  return [metadata writeToFileAtPath:path error:&problem] ? 0 : FailureCode(problem);
}
