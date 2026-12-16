/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrash.h"
#import "GWDSStore.h"
#import "GWOperation.h"

#include <sys/stat.h>

static NSString *const GWStoreName = @".DS_Store";
static NSString *const GWOriginNameCode = @"ptbN";
static NSString *const GWOriginFolderCode = @"ptbL";

/* A "ustr" value: the count of UTF-16 units, then the units big-endian. */
static NSData *StringValue(NSString *string)
{
  NSData *units = [string dataUsingEncoding:NSUTF16BigEndianStringEncoding];
  uint32_t count = (uint32_t)([units length] / 2);
  unsigned char length[4] = { (unsigned char)(count >> 24), (unsigned char)(count >> 16),
                              (unsigned char)(count >> 8), (unsigned char)count };
  NSMutableData *value = [NSMutableData dataWithBytes:length length:4];
  [value appendData:units];
  return value;
}

static NSString *StringFromRecord(GWDSRecord *record)
{
  if (record == nil || ![[record type] isEqual:@"ustr"]) {
    return nil;
  }
  NSData *value = [record value];
  if ([value length] < 4) {
    return nil;
  }
  const unsigned char *bytes = [value bytes];
  NSUInteger count = ((NSUInteger)bytes[0] << 24) | ((NSUInteger)bytes[1] << 16) |
                     ((NSUInteger)bytes[2] << 8) | bytes[3];
  if (4 + count * 2 > [value length]) {
    return nil;
  }
  return [[NSString alloc] initWithBytes:bytes + 4
                                  length:count * 2
                                encoding:NSUTF16BigEndianStringEncoding];
}

@implementation GWTrash

+ (instancetype)defaultTrash
{
  return [[self alloc] initWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@".Trash"]];
}

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [[path stringByStandardizingPath] copy];
  }
  return self;
}

- (NSString *)storePath
{
  return [_path stringByAppendingPathComponent:GWStoreName];
}

- (BOOL)ensureExists:(NSError **)error
{
  BOOL isDir = NO;
  if ([[NSFileManager defaultManager] fileExistsAtPath:_path isDirectory:&isDir] && isDir) {
    return YES;
  }
  /* Private to the user: the Trash holds what they threw away. */
  return [[NSFileManager defaultManager] createDirectoryAtPath:_path
                                   withIntermediateDirectories:YES
                                                    attributes:@{ NSFilePosixPermissions : @(0700) }
                                                         error:error];
}

- (BOOL)containsPath:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  return [standard isEqual:_path] || [standard hasPrefix:[_path stringByAppendingString:@"/"]];
}

- (NSString *)freeNameForName:(NSString *)name
{
  struct stat st;
  NSString *folder = _path;
  if (lstat([[folder stringByAppendingPathComponent:name] fileSystemRepresentation], &st) != 0) {
    return name;
  }
  return GWCopyName(name, ^BOOL(NSString *candidate) {
    struct stat cst;
    return lstat([[folder stringByAppendingPathComponent:candidate] fileSystemRepresentation],
                 &cst) == 0;
  });
}

- (NSArray *)visibleNames
{
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_path error:NULL];
  NSMutableArray *visible = [NSMutableArray array];
  for (NSString *name in names) {
    /* The store and the sidecars belong to other items; they are not
     * something the user threw away (S-OPS-406). */
    if ([name isEqual:GWStoreName] || [name hasPrefix:@"._"]) {
      continue;
    }
    [visible addObject:name];
  }
  return [visible sortedArrayUsingSelector:@selector(compare:)];
}

- (BOOL)isEmpty
{
  return [[self visibleNames] count] == 0;
}

- (NSString *)originalPathForName:(NSString *)name
{
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  NSString *original = StringFromRecord([store recordForName:name code:GWOriginNameCode]);
  NSString *folder = StringFromRecord([store recordForName:name code:GWOriginFolderCode]);
  if (original == nil || folder == nil) {
    return nil;
  }
  return [[@"/" stringByAppendingString:folder] stringByAppendingPathComponent:original];
}

/* Drops the records of names no longer in the Trash. */
- (void)pruneStore:(GWDSStore *)store
{
  NSSet *codes = [NSSet setWithObjects:GWOriginNameCode, GWOriginFolderCode, nil];
  for (NSString *name in [store names]) {
    if ([store recordForName:name code:GWOriginNameCode] == nil &&
        [store recordForName:name code:GWOriginFolderCode] == nil) {
      continue;
    }
    struct stat st;
    NSString *path = [_path stringByAppendingPathComponent:name];
    if (lstat([path fileSystemRepresentation], &st) != 0) {
      [store removeRecordsForName:name codes:codes];
    }
  }
}

- (BOOL)saveStore:(GWDSStore *)store
{
  if ([store isEmpty]) {
    /* An empty store is no store; do not leave one behind. */
    [[NSFileManager defaultManager] removeItemAtPath:[self storePath] error:NULL];
    return YES;
  }
  return [store writeToPath:[self storePath]];
}

- (BOOL)recordOrigins:(NSDictionary *)originalPathsByName
{
  if (_keepsOriginsUnchanged) {
    return YES;
  }
  /* A store that exists but cannot be read is never replaced: it may hold
   * what another program put there (S-OPS-403). */
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  if (store == nil) {
    return NO;
  }
  for (NSString *name in originalPathsByName) {
    NSString *original = [originalPathsByName objectForKey:name];
    NSString *folder = [[original stringByStandardizingPath] stringByDeletingLastPathComponent];
    /* The folder is written from the root without the leading slash and
     * ending in a slash; the root itself is the empty string. */
    NSString *location = @"";
    if ([folder length] > 1) {
      location = [[folder substringFromIndex:1] stringByAppendingString:@"/"];
    }
    [store setRecord:[[GWDSRecord alloc] initWithName:name
                                                 code:GWOriginNameCode
                                                 type:@"ustr"
                                                value:StringValue([original lastPathComponent])]];
    [store setRecord:[[GWDSRecord alloc] initWithName:name
                                                 code:GWOriginFolderCode
                                                 type:@"ustr"
                                                value:StringValue(location)]];
  }
  [self pruneStore:store];
  return [self saveStore:store];
}

- (BOOL)pruneOrigins
{
  struct stat st;
  if (_keepsOriginsUnchanged) {
    return YES;
  }
  if (lstat([[self storePath] fileSystemRepresentation], &st) != 0) {
    return YES;
  }
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  if (store == nil) {
    return NO;
  }
  [self pruneStore:store];
  return [self saveStore:store];
}

- (BOOL)canPutBackNames:(NSArray *)names
{
  if ([names count] == 0) {
    return NO;
  }
  for (NSString *name in names) {
    NSString *original = [self originalPathForName:name];
    if (original == nil) {
      return NO;
    }
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager]
            fileExistsAtPath:[original stringByDeletingLastPathComponent]
                 isDirectory:&isDir] ||
        !isDir) {
      return NO;
    }
    /* A broken link at the original path still takes the name. */
    struct stat st;
    if (lstat([original fileSystemRepresentation], &st) == 0) {
      return NO;
    }
  }
  return YES;
}

@end
