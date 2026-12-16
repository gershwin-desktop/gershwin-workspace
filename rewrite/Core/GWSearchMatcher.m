/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSearchMatcher.h"
#import "GWDSStore.h"
#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWItemInfo.h"

#include <dirent.h>
#include <fcntl.h>
#include <pwd.h>
#include <string.h>
#include <unistd.h>

/* A contents search reads files in pieces of this size (S-SRCH-213). */
static const size_t ChunkSize = 64 * 1024;

@implementation GWSearchMatcher {
  GWSearchSpec *_spec;
  /* The rows sorted cheapest first (S-SRCH-211). */
  NSArray *_rows;
  NSDictionary *_ranges; /* row index -> @[start or null, end or null] */
  NSMutableDictionary *_owners;
  NSString *_storeFolder;
  GWDSStore *_store;
}

- (instancetype)initWithSpec:(GWSearchSpec *)spec date:(NSDate *)now
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _spec = [spec copy];
  _owners = [NSMutableDictionary dictionary];
  NSArray *rows = [_spec effectiveRows];
  _rows = [rows sortedArrayUsingComparator:^NSComparisonResult(GWSearchRow *a, GWSearchRow *b) {
    GWSearchCost ca = [GWSearchCriterion criterionWithIdentifier:a.criterion].cost;
    GWSearchCost cb = [GWSearchCriterion criterionWithIdentifier:b.criterion].cost;
    return ca < cb ? NSOrderedAscending : (ca > cb ? NSOrderedDescending : NSOrderedSame);
  }];
  NSMutableDictionary *ranges = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [_rows count]; i++) {
    GWSearchRow *row = [_rows objectAtIndex:i];
    if ([GWSearchCriterion criterionWithIdentifier:row.criterion].valueType != GWSearchValueDate) {
      continue;
    }
    NSDate *start = nil, *end = nil;
    if (GWSearchDateRange(row, now, &start, &end)) {
      [ranges setObject:@[ start ?: [NSNull null], end ?: [NSNull null] ] forKey:@(i)];
    }
  }
  _ranges = ranges;
  return self;
}

#pragma mark - Single tests

static BOOL TextMatches(NSString *subject, NSString *op, NSString *text)
{
  if (subject == nil) {
    return NO;
  }
  const NSStringCompareOptions ci = NSCaseInsensitiveSearch;
  if ([op isEqualToString:GWSearchContains]) {
    return [subject rangeOfString:text options:ci].location != NSNotFound;
  }
  if ([op isEqualToString:GWSearchNotContains]) {
    return [subject rangeOfString:text options:ci].location == NSNotFound;
  }
  if ([op isEqualToString:GWSearchStartsWith]) {
    return [subject rangeOfString:text options:ci | NSAnchoredSearch].location != NSNotFound;
  }
  if ([op isEqualToString:GWSearchEndsWith]) {
    return
        [subject rangeOfString:text options:ci | NSAnchoredSearch | NSBackwardsSearch].location !=
        NSNotFound;
  }
  if ([op isEqualToString:GWSearchIs]) {
    return [subject caseInsensitiveCompare:text] == NSOrderedSame;
  }
  if ([op isEqualToString:GWSearchIsNot]) {
    return [subject caseInsensitiveCompare:text] != NSOrderedSame;
  }
  return NO;
}

static NSString *KindOf(NSString *path, const struct stat *st)
{
  if (S_ISLNK(st->st_mode)) {
    return @"link";
  }
  NSString *extension = [path pathExtension];
  if (S_ISDIR(st->st_mode)) {
    return [[extension lowercaseString] isEqualToString:@"app"] ? @"application" : @"folder";
  }
  NSString *group = GWSearchKindOfExtension(extension);
  if ([group isEqualToString:@"file"] && S_ISREG(st->st_mode) &&
      (st->st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0) {
    return @"tool";
  }
  return group;
}

static NSDate *CreationDate(const struct stat *st)
{
#if defined(__FreeBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)st->st_birthtime];
#else
  /* Linux keeps the birth time behind statx only, and OpenBSD's stat has
   * no public birth time; the change time is the closest they offer. */
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)st->st_ctime];
#endif
}

