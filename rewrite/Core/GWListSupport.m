/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWListSupport.h"
#import "GWItem.h"

#include <dirent.h>
#include <limits.h>
#include <string.h>
#include <sys/stat.h>

const NSUInteger GWExpansionRowLimit = 1000;

/* Deep enough for any real tree; a deeper one is a loop or an attack. */
static const int MaxDepth = 256;

static unsigned long long Walk(char *path, size_t length, dev_t device,
                               volatile const int *cancelled, int depth)
{
  unsigned long long total = 0;
  DIR *directory = opendir(length == 0 ? "/" : path);
  struct dirent *entry;

  if (directory == NULL) {
    return 0;
  }
  while ((cancelled == NULL || *cancelled == 0) && (entry = readdir(directory)) != NULL) {
    const char *name = entry->d_name;
    size_t nameLength = strlen(name);
    struct stat st;

    if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) {
      continue;
    }
    if (length + 1 + nameLength >= PATH_MAX) {
      continue;
    }
    path[length] = '/';
    memcpy(path + length + 1, name, nameLength + 1);
    if (lstat(path, &st) == 0) {
      if (S_ISDIR(st.st_mode)) {
        /* Another file system mounted here is not part of the folder. */
        if (st.st_dev == device && depth < MaxDepth) {
          total += Walk(path, length + 1 + nameLength, device, cancelled, depth + 1);
        }
      }
      else {
        total += (unsigned long long)st.st_blocks * 512;
      }
    }
    path[length] = '\0';
  }
  closedir(directory);
  return total;
}

unsigned long long GWFolderSpace(const char *path, volatile const int *cancelled)
{
  char buffer[PATH_MAX];
  size_t length;
  struct stat st;

  if (path == NULL || lstat(path, &st) != 0) {
    return 0;
  }
  if (!S_ISDIR(st.st_mode)) {
    return (unsigned long long)st.st_blocks * 512;
  }
  length = strlen(path);
  if (length == 0 || length >= PATH_MAX) {
    return 0;
  }
  memcpy(buffer, path, length + 1);
  /* "/" would otherwise give "//name". */
  while (length > 1 && buffer[length - 1] == '/') {
    buffer[--length] = '\0';
  }
  if (length == 1 && buffer[0] == '/') {
    /* The root is walked as "" plus "/name". */
    length = 0;
    buffer[0] = '\0';
  }
  return Walk(buffer, length, st.st_dev, cancelled, 0);
}

NSDate *GWLastOpenedDate(NSString *path)
{
  struct stat st;

  if (path == nil || lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)st.st_atime];
}

NSArray *GWSortedItemsWithFolderSizes(NSArray *items, GWSortKey key, BOOL ascending,
                                      NSDictionary *folderSizes)
{
  if (key != GWSortBySize || [folderSizes count] == 0) {
    return GWSortedItems(items, key, ascending);
  }
  return [items sortedArrayUsingComparator:^NSComparisonResult(GWItem *a, GWItem *b) {
    BOOL fa = a.kind == GWItemKindFolder, fb = b.kind == GWItemKindFolder;
    if (fa && fb) {
      /* Largest first, like the files; a folder still walking counts as
       * empty until the walk ends and the order is redone. */
      unsigned long long sa = [[folderSizes objectForKey:a.path] unsignedLongLongValue];
      unsigned long long sb = [[folderSizes objectForKey:b.path] unsignedLongLongValue];
      if (sa != sb) {
        NSComparisonResult primary = sa > sb ? NSOrderedAscending : NSOrderedDescending;
        return ascending ? primary : (NSComparisonResult)-primary;
      }
    }
    return GWCompareItems(a, b, key, ascending);
  }];
}

static BOOL Expand(NSString *folder, NSArray * (^children)(NSString *),
                   BOOL (^isFolder)(NSString *), NSUInteger limit, NSUInteger *added,
                   NSMutableArray *expanded, BOOL first)
{
  NSArray *shown = children(folder) ?: @[];
  if (!first && *added + [shown count] > limit) {
    return NO;
  }
  [expanded addObject:folder];
  *added += [shown count];
  for (NSString *path in shown) {
    if (isFolder(path) && !Expand(path, children, isFolder, limit, added, expanded, NO)) {
      return NO;
    }
  }
  return YES;
}

