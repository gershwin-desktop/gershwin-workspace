/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWTrash.h"
#import "GWClassicFile.h"
#import "GWDSStore.h"
#import "GWLocalization.h"
#import "GWOperation.h"

#include <dirent.h>
#include <fcntl.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const GWStoreName = @".DS_Store";
static NSString *const GWOriginNameCode = @"ptbN";
static NSString *const GWOriginFolderCode = @"ptbL";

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

- (NSString *)renameRefusalForPath:(NSString *)path
{
  return [self containsPath:path]
             ? GWLocalized(@"An item in the Trash cannot be renamed.", @"refusal of a name")
             : nil;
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
    if ([name isEqual:GWStoreName] || [name hasPrefix:@"._"] || GWIsClassicHelperName(name)) {
      continue;
    }
    [visible addObject:name];
  }
  return [visible sortedArrayUsingSelector:@selector(compare:)];
}

/* The same names -visibleNames lists, stopping at the first: menus ask on
 * every event, and a full Trash must not be listed for that. */
- (BOOL)isEmpty
{
  DIR *directory = opendir([_path fileSystemRepresentation]);
  if (directory == NULL) {
    return YES;
  }
  BOOL empty = YES;
  struct dirent *entry;
  while (empty && (entry = readdir(directory)) != NULL) {
    const char *name = entry->d_name;
    empty = strcmp(name, ".") == 0 || strcmp(name, "..") == 0 ||
            strcmp(name, [GWStoreName UTF8String]) == 0 || strncmp(name, "._", 2) == 0 ||
            strcmp(name, ".finf") == 0 || strcmp(name, ".rsrc") == 0;
  }
  closedir(directory);
  return empty;
}

- (NSString *)originalPathForName:(NSString *)name
{
  GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
  NSString *original = [store stringForName:name code:GWOriginNameCode];
  NSString *folder = [store stringForName:name code:GWOriginFolderCode];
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

/* Runs a read-modify-write of the store while holding a lock on the Trash
 * folder itself, so programs trashing at the same time do not drop each
 * other's origins (Q-A-0142).  The folder is locked rather than a lock file
 * made, so nothing extra shows in the Trash; the lock goes with the
 * program if it dies. */
- (BOOL)changeStoreLocked:(BOOL (^)(void))change
{
  int folder = open([_path fileSystemRepresentation], O_RDONLY);
  if (folder >= 0) {
    flock(folder, LOCK_EX);
  }
  BOOL changed = change();
  if (folder >= 0) {
    flock(folder, LOCK_UN);
    close(folder);
  }
  return changed;
}

- (BOOL)recordOrigins:(NSDictionary *)originalPathsByName
{
  if (_keepsOriginsUnchanged) {
    return YES;
  }
  return [self changeStoreLocked:^BOOL {
    return [self writeOrigins:originalPathsByName];
  }];
}

- (BOOL)writeOrigins:(NSDictionary *)originalPathsByName
{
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
    [store setString:[original lastPathComponent] forName:name code:GWOriginNameCode];
    [store setString:location forName:name code:GWOriginFolderCode];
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
  return [self changeStoreLocked:^BOOL {
    GWDSStore *store = [GWDSStore storeAtPath:[self storePath]];
    if (store == nil) {
      return NO;
    }
    [self pruneStore:store];
    return [self saveStore:store];
  }];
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
