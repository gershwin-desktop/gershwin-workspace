/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Written from the public descriptions of the version 2 alias record, the
 * resource fork, the Finder information and AppleDouble version 2, and the
 * stat(2), fts(3) and xattr(7) manuals.
 */

#import "GWAlias.h"
#import "GWFileCopier.h"
#import "GWItemInfo.h"

#include <errno.h>
#include <fcntl.h>
#include <fts.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const FinderInfoAttribute = @"com.apple.FinderInfo";
static NSString *const ResourceForkAttribute = @"com.apple.ResourceFork";

enum {
  /* The record (S-ALIAS-005). */
  RecordHeaderLength = 150,
  RecordVolumeNameMax = 27,
  RecordTargetNameMax = 63,
  TagParentName = 0,
  TagIDPath = 1,
  TagColonPath = 2,
  TagUnicodeName = 14,
  TagUnicodeVolume = 15,
  TagPath = 18,
  TagMountPoint = 19,
  TagEnd = 0xFFFF,
  /* The resource fork (S-ALIAS-004). */
  ForkDataOffset = 256,
  ForkMapHeader = 28,
  /* Finder information (S-ALIAS-003). */
  FinderInfoLength = 32,
  FinderFlagsOffset = 8,
  FinderFlagIsAlias = 0x8000,
  AliasFinderFlags = 0x8400,
  /* AppleDouble version 2. */
  AppleDoubleMagic = 0x00051607,
  AppleDoubleVersion = 0x00020000,
  AppleDoubleHeader = 26,
  AppleDoubleEntryLength = 12,
  EntryResourceFork = 2,
  EntryFinderInfo = 9,
  /* The search of S-ALIAS-101. */
  SearchDepth = 3,
  SearchBudget = 10000
};

/* A record is a few hundred bytes; anything far larger is not one. */
static const NSUInteger MetadataMax = 1024 * 1024;

#pragma mark - Bytes

static void Put16(NSMutableData *data, unsigned value)
{
  unsigned char b[2] = { (unsigned char)(value >> 8), (unsigned char)value };
  [data appendBytes:b length:2];
}

static void Put32(NSMutableData *data, uint32_t value)
{
  unsigned char b[4] = { (unsigned char)(value >> 24), (unsigned char)(value >> 16),
                         (unsigned char)(value >> 8), (unsigned char)value };
  [data appendBytes:b length:4];
}

static void Set32(NSMutableData *data, NSUInteger at, uint32_t value)
{
  unsigned char *b = (unsigned char *)[data mutableBytes] + at;
  b[0] = (unsigned char)(value >> 24);
  b[1] = (unsigned char)(value >> 16);
  b[2] = (unsigned char)(value >> 8);
  b[3] = (unsigned char)value;
}

static uint16_t Get16(const unsigned char *b)
{
  return (uint16_t)((b[0] << 8) | b[1]);
}

static uint32_t Get32(const unsigned char *b)
{
  return ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | b[3];
}

/* A name in the Finder encoding: a colon separates path components
 * there, so a colon inside a name is written as a slash. */
static NSData *ShortName(NSString *name, NSUInteger limit)
{
  NSString *hfs = [name stringByReplacingOccurrencesOfString:@":" withString:@"/"];
  NSData *data = [hfs dataUsingEncoding:NSMacOSRomanStringEncoding allowLossyConversion:YES];
  if (data == nil) {
    data = [NSData data];
  }
  if (limit > 0 && [data length] > limit) {
    data = [data subdataWithRange:NSMakeRange(0, limit)];
  }
  return data;
}

/* A length byte, the name, and zeros up to the field's size. */
static void PutPascal(NSMutableData *data, NSString *name, NSUInteger limit)
{
  NSData *bytes = ShortName(name, limit);
  unsigned char length = (unsigned char)[bytes length];
  [data appendBytes:&length length:1];
  [data appendData:bytes];
  [data increaseLengthBy:limit - [bytes length]];
}