static BOOL PermissionMatches(NSInteger choice, const struct stat *st)
{
  if (S_ISLNK(st->st_mode)) {
    /* A link's own mode is rwx for all and says nothing (S-SRCH-115). */
    return NO;
  }
  switch (choice) {
    case 1:
      return (st->st_mode & S_IWOTH) != 0;
    case 2:
      return (st->st_mode & (S_ISUID | S_ISGID)) != 0;
    case 3:
      return S_ISREG(st->st_mode) &&
             (st->st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) == (S_IXUSR | S_IXGRP | S_IXOTH);
    case 4:
#if defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__) || defined(__DragonFly__)
      return st->st_flags != 0;
#else
      return NO;
#endif
    default:
      /* A choice this system lacks never matches. */
      return NO;
  }
}

- (NSString *)ownerOf:(const struct stat *)st
{
  NSNumber *uid = @((unsigned long)st->st_uid);
  NSString *name = [_owners objectForKey:uid];
  if (name == nil) {
    struct passwd *pw = getpwuid(st->st_uid);
    name = pw != NULL ? [NSString stringWithUTF8String:pw->pw_name]
                      : [NSString stringWithFormat:@"%lu", (unsigned long)st->st_uid];
    [_owners setObject:name forKey:uid];
  }
  return name;
}

/* The comment of path: the "cmmt" record of its folder's store. */
- (NSString *)commentOf:(NSString *)path
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  if (![folder isEqualToString:_storeFolder]) {
    _storeFolder = [folder copy];
    _store = [GWDSStore storeAtPath:[folder stringByAppendingPathComponent:@".DS_Store"]];
  }
  GWDSRecord *record = [_store recordForName:[path lastPathComponent] code:@"cmmt"];
  NSData *value = record.value;
  if ([value length] < 4) {
    return nil;
  }
  const unsigned char *b = [value bytes];
  NSUInteger chars = ((NSUInteger)b[0] << 24) | ((NSUInteger)b[1] << 16) | ((NSUInteger)b[2] << 8) |
                     (NSUInteger)b[3];
  if (4 + chars * 2 > [value length]) {
    return nil;
  }
  return [[NSString alloc] initWithBytes:b + 4
                                  length:chars * 2
                                encoding:NSUTF16BigEndianStringEncoding];
}

static BOOL WordsMatch(NSString *comment, NSString *op, NSString *text)
{
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSMutableArray *words = [NSMutableArray array];
  for (NSString *w in [text componentsSeparatedByCharactersInSet:space]) {
    if ([w length] > 0) {
      [words addObject:w];
    }
  }
  NSUInteger found = 0;
  for (NSString *w in words) {
    if (comment != nil &&
        [comment rangeOfString:w options:NSCaseInsensitiveSearch].location != NSNotFound) {
      found++;
    }
  }
  if ([op isEqualToString:GWSearchContainsAny]) {
    return found > 0;
  }
  if ([op isEqualToString:GWSearchContainsAll]) {
    return [words count] > 0 && found == [words count];
  }
  if ([op isEqualToString:GWSearchWithExactly]) {
    NSString *trimmed = [comment stringByTrimmingCharactersInSet:space];
    return trimmed != nil &&
           [trimmed caseInsensitiveCompare:[words componentsJoinedByString:@" "]] == NSOrderedSame;
  }
  if ([op isEqualToString:GWSearchWithout]) {
    return found == 0;
  }
  return NO;
}

/* Case-insensitive for ASCII letters; other bytes compare exactly, which
 * is right for the UTF-8 of both sides. */
