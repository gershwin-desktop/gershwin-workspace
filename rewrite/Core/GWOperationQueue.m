/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperationQueue.h"
#import "GWAdministrator.h"
#import "GWFileCopier.h"
#import "GWOperationPrivate.h"
#import "GWTrash.h"
#import "GWUndoStack.h"

#include <sys/stat.h>

static NSError *QueueError(GWOperationErrorCode code, NSString *path, NSString *reason)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (path != nil) {
    [info setObject:path forKey:GWOperationErrorPathKey];
    [info setObject:path forKey:NSFilePathErrorKey];
  }
  [info setObject:reason forKey:NSLocalizedDescriptionKey];
  return [NSError errorWithDomain:GWOperationErrorDomain code:code userInfo:info];
}

static BOOL Refuse(NSError **error, GWOperationErrorCode code, NSString *path, NSString *reason)
{
  if (error != NULL) {
    *error = QueueError(code, path, reason);
  }
  return NO;
}

/* Equal, inside, or holding: either path is affected by a change of the
 * other (S-OPS-007). */
static BOOL Overlaps(NSString *a, NSString *b)
{
  if ([a isEqual:b]) {
    return YES;
  }
  NSString *slashA = [a hasSuffix:@"/"] ? a : [a stringByAppendingString:@"/"];
  NSString *slashB = [b hasSuffix:@"/"] ? b : [b stringByAppendingString:@"/"];
  return [a hasPrefix:slashB] || [b hasPrefix:slashA];
}

static BOOL AnyOverlap(NSArray *these, NSArray *those)
{
  for (NSString *a in these) {
    for (NSString *b in those) {
      if (Overlaps(a, b)) {
        return YES;
      }
    }
  }
  return NO;
}

static NSString *ConfirmKey(GWOperationKind kind)
{
  switch (kind) {
    case GWOperationKindCopy:
      return @"copyConfirm";
    case GWOperationKindMove:
    case GWOperationKindPutBack:
      return @"moveConfirm";
    case GWOperationKindLink:
      return @"linkConfirm";
    case GWOperationKindDuplicate:
      return @"duplicateConfirm";
    case GWOperationKindTrash:
      return @"recycleConfirm";
    case GWOperationKindDelete:
    case GWOperationKindEmptyTrash:
      return @"destroyConfirm";
    default:
      return nil;
  }
}

@implementation GWOperationQueue {
  NSMutableArray *_operations;
  NSUInteger _nextIdentifier;
  NSUInteger _nextGroup;
  NSUInteger _currentGroup; /* set while an undo or redo submits */
}

+ (instancetype)sharedQueue
{
  static GWOperationQueue *shared;
  if (shared == nil) {
    shared = [[self alloc] initWithTrash:[GWTrash defaultTrash]];
    shared.postsDistributedNotifications = YES;
  }
  return shared;
}

+ (NSArray *)standardProtectedPaths
{
  NSMutableArray *paths = [NSMutableArray arrayWithObject:@"/"];
  NSArray *kinds = @[
    @(NSApplicationDirectory), @(NSLibraryDirectory), @(NSDocumentDirectory), @(NSDesktopDirectory)
  ];
  for (NSNumber *kind in kinds) {
    NSArray *found = NSSearchPathForDirectoriesInDomains((NSSearchPathDirectory)[kind integerValue],
                                                         NSAllDomainsMask, YES);
    for (NSString *path in found) {
      [paths addObject:[path stringByStandardizingPath]];
    }
  }
  return paths;
}

- (instancetype)initWithTrash:(GWTrash *)trash
{
  self = [super init];
  if (self != nil) {
    _trash = trash;
    _undoStack = [[GWUndoStack alloc] init];
    _operations = [NSMutableArray array];
    _protectedPaths = [[[self class] standardProtectedPaths] copy];
    _defaults = [NSUserDefaults standardUserDefaults];
    _nextIdentifier = 1;
    _nextGroup = 1;
    _readOnlyVolume = ^(NSString *path) {
      return GWPathIsOnReadOnlyVolume(path);
    };
  }
  return self;
}

- (instancetype)init
{
  return [self initWithTrash:[GWTrash defaultTrash]];
}

- (NSArray *)operations
{
  return [_operations copy];
}