static NSString *GetPascal(const unsigned char *b, NSUInteger limit)
{
  NSUInteger length = MIN((NSUInteger)b[0], limit);
  NSString *name = [[NSString alloc] initWithBytes:b + 1
                                            length:length
                                          encoding:NSMacOSRomanStringEncoding];
  return [name stringByReplacingOccurrencesOfString:@"/" withString:@":"];
}

static void PutTag(NSMutableData *data, unsigned tag, NSData *value)
{
  Put16(data, tag);
  Put16(data, (unsigned)[value length]);
  [data appendData:value];
  if ([value length] & 1) {
    [data increaseLengthBy:1];
  }
}

static NSData *UnicodeTag(NSString *name)
{
  NSMutableData *data = [NSMutableData data];
  NSUInteger count = [name length];
  Put16(data, (unsigned)count);
  for (NSUInteger i = 0; i < count; i++) {
    Put16(data, [name characterAtIndex:i]);
  }
  return data;
}

static NSString *GetUnicode(NSData *value)
{
  const unsigned char *b = [value bytes];
  if ([value length] < 2) {
    return nil;
  }
  NSUInteger count = Get16(b);
  if (2 + count * 2 > [value length]) {
    return nil;
  }
  unichar *characters = malloc(count * sizeof(unichar) + 1);
  for (NSUInteger i = 0; i < count; i++) {
    characters[i] = Get16(b + 2 + i * 2);
  }
  NSString *name = [[NSString alloc] initWithCharacters:characters length:count];
  free(characters);
  return name;
}

