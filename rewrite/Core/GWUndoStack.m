/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWUndoStack.h"
#import "GWFileCopier.h"
#import "GWItem.h"
#import "GWLocalization.h"

#include <errno.h>
#include <sys/stat.h>

static NSError *UndoError(GWOperationErrorCode code, NSString *path, NSString *reason)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (path != nil) {
    [info setObject:path forKey:GWOperationErrorPathKey];
    [info setObject:path forKey:NSFilePathErrorKey];
  }
  [info setObject:reason forKey:NSLocalizedDescriptionKey];
  return [NSError errorWithDomain:GWOperationErrorDomain code:code userInfo:info];
}

static NSArray *Fail(NSError **error, GWOperationErrorCode code, NSString *path, NSString *reason)
{
  if (error != NULL) {
    *error = UndoError(code, path, reason);
  }
  return nil;
}

static BOOL Exists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

static GWItemIdentity *IdentityOf(NSString *path)
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  return [GWItemIdentity identityWithDevice:(unsigned long long)st.st_dev
                                      inode:(unsigned long long)st.st_ino];
}

/* Items grouped by a pair of folders, in the order first met; each group
 * becomes one operation (S-OPS-504). */
@interface GWItemGroups : NSObject
@property (nonatomic, readonly) NSMutableArray *keys;
@property (nonatomic, readonly) NSMutableDictionary *groups;
- (void)addItem:(GWOperationItem *)item from:(NSString *)from to:(NSString *)to;
@end

@implementation GWItemGroups
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _keys = [NSMutableArray array];
    _groups = [NSMutableDictionary dictionary];
  }
  return self;
}
- (void)addItem:(GWOperationItem *)item from:(NSString *)from to:(NSString *)to
{
  NSArray *key = @[ from, to ];
  NSMutableArray *group = [_groups objectForKey:key];
  if (group == nil) {
    group = [NSMutableArray array];
    [_groups setObject:group forKey:key];
    [_keys addObject:key];
  }
  [group addObject:item];
}
@end

@implementation GWUndoRecord

+ (instancetype)recordForOperation:(GWOperation *)operation
{
  switch (operation.kind) {
    case GWOperationKindDelete:
    case GWOperationKindEmptyTrash:
      /* Nothing is left to restore (S-OPS-502). */
      return nil;
    case GWOperationKindCompress:
    case GWOperationKindExtract:
      /* The original items stay as they were; the archive or folder
       * made is moved to the Trash like any item (S-OPS-701). */
      return nil;
    default:
      break;
  }
  NSArray *items = operation.completedItems;
  if ([items count] == 0) {
    return nil;
  }
  GWUndoRecord *record = [[self alloc] init];
  record->_kind = operation.kind;
  record->_items = [items copy];
  record->_removedSourceFolders = [operation.removedSourceFolders copy];
  record->_removedSourceFolderModes = [operation.removedSourceFolderModes copy];
  return record;
}

- (GWOperationKind)titleKind
{
  /* A put back reads as a move (S-OPS-501). */
  return _kind == GWOperationKindPutBack ? GWOperationKindMove : _kind;
}

- (NSUInteger)itemCount
{
  return [_items count];
}

- (NSString *)firstName
{
  GWOperationItem *item = [_items firstObject];
  return [(item.fromPath ?: item.toPath) lastPathComponent];
}

- (BOOL)takesItemsAway
{
  return _kind == GWOperationKindMove || _kind == GWOperationKindTrash ||
         _kind == GWOperationKindPutBack || _kind == GWOperationKindRename;
}

- (BOOL)folderWillExist:(NSString *)folder
{
  BOOL isDir = NO;
  return ([[NSFileManager defaultManager] fileExistsAtPath:folder isDirectory:&isDir] && isDir) ||
         [_removedSourceFolders containsObject:folder];
}

- (NSArray *)undoRequests:(NSError **)error
{
  /* Everything the operation produced must still be the very item, and
   * every name it goes back to must be free (S-OPS-505). */
  for (GWOperationItem *item in _items) {
    if (!Exists(item.toPath)) {
      return Fail(error, GWOperationErrorItemGone, item.toPath,
                  GWLocalized(@"the item is gone", @"reason, made a sentence"));
    }
    if (item.identity != nil && ![IdentityOf(item.toPath) isEqual:item.identity]) {
      return Fail(error, GWOperationErrorItemReplaced, item.toPath,
                  GWLocalized(@"the item was replaced", @"reason, made a sentence"));
    }
    if ([self takesItemsAway]) {
      if (Exists(item.fromPath)) {
        return Fail(error, GWOperationErrorNameTaken, item.fromPath,
                    GWLocalized(@"the name is taken", @"reason, made a sentence"));
      }
      if (![self folderWillExist:[item.fromPath stringByDeletingLastPathComponent]]) {
        return Fail(error, GWOperationErrorItemGone,
                    [item.fromPath stringByDeletingLastPathComponent],
                    GWLocalized(@"the folder is gone", @"reason, made a sentence"));
      }
    }
  }

  NSMutableArray *requests = [NSMutableArray array];
  if (_kind == GWOperationKindRename) {
    for (GWOperationItem *item in _items) {
      [requests addObject:[GWOperationRequest renameRequestFrom:item.toPath to:item.fromPath]];
    }
    return requests;
  }
  GWItemGroups *groups = [[GWItemGroups alloc] init];
  for (GWOperationItem *item in _items) {
    NSString *to = [item.toPath stringByDeletingLastPathComponent];
    NSString *from = item.fromPath != nil ? [item.fromPath stringByDeletingLastPathComponent] : to;
    [groups addItem:item from:from to:to];
  }
  for (NSArray *key in groups.keys) {
    NSArray *group = [groups.groups objectForKey:key];
    NSString *from = [key objectAtIndex:0];
    NSString *to = [key objectAtIndex:1];
    NSArray *names = [[group valueForKey:@"toPath"] valueForKey:@"lastPathComponent"];
    GWOperationRequest *request;
    switch (_kind) {
      case GWOperationKindMove:
      case GWOperationKindTrash:
        /* Back under the names they had, also after a Keep Both or a clash
         * in the Trash. */
        request = [GWOperationRequest requestWithKind:GWOperationKindMove
                                               source:to
                                          destination:from
                                                names:names];
        request.targetNames = [[group valueForKey:@"fromPath"] valueForKey:@"lastPathComponent"];
        break;
      default:
        /* A copy, duplicate, link, alias, new folder or put back goes to the
         * Trash, never deleted (S-OPS-504). */
        request = [GWOperationRequest requestWithKind:GWOperationKindTrash
                                               source:to
                                          destination:nil
                                                names:names];
        break;
    }
    [requests addObject:request];
  }
  return requests;
}