static BOOL FileContains(NSString *path, NSString *text)
{
  NSData *needleData = [[text lowercaseString] dataUsingEncoding:NSUTF8StringEncoding];
  size_t n = [needleData length];
  if (n == 0) {
    return NO;
  }
  int fd = open([path fileSystemRepresentation], O_RDONLY);
  if (fd < 0) {
    return NO;
  }
  const unsigned char *needle = [needleData bytes];
  unsigned char *buffer = malloc(ChunkSize + n);
  size_t carried = 0;
  BOOL found = NO;
  for (;;) {
    ssize_t got = read(fd, buffer + carried, ChunkSize);
    if (got <= 0) {
      break;
    }
    size_t total = carried + (size_t)got;
    for (size_t i = carried; i < total; i++) {
      if (buffer[i] >= 'A' && buffer[i] <= 'Z') {
        buffer[i] += 'a' - 'A';
      }
    }
    for (size_t i = 0; i + n <= total && !found; i++) {
      if (buffer[i] == needle[0] && memcmp(buffer + i, needle, n) == 0) {
        found = YES;
      }
    }
    if (found) {
      break;
    }
    /* Keep the tail so a match across two pieces is seen. */
    carried = MIN(total, n - 1);
    memmove(buffer, buffer + total - carried, carried);
  }
  free(buffer);
  close(fd);
  return found;
}

NSArray *GWSearchTagsOfPath(NSString *path)
{
  NSData *data = GWReadExtendedAttribute(path, @"com.apple.metadata:_kMDItemUserTags");
  if (data == nil) {
    return @[];
  }
  id list = [NSPropertyListSerialization propertyListWithData:data
                                                      options:NSPropertyListImmutable
                                                       format:NULL
                                                        error:NULL];
  if (![list isKindOfClass:[NSArray class]]) {
    return @[];
  }
  NSMutableArray *tags = [NSMutableArray array];
  for (id entry in list) {
    if (![entry isKindOfClass:[NSString class]]) {
      continue;
    }
    /* A colour may follow the name after a line break. */
    NSString *name = [[entry componentsSeparatedByString:@"\n"] firstObject];
    if ([name length] > 0) {
      [tags addObject:name];
    }
  }
  return tags;
}

- (BOOL)row:(GWSearchRow *)row
    atIndex:(NSUInteger)index
    matches:(NSString *)path
       stat:(const struct stat *)st
{
  NSString *c = row.criterion;
  if ([c isEqualToString:GWSearchName]) {
    return TextMatches([path lastPathComponent], row.op, row.value);
  }
  if ([c isEqualToString:GWSearchKind]) {
    BOOL same = [KindOf(path, st) isEqualToString:row.value];
    return [row.op isEqualToString:GWSearchIsNot] ? !same : same;
  }
  if ([c isEqualToString:GWSearchDateModified] || [c isEqualToString:GWSearchDateCreated]) {
    NSArray *range = [_ranges objectForKey:@(index)];
    if (range == nil) {
      return NO;
    }
    NSDate *date = [c isEqualToString:GWSearchDateModified]
                       ? [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)st->st_mtime]
                       : CreationDate(st);
    id start = [range objectAtIndex:0], end = [range objectAtIndex:1];
    if (start != [NSNull null] && [date compare:start] == NSOrderedAscending) {
      return NO;
    }
    if (end != [NSNull null] && [date compare:end] != NSOrderedAscending) {
      return NO;
    }
    return YES;
  }
  if ([c isEqualToString:GWSearchSize]) {
    if (S_ISDIR(st->st_mode)) {
      return NO;
    }
    /* Whole kilobytes, as the saved form compares (S-SRCH-112). */
    long long have = (long long)st->st_size / 1024;
    long long want = [row.value longLongValue] / 1024;
    return [row.op isEqualToString:GWSearchGreaterThan] ? have > want : have < want;
  }
  if ([c isEqualToString:GWSearchOwner]) {
    BOOL same = [[self ownerOf:st] isEqualToString:row.value];
    return [row.op isEqualToString:GWSearchIsNot] ? !same : same;
  }
  if ([c isEqualToString:GWSearchPermissions]) {
    return PermissionMatches([row.value integerValue], st);
  }
  if ([c isEqualToString:GWSearchLabel]) {
    /* Read afresh for every file in every search (S-SRCH-113). */
    BOOL same = (NSInteger)[GWItem itemAtPath:path].label == [row.value integerValue];
    return [row.op isEqualToString:GWSearchIsNot] ? !same : same;
  }
  if ([c isEqualToString:GWSearchTags]) {
    /* Read afresh as well (S-SRCH-113). */
    for (NSString *tag in GWSearchTagsOfPath(path)) {
      NSString *want = row.value;
      if ([row.op isEqualToString:GWSearchIs] ? [tag caseInsensitiveCompare:want] == NSOrderedSame
                                              : [tag rangeOfString:want
                                                           options:NSCaseInsensitiveSearch]
                                                        .location != NSNotFound) {
        return YES;
      }
    }
    return NO;
  }
  if ([c isEqualToString:GWSearchAnnotations]) {
    return WordsMatch([self commentOf:path], row.op, row.value);
  }
  if ([c isEqualToString:GWSearchContents]) {
    return S_ISREG(st->st_mode) && FileContains(path, row.value);
  }
  return NO;
}