+ (BOOL)kindNeedsConfirmation:(GWOperationKind)kind defaults:(NSUserDefaults *)defaults
{
  /* Only what cannot be undone asks by default (S-OPS-008); the key of the
   * operation, when true, skips the question (Core.md 3.3). */
  if (kind != GWOperationKindDelete && kind != GWOperationKindEmptyTrash) {
    return NO;
  }
  return ![defaults boolForKey:ConfirmKey(kind)];
}

#pragma mark Checks

- (BOOL)isProtected:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  for (NSString *protected in _protectedPaths) {
    if ([standard isEqual:[protected stringByStandardizingPath]]) {
      return YES;
    }
  }
  return [standard isEqual:@"/"] || [standard length] == 0;
}

/* A mount point: its device differs from its parent folder's. */
static BOOL IsMountPoint(NSString *path)
{
  struct stat st;
  struct stat parent;
  NSString *up = [path stringByDeletingLastPathComponent];
  if (lstat([path fileSystemRepresentation], &st) != 0 || !S_ISDIR(st.st_mode) ||
      stat([up fileSystemRepresentation], &parent) != 0) {
    return NO;
  }
  return st.st_dev != parent.st_dev;
}

static BOOL IsFolder(NSString *path)
{
  struct stat st;
  return path != nil && stat([path fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
}

- (void)announceMissing:(NSArray *)names inFolder:(NSString *)folder
{
  /* A stale icon disappears through the same notice as a delete
   * (S-OPS-004). */
  [self postChange:GWFileSystemDidChangeNotification
              info:@{
                GWFileSystemOperationKey : GWOperationNameForKind(GWOperationKindDelete),
                GWFileSystemSourceKey : folder,
                GWFileSystemDestinationKey : folder,
                GWFileSystemFilesKey : names,
                GWFileSystemOrigFilesKey : names
              }];
}

- (BOOL)validateRequest:(GWOperationRequest *)request error:(NSError **)error
{
  GWOperationKind kind = request.kind;
  NSString *source = request.source;
  if (kind == GWOperationKindEmptyTrash) {
    return YES;
  }
  if (source == nil || [request.names count] == 0) {
    return Refuse(error, GWOperationErrorMissingItem, source, @"the request names no items");
  }
  if (!IsFolder(source)) {
    return Refuse(error, GWOperationErrorMissingItem, source, @"the folder does not exist");
  }
  BOOL creates = kind == GWOperationKindNewFolder || kind == GWOperationKindNewFile;
  if (!creates) {
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *name in request.names) {
      struct stat st;
      if (lstat([[source stringByAppendingPathComponent:name] fileSystemRepresentation], &st) !=
          0) {
        [missing addObject:name];
      }
    }
    if ([missing count] > 0) {
      [self announceMissing:missing inFolder:source];
      return Refuse(error, GWOperationErrorMissingItem,
                    [source stringByAppendingPathComponent:[missing firstObject]],
                    @"the item does not exist");
    }
  }

  BOOL takesAway = kind == GWOperationKindMove || kind == GWOperationKindTrash ||
                   kind == GWOperationKindDelete || kind == GWOperationKindRename;
  /* Nobody can change a read-only volume: one refusal up front, rather than
   * a progress row and an error for every item (S-OPS-012). */
  if (takesAway && _readOnlyVolume(source)) {
    return Refuse(error, GWOperationErrorReadOnlyVolume, source, @"the volume is read-only");
  }
  for (NSString *name in request.names) {
    NSString *path = [source stringByAppendingPathComponent:name];
    if (takesAway && [self isProtected:path]) {
      return Refuse(error, GWOperationErrorProtectedFolder, path, @"the folder is protected");
    }
    /* Every client of the queue is refused, not only the window that
     * keeps the name field closed (S-CORE-079). */
    NSString *inTrash = kind == GWOperationKindRename ? [_trash renameRefusalForPath:path] : nil;
    if (inTrash != nil) {
      return Refuse(error, GWOperationErrorInTrash, path, inTrash);
    }
    /* Volumes are ejected, not trashed (S-OPS-407). */
    if (kind == GWOperationKindTrash && IsMountPoint(path)) {
      return Refuse(error, GWOperationErrorIsVolume, path, @"the item is a volume");
    }
  }

  BOOL transfers =
      kind == GWOperationKindCopy || kind == GWOperationKindMove || kind == GWOperationKindLink;
  if (transfers) {
    if (!IsFolder(request.destination)) {
      return Refuse(error, GWOperationErrorMissingItem, request.destination,
                    @"the destination folder does not exist");
    }
    /* Links in the folders are resolved, not in the items: a link is moved
     * as the link (S-OPS-006). */
    NSString *from = [source stringByResolvingSymlinksInPath];
    NSString *to = [request.destination stringByResolvingSymlinksInPath];
    if ([from isEqual:to] && !(kind == GWOperationKindCopy && request.duplicatesInPlace) &&
        [request.targetNames count] == 0) {
      return Refuse(error, GWOperationErrorAlreadyInFolder, request.destination,
                    @"the items are already in this folder");
    }
    for (NSString *name in request.names) {
      NSString *item = [from stringByAppendingPathComponent:name];
      if ([to isEqual:item] || [to hasPrefix:[item stringByAppendingString:@"/"]]) {
        return Refuse(error, GWOperationErrorIntoItself, item,
                      @"the item cannot be put into itself");
      }
    }
  }
  if (kind == GWOperationKindAlias && !IsFolder(request.destination ?: source)) {
    return Refuse(error, GWOperationErrorMissingItem, request.destination,
                  @"the destination folder does not exist");
  }
  if (kind == GWOperationKindRename && !IsFolder(request.destination)) {
    return Refuse(error, GWOperationErrorMissingItem, request.destination,
                  @"the destination folder does not exist");
  }
  return YES;
}

#pragma mark Locks

- (void)assignLocks:(GWOperation *)op
{
  GWOperationRequest *request = op.request;
  NSString *source = [request.source stringByStandardizingPath];
  NSMutableArray *items = [NSMutableArray array];
  NSArray *names = request.kind == GWOperationKindEmptyTrash ? @[] : request.names;
  for (NSString *name in names) {
    [items addObject:[source stringByAppendingPathComponent:name]];
  }
  NSString *destination = [request.destination stringByStandardizingPath];
  NSMutableArray *exclusive = [NSMutableArray array];
  NSArray *shared = @[];
  switch (request.kind) {
    case GWOperationKindCopy:
    case GWOperationKindLink:
      shared = items;
      [exclusive addObject:destination];
      break;
    case GWOperationKindDuplicate:
      /* The copies appear beside the originals: only the new names change. */
      shared = items;
      break;
    case GWOperationKindMove:
      [exclusive addObjectsFromArray:items];
      [exclusive addObject:destination];
      break;
    case GWOperationKindTrash:
      [exclusive addObjectsFromArray:items];
      [exclusive addObject:_trash.path];
      break;
    case GWOperationKindPutBack:
      [exclusive addObjectsFromArray:items];
      for (NSString *name in names) {
        NSString *original = [_trash originalPathForName:name];
        if (original != nil) {
          [exclusive addObject:original];
        }
      }
      break;
    case GWOperationKindDelete:
      /* A delete locks only what it deletes. */
      [exclusive addObjectsFromArray:items];
      break;
    case GWOperationKindEmptyTrash:
      [exclusive addObject:_trash.path];
      break;
    case GWOperationKindRename:
      [exclusive addObjectsFromArray:items];
      [exclusive
          addObject:[destination stringByAppendingPathComponent:[request.targetNames firstObject]]];
      break;
    case GWOperationKindNewFolder:
    case GWOperationKindNewFile:
      [exclusive addObjectsFromArray:items];
      break;
    case GWOperationKindAlias:
      /* Only new names appear: beside the originals nothing else changes,
       * elsewhere the destination is locked like a link's. */
      shared = items;
      if (destination != nil && ![destination isEqual:source]) {
        [exclusive addObject:destination];
      }
      break;
  }
  op.exclusivePaths = exclusive;
  op.sharedPaths = shared;

  unsigned long long from = 0;
  unsigned long long to = 0;
  GWDeviceOfPath(source ?: _trash.path, &from);
  NSString *target = request.kind == GWOperationKindTrash ? _trash.path : (destination ?: source);
  if (!GWDeviceOfPath(target, &to)) {
    to = from;
  }
  op.volumeKey = [NSString stringWithFormat:@"%llu:%llu", from, to];
}

- (BOOL)operationIsBlocked:(GWOperation *)op
{
  for (GWOperation *running in _operations) {
    if (op.group != 0 && running.group == op.group) {
      continue;
    }
    if (AnyOverlap(op.exclusivePaths, running.exclusivePaths) ||
        AnyOverlap(op.exclusivePaths, running.sharedPaths) ||
        AnyOverlap(op.sharedPaths, running.exclusivePaths)) {
      return YES;
    }
  }
  return NO;
}

#pragma mark Requests

- (GWOperation *)addRequest:(GWOperationRequest *)request
                   delegate:(id<GWOperationDelegate>)delegate
                      error:(NSError **)error
{
  if (![self validateRequest:request error:error]) {
    return nil;
  }
  /* An Option-drag into the items' own folder duplicates them (S-OPS-006). */
  if (request.kind == GWOperationKindCopy && request.duplicatesInPlace &&
      [[request.source stringByResolvingSymlinksInPath]
          isEqual:[request.destination stringByResolvingSymlinksInPath]]) {
    request = [request copyWithKind:GWOperationKindDuplicate];
  }
  GWOperation *op = [[GWOperation alloc] initWithRequest:request
                                              identifier:_nextIdentifier++
                                                   queue:self
                                                   trash:_trash];
  op.delegate = delegate;
  op.group = _currentGroup;
  op.treatsMovesAsCrossVolume = _treatsMovesAsCrossVolume;
  [self assignLocks:op];
  if ([self operationIsBlocked:op]) {
    Refuse(error, GWOperationErrorInUse, request.source,
           @"some files are in use by another operation");
    return nil;
  }
  [_operations addObject:op];
  if (op.needsConfirmation) {
    op.confirmationPending = YES;
    __weak GWOperationQueue *weakSelf = self;
    __weak GWOperation *weakOp = op;
    [op requestConfirmation:^(BOOL proceed) {
      GWOperation *strongOp = weakOp;
      if (strongOp == nil) {
        return;
      }
      strongOp.confirmationPending = NO;
      if (proceed) {
        [weakSelf admit:strongOp];
      }
      else {
        [strongOp endWithoutRunning];
      }
    }];
  }
  else {
    [self admit:op];
  }
  return op;
}

/* (T-036) After the confirmation: what the user may not do runs as the
 * administrator when the user authenticates, and not at all when the user
 * cancels (S-OPS-012). */
- (void)admit:(GWOperation *)op
{
  GWOperationRequest *request = op.request;
  if (request.asAdministrator && _administratorCommand != nil) {
    op.administratorCommand = _administratorCommand;
  }
  NSString *blocked = nil;
  if (_administratorCommand != nil && op.administratorCommand == nil &&
      [op.delegate respondsToSelector:@selector(operation:authenticateForPath:reply:)]) {
    blocked = GWPathNeedingAdministrator(request, _trash);
  }
  if (blocked == nil) {
    [self startWaitingOperations];
    return;
  }
  op.confirmationPending = YES;
  __weak GWOperationQueue *weakSelf = self;
  __weak GWOperation *weakOp = op;
  NSArray *command = _administratorCommand;
  [op requestAuthenticationForPath:blocked
                              done:^(BOOL authenticate) {
                                GWOperation *strongOp = weakOp;
                                if (strongOp == nil) {
                                  return;
                                }
                                strongOp.confirmationPending = NO;
                                if (authenticate) {
                                  strongOp.administratorCommand = command;
                                  [weakSelf startWaitingOperations];
                                }
                                else {
                                  [strongOp endWithoutRunning];
                                }
                              }];
}

- (NSArray *)addRequests:(NSArray *)requests
                delegate:(id<GWOperationDelegate>)delegate
                   error:(NSError **)error
{
  for (GWOperationRequest *request in requests) {
    if (![self validateRequest:request error:error]) {
      return nil;
    }
  }
  NSMutableArray *ops = [NSMutableArray array];
  NSUInteger outer = _currentGroup;
  _currentGroup = _nextGroup++;
  for (GWOperationRequest *request in requests) {
    GWOperation *op = [self addRequest:request delegate:delegate error:error];
    if (op == nil) {
      for (GWOperation *added in ops) {
        [added stop];
      }
      _currentGroup = outer;
      return nil;
    }
    [ops addObject:op];
  }
  _currentGroup = outer;
  return ops;
}

/* Starts each pending operation whose volumes are free; operations on the
 * same pair of volumes run one after the other. */
- (void)startWaitingOperations
{
  NSMutableSet *busy = [NSMutableSet set];
  for (GWOperation *op in _operations) {
    if (op.started) {
      [busy addObject:op.volumeKey];
    }
  }
  for (GWOperation *op in [_operations copy]) {
    if (op.started || op.confirmationPending || op.isStopped) {
      continue;
    }
    if ([busy containsObject:op.volumeKey]) {
      continue;
    }
    [busy addObject:op.volumeKey];
    [op start];
  }
}

- (void)cancelPendingOperation:(GWOperation *)operation
{
  if (!operation.started && [_operations containsObject:operation]) {
    [operation endWithoutRunning];
  }
}

- (void)operationDidEnd:(GWOperation *)operation
{
  [_operations removeObject:operation];
  GWUndoRole role = operation.request.undoRole;
  if (role != GWUndoRoleUndo) {
    GWUndoRecord *record = [GWUndoRecord recordForOperation:operation];
    if (record != nil) {
      if (role == GWUndoRoleRedo) {
        [_undoStack pushRecordKeepingRedo:record];
      }
      else {
        [_undoStack pushRecord:record];
      }
    }
  }
  [self startWaitingOperations];
}

- (void)postChange:(NSString *)name info:(NSDictionary *)info
{
  [[NSNotificationCenter defaultCenter] postNotificationName:name object:nil userInfo:info];
  if (_postsDistributedNotifications) {
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:name
                                                                   object:nil
                                                                 userInfo:info];
  }
}

