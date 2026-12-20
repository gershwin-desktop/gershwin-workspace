/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Written from the public descriptions of the version 2 alias record, the
 * resource fork, the Finder information and AppleDouble version 2, and the
 * stat(2), fts(3) and xattr(7) manuals.
 */

#import "GWAlias.h"
#import "FSNAlias.h"
#import "FSNAliasFile.h"
#import "GSAppleDouble.h"
#import "GSFileMetadata.h"
#import "GWAliasSearch.h"
#import "GWExtendedAttributes.h"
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
  /* Finder information (S-ALIAS-003). */
  FinderInfoLength = 32,
  FinderFlagsOffset = 8,
  FinderFlagIsAlias = 0x8000,
  AliasFinderFlags = 0x8400,
  /* AppleDouble entries. */
  EntryResourceFork = 2,
  EntryFinderInfo = 9,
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
  /* Other systems resolve by the ids as catalog ids, so only a volume that
   * has them gives them (S-ALIAS-007). */
  BOOL catalog = GWFileSystemTypeHasCatalogIDs(GWFileSystemTypeAtPath(full));
  alias->_targetID = catalog ? (uint32_t)st.st_ino : 0;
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
  if (catalog && ![full isEqualToString:@"/"] &&
      stat([parent fileSystemRepresentation], &pst) == 0) {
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

/* An alias read by the reused parser, in this class's terms.  Its path is
 * the full path; its id is the one it recorded, zero when it recorded
 * none (then resolution goes by the path alone). */
+ (instancetype)aliasWithParsedAlias:(FSNAlias *)parsed
{
  NSString *full = [parsed posixPath];
  if (full == nil) {
    return nil;
  }
  GWAlias *alias = [[self alloc] init];
  alias->_isFolder = [parsed isDirectory];
  alias->_targetName = [parsed targetName] ?: [full lastPathComponent];
  alias->_volumeName = [parsed volumeName] ?: @"";
  alias->_targetID = [parsed targetCNID];
  alias->_mountPoint = [parsed volumeMountPoint];
  alias->_posixPath = full;
  alias->_targetPath = full;
  return alias;
}

+ (instancetype)aliasWithRecord:(NSData *)record
{
  NSUInteger length = [record length];
  const unsigned char *b = [record bytes];
  if (length > MetadataMax) {
    return nil;
  }
  if (length < RecordHeaderLength || Get16(b + 6) != 2) {
    return [self aliasWithParsedAlias:[[FSNAlias alloc] initWithData:record]];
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

NSString *GWAliasFindItem(NSString *root, NSString *skip, uint32_t inode, BOOL isFolder,
                          NSUInteger *budget)
{
  char *roots[2] = { strdup([root fileSystemRepresentation]), NULL };
  const char *skipped = [skip fileSystemRepresentation];
  FTS *walk = fts_open(roots, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, NULL);
  NSString *found = nil;
  if (walk != NULL) {
    FTSENT *entry;
    while (found == nil && *budget > 0 && (entry = fts_read(walk)) != NULL) {
      if (entry->fts_info == FTS_DP || entry->fts_level == 0) {
        continue;
      }
      (*budget)--;
      if (entry->fts_info == FTS_D &&
          (entry->fts_level >= GWAliasSearchDepth ||
           (skipped != NULL && strcmp(entry->fts_path, skipped) == 0))) {
        fts_set(walk, entry, FTS_SKIP);
      }
      if (entry->fts_statp == NULL || (uint32_t)entry->fts_statp->st_ino != inode) {
        continue;
      }
      if (S_ISDIR(entry->fts_statp->st_mode) == isFolder) {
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

NSString *GWAliasFindMovedItem(NSString *path, NSString *mountPoint, uint32_t inode, BOOL isFolder)
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL isDir = NO;
  while ([folder length] > 1 &&
         !([[NSFileManager defaultManager] fileExistsAtPath:folder isDirectory:&isDir] && isDir)) {
    folder = [folder stringByDeletingLastPathComponent];
  }
  NSUInteger budget = GWAliasSearchBudget;
  NSString *searched = nil;
  /* Each folder up the path is searched once, without the subtree the
   * search before it already covered. */
  while ([folder length] > 1 && budget > 0) {
    NSString *found = GWAliasFindItem(folder, searched, inode, isFolder, &budget);
    if (found != nil) {
      return found;
    }
    if (mountPoint != nil && [folder isEqualToString:mountPoint]) {
      break;
    }
    searched = folder;
    folder = [folder stringByDeletingLastPathComponent];
  }
  return nil;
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
  return GWAliasFindMovedItem(path, _mountPoint, _targetID, _isFolder);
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

/* A four-char code as the reused resource fork code takes it. */
static GSOType TypeCode(const char *type)
{
  const unsigned char *t = (const unsigned char *)type;
  return ((uint32_t)t[0] << 24) | ((uint32_t)t[1] << 16) | ((uint32_t)t[2] << 8) | t[3];
}

/* The fork and AppleDouble formats are kept once in GWCore, by the reused
 * interop code (GSFileMetadata, GSAppleDouble); these keep their callers'
 * API. */
+ (NSData *)resourceForkWithType:(const char *)type resourceID:(int16_t)ident data:(NSData *)record
{
  return [GSFileMetadata
      resourceForkWithResources:@[ [GSFileMetadata resourceEntryWithType:TypeCode(type)
                                                              resourceID:ident
                                                                    data:record] ]];
}

+ (NSData *)recordInResourceFork:(NSData *)fork
{
  /* Id 0 is the record an alias file means; another is a fallback. */
  GSOType alis = TypeCode("alis");
  return [GSFileMetadata dataForResourceType:alis resourceID:0 inFork:fork]
             ?: [GSFileMetadata firstDataForResourceType:alis inFork:fork];
}

+ (NSData *)resourceOfType:(const char *)type
                resourceID:(int16_t)ident
            inResourceFork:(NSData *)fork
{
  return [GSFileMetadata dataForResourceType:TypeCode(type) resourceID:ident inFork:fork];
}

+ (NSData *)appleDoubleWithFinderInfo:(NSData *)finderInfo resourceFork:(NSData *)fork
{
  GSAppleDouble *sidecar = [[GSAppleDouble alloc] init];
  [sidecar setFinderInfo:finderInfo];
  [sidecar setResourceFork:fork];
  return [sidecar appleDoubleData];
}

+ (NSData *)entry:(uint32_t)wanted inAppleDouble:(NSData *)data
{
  if ([data length] == 0) {
    return nil;
  }
  return [[[GSAppleDouble alloc] initWithData:data] dataForEntry:(GSAppleDoubleEntryID)wanted];
}

#pragma mark - Storage

+ (BOOL)storeFinderInfo:(NSData *)finderInfo
           resourceFork:(NSData *)fork
                 atPath:(NSString *)path
             useSidecar:(BOOL)useSidecar
                  error:(NSError **)error
{
  /* GSFileMetadata writes attributes where the volume keeps them and the
   * sidecar where it does not (or when asked), merging into a sidecar that
   * is there so attributes another system put in it survive.  Half an alias
   * in attributes is undone there too. */
  GSFileMetadata *metadata = [[GSFileMetadata alloc] init];
  [metadata setFinderInfo:finderInfo];
  [metadata setResourceFork:fork];
  metadata.forceSidecar = useSidecar;
  return [metadata writeToFileAtPath:path error:error];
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
  NSData *fork = [self resourceForkAtPath:path];
  NSData *record = [self recordInResourceFork:fork];
  GWAlias *alias = record != nil ? [self aliasWithRecord:record] : nil;
  /* Other forms (version 3 records, the first writer's fork, bookmarks in
   * either fork) are read by the reused parser. */
  return alias
             ?: [self aliasWithParsedAlias:[FSNAlias aliasWithResourceFork:fork
                                                            dataForkAtPath:path]];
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