- (BOOL)matchesPath:(NSString *)path stat:(const struct stat *)st
{
  if ([_rows count] == 0 || [GWHiddenPolicy isAlwaysHiddenName:[path lastPathComponent]]) {
    return NO;
  }
  for (NSUInteger i = 0; i < [_rows count]; i++) {
    if (![self row:[_rows objectAtIndex:i] atIndex:i matches:path stat:st]) {
      return NO;
    }
  }
  return YES;
}

- (BOOL)matchesPath:(NSString *)path
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return NO;
  }
  return [self matchesPath:path stat:&st];
}

#pragma mark - Walk

- (BOOL)isExcluded:(NSString *)path root:(NSString *)root
{
  for (NSString *excluded in _spec.excludedPaths) {
    /* A root the user chose inside an excluded tree is walked. */
    if ([root isEqualToString:excluded] ||
        [root hasPrefix:[excluded stringByAppendingString:@"/"]]) {
      continue;
    }
    if ([path isEqualToString:excluded]) {
      return YES;
    }
  }
  return NO;
}

/* NO when the handler asked to stop. */
- (BOOL)walk:(NSString *)folder root:(NSString *)root handler:(BOOL (^)(NSString *))found
{
  DIR *dir = opendir([folder fileSystemRepresentation]);
  if (dir == NULL) {
    return YES;
  }
  NSMutableArray *subfolders = [NSMutableArray array];
  BOOL go = YES;
  struct dirent *entry;
  while (go && (entry = readdir(dir)) != NULL) {
    @autoreleasepool {
      if (strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0) {
        continue;
      }
      NSString *name =
          [[NSFileManager defaultManager] stringWithFileSystemRepresentation:entry->d_name
                                                                      length:strlen(entry->d_name)];
      NSString *path = [folder isEqualToString:@"/"] ? [@"/" stringByAppendingString:name]
                                                     : [folder stringByAppendingPathComponent:name];
      struct stat st;
      if (lstat([path fileSystemRepresentation], &st) != 0) {
        continue;
      }
      if ([self matchesPath:path stat:&st]) {
        go = found(path);
      }
      if (S_ISDIR(st.st_mode) && ![self isExcluded:path root:root]) {
        [subfolders addObject:path];
      }
    }
  }
  closedir(dir);
  for (NSString *sub in subfolders) {
    if (!go) {
      break;
    }
    go = [self walk:sub root:root handler:found];
  }
  return go;
}

- (void)walkWithHandler:(BOOL (^)(NSString *path))found
{
  if ([_rows count] == 0) {
    return;
  }
  for (NSString *root in [_spec roots]) {
    if (![self walk:root root:root handler:found]) {
      return;
    }
  }
}

@end