#pragma mark Undo and redo

- (NSArray *)submit:(NSArray *)requests
               role:(GWUndoRole)role
           delegate:(id<GWOperationDelegate>)delegate
              error:(NSError **)error
{
  NSMutableArray *ops = [NSMutableArray array];
  _currentGroup = _nextGroup++;
  for (GWOperationRequest *request in requests) {
    request.undoRole = role;
    request.confirmed = YES;
    GWOperation *op = [self addRequest:request delegate:delegate error:error];
    if (op == nil) {
      for (GWOperation *added in ops) {
        [added stop];
      }
      _currentGroup = 0;
      return nil;
    }
    [ops addObject:op];
  }
  _currentGroup = 0;
  return ops;
}

/* Refuses requests whose paths a running operation works on, before
 * anything is changed (S-OPS-507). */
- (BOOL)requestsAreFree:(NSArray *)requests error:(NSError **)error
{
  for (GWOperationRequest *request in requests) {
    GWOperation *probe = [[GWOperation alloc] initWithRequest:request
                                                   identifier:0
                                                        queue:self
                                                        trash:_trash];
    [self assignLocks:probe];
    if ([self operationIsBlocked:probe]) {
      return Refuse(error, GWOperationErrorInUse, request.source,
                    @"some files are in use by another operation");
    }
  }
  return YES;
}