- (NSArray *)redoRequests:(NSError **)error
{
  for (GWOperationItem *item in _items) {
    if (item.fromPath != nil && !Exists(item.fromPath)) {
      return Fail(error, GWOperationErrorItemGone, item.fromPath,
                  GWLocalized(@"the item is gone", @"reason, made a sentence"));
    }
    if (_kind != GWOperationKindTrash && Exists(item.toPath)) {
      return Fail(error, GWOperationErrorNameTaken, item.toPath,
                  GWLocalized(@"the name is taken", @"reason, made a sentence"));
    }
  }
  NSMutableArray *requests = [NSMutableArray array];
  if (_kind == GWOperationKindRename) {
    for (GWOperationItem *item in _items) {
      [requests addObject:[GWOperationRequest renameRequestFrom:item.fromPath to:item.toPath]];
    }
    return requests;
  }
  if (_kind == GWOperationKindNewFolder || _kind == GWOperationKindNewFile) {
    for (GWOperationItem *item in _items) {
      [requests addObject:[GWOperationRequest
                              requestToCreate:_kind
                                     inFolder:[item.toPath stringByDeletingLastPathComponent]
                                         name:[item.toPath lastPathComponent]]];
    }
    return requests;
  }
  GWItemGroups *groups = [[GWItemGroups alloc] init];
  for (GWOperationItem *item in _items) {
    [groups addItem:item
               from:[item.fromPath stringByDeletingLastPathComponent]
                 to:[item.toPath stringByDeletingLastPathComponent]];
  }
  for (NSArray *key in groups.keys) {
    NSArray *group = [groups.groups objectForKey:key];
    NSArray *names = [[group valueForKey:@"fromPath"] valueForKey:@"lastPathComponent"];
    GWOperationKind kind = _kind == GWOperationKindPutBack ? GWOperationKindMove : _kind;
    NSString *destination = kind == GWOperationKindTrash ? nil : [key objectAtIndex:1];
    GWOperationRequest *request = [GWOperationRequest requestWithKind:kind
                                                               source:[key objectAtIndex:0]
                                                          destination:destination
                                                                names:names];
    if (kind != GWOperationKindTrash) {
      request.targetNames = [[group valueForKey:@"toPath"] valueForKey:@"lastPathComponent"];
    }
    [requests addObject:request];
  }
  return requests;
}

- (BOOL)recreateRemovedFolders:(NSError **)error
{
  /* Made before the undo operations run, since those run on their own and
   * cannot wait for a folder to be made (S-OPS-506). */
  for (NSString *folder in _removedSourceFolders) {
    if (Exists(folder)) {
      continue;
    }
    mode_t mode = (mode_t)[[_removedSourceFolderModes objectForKey:folder] unsignedIntValue];
    if (mode == 0) {
      mode = 0755;
    }
    if (mkdir([folder fileSystemRepresentation], 0700) != 0 ||
        chmod([folder fileSystemRepresentation], mode) != 0) {
      if (error != NULL) {
        *error = GWPOSIXError(errno, folder);
      }
      return NO;
    }
  }
  return YES;
}

@end

@implementation GWUndoStack {
  NSMutableArray *_undo;
  NSMutableArray *_redo;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _undo = [NSMutableArray array];
    _redo = [NSMutableArray array];
    _limit = 20;
  }
  return self;
}

- (GWUndoRecord *)undoRecord
{
  return [_undo lastObject];
}

- (GWUndoRecord *)redoRecord
{
  return [_redo lastObject];
}

- (NSUInteger)undoCount
{
  return [_undo count];
}

- (NSUInteger)redoCount
{
  return [_redo count];
}

- (void)pushRecordKeepingRedo:(GWUndoRecord *)record
{
  [_undo addObject:record];
  while ([_undo count] > _limit) {
    [_undo removeObjectAtIndex:0];
  }
}

- (void)pushRecord:(GWUndoRecord *)record
{
  [_redo removeAllObjects];
  [self pushRecordKeepingRedo:record];
}

- (void)commitUndo
{
  GWUndoRecord *record = [_undo lastObject];
  if (record != nil) {
    [_undo removeLastObject];
    [_redo addObject:record];
  }
}

- (void)commitRedo
{
  [_redo removeLastObject];
}

- (void)removeAllRecords
{
  [_undo removeAllObjects];
  [_redo removeAllObjects];
}

@end
