/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWTrashOrigins.h"
#import "DSStore.h"
#import "DSStoreEntry.h"
#import "GWFileUndoRecord.h"

static NSString *const GWPutBackFolderCode = @"ptbL";
static NSString *const GWPutBackNameCode = @"ptbN";

static NSString *storePathInFolder(NSString *folder)
{
  return [folder stringByAppendingPathComponent:@".DS_Store"];
}

/* The folder's store, read; a new one when it has none. nil when there is
 * one that cannot be read, which is then left alone. */
static DSStore *storeOfFolder(NSString *folder)
{
  NSString *path = storePathInFolder(folder);
  DSStore *store;

  if ([[NSFileManager defaultManager] fileExistsAtPath:path] == NO) {
    return [DSStore createStoreAtPath:path withEntries:nil];
  }
  store = [DSStore storeWithPath:path];
  return [store load] ? store : nil;
}

/* Whether anything, a broken link included, is at path. */
static BOOL itemExistsAtPath(NSString *path)
{
  return [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] != nil;
}

@implementation GWTrashOrigins

+ (void)recordOrigins:(NSDictionary *)originsByTrashedPath
{
  NSMutableDictionary *byFolder = [NSMutableDictionary dictionary];
  NSString *trashed;
  NSString *folder;

  for (trashed in originsByTrashedPath) {
    NSString *dir = [trashed stringByDeletingLastPathComponent];
    NSMutableArray *items = [byFolder objectForKey:dir];

    if (items == nil) {
      items = [NSMutableArray array];
      [byFolder setObject:items forKey:dir];
    }
    [items addObject:trashed];
  }

  for (folder in byFolder) {
    DSStore *store = storeOfFolder(folder);
    NSSet *codes = [NSSet setWithObjects:GWPutBackFolderCode, GWPutBackNameCode, nil];
    NSString *name;

    if (store == nil) {
      continue;
    }
    for (name in [store allFilenames]) {
      if (itemExistsAtPath([folder stringByAppendingPathComponent:name]) == NO) {
        [store removeEntriesForFilename:name codes:codes];
      }
    }
    for (trashed in [byFolder objectForKey:folder]) {
      NSString *origin = [originsByTrashedPath objectForKey:trashed];
      NSString *from = [origin stringByDeletingLastPathComponent];
      /* From the root, without its slash, ending in one: "home/me/". */
      NSString *location =
          [from isEqual:@"/"] ? @"" : [[from substringFromIndex:1] stringByAppendingString:@"/"];

      name = [trashed lastPathComponent];
      [store setEntry:[[[DSStoreEntry alloc] initWithFilename:name
                                                         code:GWPutBackFolderCode
                                                         type:@"ustr"
                                                        value:location] autorelease]];
      [store setEntry:[[[DSStoreEntry alloc] initWithFilename:name
                                                         code:GWPutBackNameCode
                                                         type:@"ustr"
                                                        value:[origin lastPathComponent]]
                          autorelease]];
    }
    [store save];
  }
}

+ (NSString *)originOfTrashedItemAtPath:(NSString *)path
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  NSString *name = [path lastPathComponent];
  DSStore *store;
  id location;
  id oldName;

  if ([[NSFileManager defaultManager] fileExistsAtPath:storePathInFolder(folder)] == NO) {
    return nil;
  }
  store = [DSStore storeWithPath:storePathInFolder(folder)];
  if ([store load] == NO) {
    return nil;
  }
  location = [[store entryForFilename:name code:GWPutBackFolderCode] value];
  oldName = [[store entryForFilename:name code:GWPutBackNameCode] value];
  if ([location isKindOfClass:[NSString class]] == NO ||
      [oldName isKindOfClass:[NSString class]] == NO || [oldName length] == 0) {
    return nil;
  }
  return [[@"/" stringByAppendingString:location] stringByAppendingPathComponent:oldName];
}

+ (NSArray *)putBackOperationsForPaths:(NSArray *)paths
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *moves = [NSMutableArray array];
  NSMutableArray *renames = [NSMutableArray array];
  NSString *path;

  for (path in paths) {
    NSString *origin = [self originOfTrashedItemAtPath:path];
    NSString *source = [path stringByDeletingLastPathComponent];
    NSString *destination = [origin stringByDeletingLastPathComponent];
    BOOL isDir = NO;
    NSDictionary *move = nil;

    if (origin == nil || [fm fileExistsAtPath:destination isDirectory:&isDir] == NO ||
        isDir == NO || itemExistsAtPath(origin)) {
      return nil;
    }
    if ([[path lastPathComponent] isEqual:[origin lastPathComponent]] == NO) {
      [renames addObject:[NSDictionary dictionaryWithObjectsAndKeys:GWFileUndoRenameOperation,
                                                                    @"operation", path, @"source",
                                                                    origin, @"destination",
                                                                    [NSArray arrayWithObject:@""],
                                                                    @"files", nil]];
      continue;
    }
    /* Those from one folder go back together, as they went. */
    for (NSDictionary *m in moves) {
      if ([[m objectForKey:@"source"] isEqual:source] &&
          [[m objectForKey:@"destination"] isEqual:destination]) {
        move = m;
        break;
      }
    }
    if (move == nil) {
      move =
          [NSDictionary dictionaryWithObjectsAndKeys:GWFileUndoRecycleOutOperation, @"operation",
                                                     source, @"source", destination, @"destination",
                                                     [NSMutableArray array], @"files", nil];
      [moves addObject:move];
    }
    [[move objectForKey:@"files"] addObject:[path lastPathComponent]];
  }
  return [moves arrayByAddingObjectsFromArray:renames];
}

@end