static NSString *UTF8Of(NSData *value)
{
  return [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
}

static NSError *PosixError(int code, NSString *path)
{
  return GWPOSIXError(code, path);
}

static BOOL Fail(NSError **error, int code, NSString *path)
{
  if (error != NULL) {
    *error = PosixError(code, path);
  }
  return NO;
}

#pragma mark - Names

NSString *GWAliasName(NSString *name, BOOL folder, BOOL (^isTaken)(NSString *candidate))
{
  NSString *base = name;
  NSString *extension = @"";
  NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
  /* A leading dot starts a hidden name, not an extension; a folder's
   * extension is part of what it is called. */
  if (!folder && dot.location != NSNotFound && dot.location > 0 &&
      dot.location + 1 < [name length]) {
    base = [name substringToIndex:dot.location];
    extension = [name substringFromIndex:dot.location];
  }
  NSString *candidate = [NSString stringWithFormat:@"%@ alias%@", base, extension];
  for (NSUInteger n = 2; isTaken(candidate); n++) {
    candidate = [NSString stringWithFormat:@"%@ alias %lu%@", base, (unsigned long)n, extension];
  }
  return candidate;
}

#pragma mark - Paths

/* The topmost folder above path on its device (S-ALIAS-006). */
static NSString *MountPointOf(NSString *path, dev_t device)
{
  NSString *current = path;
  while (![current isEqualToString:@"/"]) {
    NSString *parent = [current stringByDeletingLastPathComponent];
    struct stat st;
    if (stat([parent fileSystemRepresentation], &st) != 0 || st.st_dev != device) {
      return current;
    }
    current = parent;
  }
  return @"/";
}

static NSString *JoinMount(NSString *mount, NSString *relative)
{
  NSString *joined = [mount isEqualToString:@"/"] ? [@"/" stringByAppendingString:relative]
                                                  : [mount stringByAppendingString:relative];
  if ([joined length] > 1 && [joined hasSuffix:@"/"]) {
    joined = [joined substringToIndex:[joined length] - 1];
  }
  return joined;
}

@implementation GWAlias {
  /* Tag 0, kept for writing; readers need no more than the ids. */
  NSString *_parentName;
}

+ (instancetype)aliasForPath:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  NSString *name = [standard lastPathComponent];
  /* Links in the folders lead somewhere else on disk; the item itself is
   * taken as it is. */
  NSString *folder = [[standard stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath];
  NSString *full =
      [standard isEqualToString:@"/"] ? @"/" : [folder stringByAppendingPathComponent:name];
  struct stat st;
  if (lstat([full fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  GWAlias *alias = [[self alloc] init];
  alias->_isFolder = S_ISDIR(st.st_mode);
  alias->_targetName = [full isEqualToString:@"/"] ? @"" : name;
  alias->_targetID = (uint32_t)st.st_ino;
  NSString *mount = MountPointOf(full, st.st_dev);
  alias->_mountPoint = mount;
  alias->_volumeName = [mount isEqualToString:@"/"] ? @"System Disk" : [mount lastPathComponent];
  NSString *relative = [full substringFromIndex:[mount length]];
  if ([mount isEqualToString:@"/"]) {
    /* The startup volume's paths have no leading slash. */
    relative = [full substringFromIndex:1];
  }
  else if ([relative length] == 0) {
    relative = @"/";
  }
  alias->_posixPath = relative;
  alias->_targetPath = full;
  struct stat pst;
  NSString *parent = [full stringByDeletingLastPathComponent];
  if (![full isEqualToString:@"/"] && stat([parent fileSystemRepresentation], &pst) == 0) {
    alias->_parentID = (uint32_t)pst.st_ino;
  }
  alias->_parentName =
      [parent isEqualToString:@"/"] ? alias->_volumeName : [parent lastPathComponent];
  return alias;
}

/* "Volume:folder:name", the Finder's own form of the path. */
- (NSString *)colonPath
{
  NSMutableArray *parts = [NSMutableArray arrayWithObject:_volumeName];
  for (NSString *part in [_posixPath pathComponents]) {
    if (![part isEqualToString:@"/"]) {
      [parts addObject:[part stringByReplacingOccurrencesOfString:@":" withString:@"/"]];
    }
  }
  return [parts componentsJoinedByString:@":"];
}

- (NSData *)record
{
  NSMutableData *data = [NSMutableData data];
  Put32(data, 0); /* creator */
  Put16(data, 0); /* length, set below */
  Put16(data, 2);
  Put16(data, _isFolder ? 1 : 0);
  PutPascal(data, _volumeName, RecordVolumeNameMax);
  Put32(data, 0); /* volume date: unknown */
  [data appendBytes:"H+" length:2];
  Put16(data, 0); /* fixed disk */
  Put32(data, _parentID);
  PutPascal(data, _targetName, RecordTargetNameMax);
  Put32(data, _targetID);
  Put32(data, 0); /* creation date: unknown */
  Put32(data, 0); /* type */
  Put32(data, 0); /* creator */
  Put16(data, 0xFFFF);
  Put16(data, 0xFFFF);
  Put32(data, 0); /* volume attributes */
  Put16(data, 0); /* volume file system id */
  [data increaseLengthBy:10];

  PutTag(data, TagParentName, ShortName(_parentName ?: @"", 0));
  NSMutableData *ids = [NSMutableData data];
  Put32(ids, _parentID);
  Put32(ids, _targetID);
  PutTag(data, TagIDPath, ids);
  PutTag(data, TagColonPath, ShortName([self colonPath], 0));
  PutTag(data, TagUnicodeName, UnicodeTag(_targetName));
  PutTag(data, TagUnicodeVolume, UnicodeTag(_volumeName));
  PutTag(data, TagPath, [_posixPath dataUsingEncoding:NSUTF8StringEncoding]);
  PutTag(data, TagMountPoint, [_mountPoint dataUsingEncoding:NSUTF8StringEncoding]);
  Put16(data, TagEnd);
  Put16(data, 0);

  unsigned char *b = [data mutableBytes];
  b[4] = (unsigned char)([data length] >> 8);
  b[5] = (unsigned char)[data length];
  return data;
}

+ (instancetype)aliasWithRecord:(NSData *)record
{
  NSUInteger length = [record length];
  const unsigned char *b = [record bytes];
  if (length < RecordHeaderLength || length > MetadataMax || Get16(b + 6) != 2) {
    return nil;
  }
  NSUInteger stated = Get16(b + 4);
  if (stated >= RecordHeaderLength && stated < length) {
    length = stated;
  }
  GWAlias *alias = [[self alloc] init];
  alias->_isFolder = Get16(b + 8) == 1;
  alias->_volumeName = GetPascal(b + 10, RecordVolumeNameMax);
  alias->_parentID = Get32(b + 46);
  alias->_targetName = GetPascal(b + 50, RecordTargetNameMax);
  alias->_targetID = Get32(b + 114);
  NSUInteger pos = RecordHeaderLength;
  while (pos + 4 <= length) {
    unsigned tag = Get16(b + pos);
    NSUInteger size = Get16(b + pos + 2);
    if (tag == TagEnd || pos + 4 + size > length) {
      break;
    }
    NSData *value = [record subdataWithRange:NSMakeRange(pos + 4, size)];
    switch (tag) {
      case TagParentName:
        alias->_parentName = [[NSString alloc] initWithData:value
                                                   encoding:NSMacOSRomanStringEncoding];
        break;
      case TagUnicodeName:
        alias->_targetName = GetUnicode(value) ?: alias->_targetName;
        break;
      case TagUnicodeVolume:
        alias->_volumeName = GetUnicode(value) ?: alias->_volumeName;
        break;
      case TagPath:
        alias->_posixPath = UTF8Of(value);
        break;
      case TagMountPoint:
        alias->_mountPoint = UTF8Of(value);
        break;
      default:
        break;
    }
    pos += 4 + size + (size & 1);
  }
  if (alias->_posixPath != nil) {
    /* Without a mount point tag the form of the path tells the startup
     * volume from another one. */
    NSString *mount = alias->_mountPoint;
    if (mount == nil) {
      mount = [alias->_posixPath hasPrefix:@"/"] ? @"" : @"/";
    }
    alias->_targetPath =
        [mount length] == 0 ? alias->_posixPath : JoinMount(mount, alias->_posixPath);
  }
  return alias;
}

#pragma mark - Resolution

/* The item below root, at most depth levels down, with the target's id and
 * kind; budget counts the entries seen in all searches together. */
- (NSString *)searchBelow:(NSString *)root budget:(NSUInteger *)budget
{
  char *roots[2] = { strdup([root fileSystemRepresentation]), NULL };
  FTS *walk = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, NULL);
  NSString *found = nil;
  if (walk != NULL) {
    FTSENT *entry;
    while (found == nil && *budget > 0 && (entry = fts_read(walk)) != NULL) {
      if (entry->fts_info == FTS_DP || entry->fts_level == 0) {
        continue;
      }
      (*budget)--;
      if (entry->fts_level >= SearchDepth && entry->fts_info == FTS_D) {
        fts_set(walk, entry, FTS_SKIP);
      }
      if (entry->fts_statp == NULL || (uint32_t)entry->fts_statp->st_ino != _targetID) {
        continue;
      }
      if (S_ISDIR(entry->fts_statp->st_mode) == _isFolder) {
        found = [[NSFileManager defaultManager]
            stringWithFileSystemRepresentation:entry->fts_path
                                        length:strlen(entry->fts_path)];
      }
    }
    fts_close(walk);
  }
  free(roots[0]);
  return found;
}

- (NSString *)resolvedPath
{
  NSString *path = _targetPath;
  if (path == nil) {
    return nil;
  }
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) == 0) {
    return path;
  }
  /* Without an id nothing tells the original from another item of the
   * same name: no guessing (S-ALIAS-101). */
  if (_targetID == 0) {
    return nil;
  }
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL isDir = NO;
  while (![folder isEqualToString:@"/"] &&
         !([[NSFileManager defaultManager] fileExistsAtPath:folder isDirectory:&isDir] && isDir)) {
    folder = [folder stringByDeletingLastPathComponent];
  }
  NSUInteger budget = SearchBudget;
  while (![folder isEqualToString:@"/"] && budget > 0) {
    NSString *found = [self searchBelow:folder budget:&budget];
    if (found != nil) {
      return found;
    }
    if (_mountPoint != nil && [folder isEqualToString:_mountPoint]) {
      break;
    }
    folder = [folder stringByDeletingLastPathComponent];
  }
  return nil;
}

#pragma mark - Containers

- (NSData *)finderInfo
{
  NSMutableData *info = [NSMutableData dataWithLength:FinderInfoLength];
  unsigned char *b = [info mutableBytes];
  memcpy(b, "alisMACS", 8);
  b[FinderFlagsOffset] = (unsigned char)(AliasFinderFlags >> 8);
  b[FinderFlagsOffset + 1] = (unsigned char)AliasFinderFlags;
  return info;
}

+ (NSData *)resourceForkWithRecord:(NSData *)record
{
  return [self resourceForkWithType:"alis" resourceID:0 data:record];
}

+ (NSData *)resourceForkWithType:(const char *)type resourceID:(int16_t)ident data:(NSData *)record
{
  uint32_t dataLength = 4 + (uint32_t)[record length];
  uint32_t mapOffset = ForkDataOffset + dataLength;
  /* Map header, one type entry, one reference, no names. */
  uint32_t mapLength = ForkMapHeader + 2 + 8 + 12;
  NSMutableData *fork = [NSMutableData dataWithLength:ForkDataOffset];
  Set32(fork, 0, ForkDataOffset);
  Set32(fork, 4, mapOffset);
  Set32(fork, 8, dataLength);
  Set32(fork, 12, mapLength);
  Put32(fork, (uint32_t)[record length]);
  [fork appendData:record];
  /* The map repeats the header; the next two fields are the Resource
   * Manager's own and stay zero on disk. */
  NSData *header = [fork subdataWithRange:NSMakeRange(0, 16)];
  [fork appendData:header];
  Put32(fork, 0);
  Put16(fork, 0);
  Put16(fork, 0);
  Put16(fork, ForkMapHeader);
  Put16(fork, mapLength);
  /* The type list: one type holding one resource. */
  Put16(fork, 0);
  [fork appendBytes:type length:4];
  Put16(fork, 0);
  Put16(fork, 2 + 8);
  /* The reference: no name, no attributes, at the start of data. */
  Put16(fork, (uint16_t)ident);
  Put16(fork, 0xFFFF);
  Put32(fork, 0);
  Put32(fork, 0);
  return fork;
}

/* The resource of type with id wanted; with fallback, else the first of
 * that type.  nil when there is none or the fork is malformed. */
static NSData *ResourceInFork(NSData *fork, const char *type, int wanted, BOOL fallback)
{
  const unsigned char *b = [fork bytes];
  NSUInteger length = [fork length];
  if (length < 16) {
    return nil;
  }
  uint64_t dataOffset = Get32(b);
  uint64_t mapOffset = Get32(b + 4);
  uint64_t mapLength = Get32(b + 12);
  if (mapOffset + mapLength > length || mapLength < ForkMapHeader + 2) {
    return nil;
  }
  const unsigned char *map = b + mapOffset;
  NSUInteger typeList = Get16(map + 24);
  if (typeList + 2 > mapLength) {
    return nil;
  }
  NSUInteger types = (NSUInteger)Get16(map + typeList) + 1;
  int64_t first = -1;
  int64_t zero = -1;
  for (NSUInteger t = 0; t < types && zero < 0; t++) {
    NSUInteger entry = typeList + 2 + t * 8;
    if (entry + 8 > mapLength) {
      return nil;
    }
    if (memcmp(map + entry, type, 4) != 0) {
      continue;
    }
    NSUInteger count = (NSUInteger)Get16(map + entry + 4) + 1;
    NSUInteger references = typeList + Get16(map + entry + 6);
    for (NSUInteger r = 0; r < count; r++) {
      NSUInteger reference = references + r * 12;
      if (reference + 12 > mapLength) {
        return nil;
      }
      const unsigned char *ref = map + reference;
      int64_t offset = ((int64_t)ref[5] << 16) | (ref[6] << 8) | ref[7];
      /* Id 0 is the record an alias file means; another is a fallback. */
      if ((int16_t)Get16(ref) == wanted) {
        zero = offset;
        break;
      }
      if (first < 0) {
        first = offset;
      }
    }
  }
  int64_t chosen = zero >= 0 ? zero : (fallback ? first : -1);
  if (chosen < 0 || dataOffset + (uint64_t)chosen + 4 > length) {
    return nil;
  }
  uint64_t start = dataOffset + (uint64_t)chosen;
  uint64_t size = Get32(b + start);
  if (start + 4 + size > length) {
    return nil;
  }
  return [fork subdataWithRange:NSMakeRange((NSUInteger)start + 4, (NSUInteger)size)];
}

+ (NSData *)recordInResourceFork:(NSData *)fork
{
  return ResourceInFork(fork, "alis", 0, YES);
}

+ (NSData *)resourceOfType:(const char *)type
                resourceID:(int16_t)ident
            inResourceFork:(NSData *)fork
{
  return ResourceInFork(fork, type, ident, NO);
}

+ (NSData *)appleDoubleWithFinderInfo:(NSData *)finderInfo resourceFork:(NSData *)fork
{
  NSMutableData *data = [NSMutableData data];
  Put32(data, AppleDoubleMagic);
  Put32(data, AppleDoubleVersion);
  [data increaseLengthBy:16];
  Put16(data, 2);
  uint32_t first = AppleDoubleHeader + 2 * AppleDoubleEntryLength;
  Put32(data, EntryFinderInfo);
  Put32(data, first);
  Put32(data, (uint32_t)[finderInfo length]);
  Put32(data, EntryResourceFork);
  Put32(data, first + (uint32_t)[finderInfo length]);
  Put32(data, (uint32_t)[fork length]);
  [data appendData:finderInfo];
  [data appendData:fork];
  return data;
}

+ (NSData *)entry:(uint32_t)wanted inAppleDouble:(NSData *)data
{
  const unsigned char *b = [data bytes];
  NSUInteger length = [data length];
  if (length < AppleDoubleHeader || Get32(b) != AppleDoubleMagic ||
      Get32(b + 4) != AppleDoubleVersion) {
    return nil;
  }
  NSUInteger count = Get16(b + 24);
  for (NSUInteger i = 0; i < count; i++) {
    NSUInteger at = AppleDoubleHeader + i * AppleDoubleEntryLength;
    if (at + AppleDoubleEntryLength > length) {
      return nil;
    }
    if (Get32(b + at) != wanted) {
      continue;
    }
    uint64_t offset = Get32(b + at + 4);
    uint64_t size = Get32(b + at + 8);
    if (offset + size > length) {
      return nil;
    }
    /* A Finder information entry may carry more behind its 32 bytes. */
    if (wanted == EntryFinderInfo && size > FinderInfoLength) {
      size = FinderInfoLength;
    }
    return [data subdataWithRange:NSMakeRange((NSUInteger)offset, (NSUInteger)size)];
  }
  return nil;
}

#pragma mark - Storage

+ (BOOL)storeFinderInfo:(NSData *)finderInfo
           resourceFork:(NSData *)fork
                 atPath:(NSString *)path
             useSidecar:(BOOL)useSidecar
                  error:(NSError **)error
{
  if (!useSidecar) {
    int failure = GWWriteExtendedAttribute(path, FinderInfoAttribute, finderInfo);
    if (failure == 0) {
      failure = GWWriteExtendedAttribute(path, ResourceForkAttribute, fork);
    }
    if (failure == 0) {
      return YES;
    }
    /* Half an alias in attributes would hide the sidecar's whole one. */
    GWWriteExtendedAttribute(path, FinderInfoAttribute, nil);
    GWWriteExtendedAttribute(path, ResourceForkAttribute, nil);
  }
  NSString *sidecar = GWSidecarPath(path);
  NSData *data = [self appleDoubleWithFinderInfo:finderInfo resourceFork:fork];
  if (![data writeToFile:sidecar atomically:YES]) {
    return Fail(error, errno != 0 ? errno : EIO, sidecar);
  }
  return YES;
}

static NSData *SidecarData(NSString *path)
{
  NSString *sidecar = GWSidecarPath(path);
  struct stat st;
  if (lstat([sidecar fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode) ||
      (NSUInteger)st.st_size > MetadataMax) {
    return nil;
  }
  return [NSData dataWithContentsOfFile:sidecar];
}

+ (NSData *)finderInfoAtPath:(NSString *)path
{
  NSData *info = GWReadExtendedAttribute(path, FinderInfoAttribute);
  if ([info length] >= FinderInfoLength) {
    return [info subdataWithRange:NSMakeRange(0, FinderInfoLength)];
  }
  return [self entry:EntryFinderInfo inAppleDouble:SidecarData(path)];
}

+ (NSData *)resourceForkAtPath:(NSString *)path
{
  NSData *fork = GWReadExtendedAttribute(path, ResourceForkAttribute);
  if (fork != nil) {
    return fork;
  }
  return [self entry:EntryResourceFork inAppleDouble:SidecarData(path)];
}

+ (BOOL)makeAliasOfPath:(NSString *)target atPath:(NSString *)aliasPath error:(NSError **)error
{
  GWAlias *alias = [self aliasForPath:target];
  if (alias == nil) {
    return Fail(error, ENOENT, target);
  }
  int fd =
      open([aliasPath fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0666);
  if (fd < 0) {
    return Fail(error, errno, aliasPath);
  }
  close(fd);
  if (![self storeFinderInfo:[alias finderInfo]
                resourceFork:[self resourceForkWithRecord:[alias record]]
                      atPath:aliasPath
                  useSidecar:NO
                       error:error]) {
    unlink([aliasPath fileSystemRepresentation]);
    return NO;
  }
  return YES;
}

#pragma mark - Alias files

static BOOL IsSymbolicLink(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0 && S_ISLNK(st.st_mode);
}

+ (BOOL)isAliasFileAtPath:(NSString *)path
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode)) {
    return NO;
  }
  NSData *info = [self finderInfoAtPath:path];
  if ([info length] < FinderInfoLength) {
    return NO;
  }
  return (Get16((const unsigned char *)[info bytes] + FinderFlagsOffset) & FinderFlagIsAlias) != 0;
}

+ (instancetype)aliasOfFileAtPath:(NSString *)path
{
  if (![self isAliasFileAtPath:path]) {
    return nil;
  }
  NSData *record = [self recordInResourceFork:[self resourceForkAtPath:path]];
  return record != nil ? [self aliasWithRecord:record] : nil;
}

+ (NSString *)originalOfItemAtPath:(NSString *)path
{
  NSString *original = nil;
  if (IsSymbolicLink(path)) {
    original = [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:path];
    if (original != nil && ![original isAbsolutePath]) {
      original = [[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:original];
    }
    original = [original stringByStandardizingPath];
  }
  else {
    original = [[self aliasOfFileAtPath:path] resolvedPath];
  }
  struct stat st;
  if (original == nil || stat([original fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  return original;
}

+ (BOOL)canShowOriginalForPaths:(NSArray *)paths
{
  if ([paths count] != 1) {
    return NO;
  }
  NSString *path = [paths firstObject];
  return IsSymbolicLink(path) || [self isAliasFileAtPath:path];
}

@end