NSArray *GWRecursiveExpansion(NSString *folder, NSArray * (^children)(NSString *folder),
                              BOOL (^isFolder)(NSString *path), NSUInteger limit, NSUInteger *rows)
{
  NSMutableArray *expanded = [NSMutableArray array];
  NSUInteger added = 0;
  if (folder != nil) {
    Expand(folder, children, isFolder, limit, &added, expanded, YES);
  }
  if (rows != NULL) {
    *rows = added;
  }
  return expanded;
}

#pragma mark - Background walk

/* One generation of a walk.  The worker reads only the paths and the flag;
 * the flag is the only thing the main thread changes meanwhile. */
@interface GWFolderSizeJob : NSObject {
@public
  volatile int _cancelled;
}
@property (nonatomic, copy) NSArray *paths;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, weak) GWFolderSizeCalculator *calculator;
@end

@interface GWFolderSizeCalculator ()
- (void)jobDelivered:(NSArray *)result;
- (void)jobFinished:(GWFolderSizeJob *)job;
@end

@implementation GWFolderSizeJob

- (void)run:(id)unused
{
  @autoreleasepool {
    for (NSString *path in _paths) {
      if (_cancelled) {
        return;
      }
      unsigned long long size = GWFolderSpace([path fileSystemRepresentation], &_cancelled);
      if (_cancelled) {
        return;
      }
      [self performSelectorOnMainThread:@selector(deliver:)
                             withObject:@[ self, path, @(size) ]
                          waitUntilDone:NO];
    }
    [self performSelectorOnMainThread:@selector(finish) withObject:nil waitUntilDone:NO];
  }
}

/* The calculator is let go of on the main thread, so its weak reference is
 * read only there: read on the worker, it could hand over a calculator in the
 * middle of going away, and the delivery would reach a freed object. */
- (void)deliver:(NSArray *)result
{
  [_calculator jobDelivered:result];
}

- (void)finish
{
  [_calculator jobFinished:self];
}

@end

@implementation GWFolderSizeCalculator {
  void (^_sizeHandler)(NSString *, unsigned long long);
  void (^_completion)(void);
  GWFolderSizeJob *_job;
}

- (instancetype)initWithSizeHandler:(void (^)(NSString *path, unsigned long long size))sizeHandler
                         completion:(void (^)(void))completion
{
  self = [super init];
  if (self != nil) {
    _sizeHandler = [sizeHandler copy];
    _completion = [completion copy];
  }
  return self;
}

- (void)dealloc
{
  [self cancel];
}

- (BOOL)running
{
  return _job != nil;
}

- (void)calculatePaths:(NSArray *)paths
{
  [self cancel];
  _generation++;
  GWFolderSizeJob *job = [[GWFolderSizeJob alloc] init];
  job.paths = paths;
  job.generation = _generation;
  job.calculator = self;
  _job = job;
  [NSThread detachNewThreadSelector:@selector(run:) toTarget:job withObject:nil];
}

- (void)cancel
{
  if (_job != nil) {
    _job->_cancelled = 1;
    _job = nil;
  }
}

/* Only the current generation is delivered (S-CORE-047, S-VIEW-123). */
- (void)jobDelivered:(NSArray *)result
{
  GWFolderSizeJob *job = [result objectAtIndex:0];
  if (job != _job || job->_cancelled) {
    return;
  }
  if (_sizeHandler != nil) {
    _sizeHandler([result objectAtIndex:1], [[result objectAtIndex:2] unsignedLongLongValue]);
  }
}

- (void)jobFinished:(GWFolderSizeJob *)job
{
  if (job != _job || job->_cancelled) {
    return;
  }
  _job = nil;
  if (_completion != nil) {
    _completion();
  }
}

@end