- (NSArray *)undoWithDelegate:(id<GWOperationDelegate>)delegate error:(NSError **)error
{
  GWUndoRecord *record = _undoStack.undoRecord;
  if (record == nil) {
    Refuse(error, GWOperationErrorNothingToUndo, nil, @"there is nothing to undo");
    return nil;
  }
  NSArray *requests = [record undoRequests:error];
  if (requests == nil || ![self requestsAreFree:requests error:error]) {
    return nil;
  }
  if (![record recreateRemovedFolders:error]) {
    return nil;
  }
  NSArray *ops = [self submit:requests role:GWUndoRoleUndo delegate:delegate error:error];
  if (ops != nil) {
    [_undoStack commitUndo];
  }
  return ops;
}

- (NSArray *)redoWithDelegate:(id<GWOperationDelegate>)delegate error:(NSError **)error
{
  GWUndoRecord *record = _undoStack.redoRecord;
  if (record == nil) {
    Refuse(error, GWOperationErrorNothingToUndo, nil, @"there is nothing to redo");
    return nil;
  }
  NSArray *requests = [record redoRequests:error];
  if (requests == nil || ![self requestsAreFree:requests error:error]) {
    return nil;
  }
  NSArray *ops = [self submit:requests role:GWUndoRoleRedo delegate:delegate error:error];
  if (ops != nil) {
    [_undoStack commitRedo];
  }
  return ops;
}

@end
