/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperationQueue.h"
#import "GWAdministrator.h"
#import "GWAskWithin.h"
#import "GWFileCopier.h"
#import "GWLocalization.h"
#import "GWOperationPrivate.h"
#import "GWPreferencesDescriptions.h"
#import "GWTrash.h"
#import "GWUndoStack.h"

#include <sys/stat.h>

/* What the checks and the locks of a request need from the file system,
 * gathered on any thread so that a hung volume holds only that thread. */
@interface GWRequestFacts : NSObject
/* The request itself, or the duplicate it stands for (S-OPS-006). */
@property (nonatomic, strong) GWOperationRequest *request;
@property (nonatomic) BOOL sourceIsFolder;
@property (nonatomic) BOOL destinationIsFolder;
@property (nonatomic, copy) NSArray *missing;
@property (nonatomic, copy) NSSet *volumes; /* paths that are mount points */
@property (nonatomic, copy) NSString *resolvedSource;
@property (nonatomic, copy) NSString *resolvedDestination;
@property (nonatomic, copy) NSArray *originals; /* where Put Back writes */
@property (nonatomic, copy) NSString *volumeKey;
@property (nonatomic, copy) NSString *needsAdministrator;
@end

@implementation GWRequestFacts
@end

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

static BOOL IsOrIsInside(NSString *path, NSString *item)
{
  return [path isEqual:item] ||
         [path hasPrefix:[item hasSuffix:@"/"] ? item : [item stringByAppendingString:@"/"]];
}

/* Equal, inside, or holding: either path is affected by a change of the
 * other (S-OPS-007). */
static BOOL Overlaps(NSString *a, NSString *b)
{
  return IsOrIsInside(a, b) || IsOrIsInside(b, a);
}

const NSTimeInterval GWOperationNoticeDelay = 0.5;
NSString *const GWOperationBusyItemsDidChangeNotification =
    @"GWOperationBusyItemsDidChangeNotification";

/* The operations of every queue whose items are busy, on the main thread:
 * a view asks about an item, not about a queue (S-OPS-007a). */
static NSMutableArray *BusyOperations;

/* What those operations make busy, kept as hash tables so that a question
 * about one path costs the same whether ten items are busy or ten
 * thousand: a folder asks about every item it shows.  The names are kept
 * by folder, as an operation has them, so ten thousand items are put in
 * and taken out without making a path for each.  Counted, as two
 * operations may share an item. */
static NSMutableDictionary *BusyItemNames;   /* folder -> names busy with all they hold */
static NSMutableDictionary *BusyFolderNames; /* folder -> names of folders busy themselves only */
static NSUInteger BusyLookups;

static void CountBusyNames(NSMutableDictionary *table, NSString *folder, NSArray *names, BOOL add)
{
  NSCountedSet *counted = [table objectForKey:folder];
  if (add && counted == nil) {
    counted = [NSCountedSet set];
    [table setObject:counted forKey:folder];
  }
  for (NSString *name in names) {
    if (add) {
      [counted addObject:name];
    }
    else {
      [counted removeObject:name];
    }
  }
  if (!add && counted != nil && [counted count] == 0) {
    [table removeObjectForKey:folder];
  }
}

/* The folder and the name of a standardized path; NO for the root. */
static BOOL SplitPath(NSString *path, NSString **folder, NSString **name)
{
  NSUInteger length = [path length];
  if (length > 1 && [path hasSuffix:@"/"]) {
    path = [path stringByStandardizingPath];
    length = [path length];
  }
  NSUInteger slash = [path rangeOfString:@"/" options:NSBackwardsSearch].location;
  if (slash == NSNotFound || slash + 1 >= length) {
    return NO;
  }
  *folder = slash == 0 ? @"/" : [path substringToIndex:slash];
  *name = [path substringFromIndex:slash + 1];
  return YES;
}

static void CountBusyOperation(GWOperation *op, BOOL add)
{
  if (BusyItemNames == nil) {
    BusyItemNames = [NSMutableDictionary dictionary];
    BusyFolderNames = [NSMutableDictionary dictionary];
  }
  NSDictionary *groups = op.busyNames;
  for (NSString *folder in groups) {
    CountBusyNames(BusyItemNames, folder, [groups objectForKey:folder], add);
  }
  NSString *folder = nil, *name = nil;
  for (NSString *item in op.busyItems) {
    if (SplitPath(item, &folder, &name)) {
      CountBusyNames(BusyItemNames, folder, @[ name ], add);
    }
  }
  if (op.busyFolder != nil && SplitPath(op.busyFolder, &folder, &name)) {
    CountBusyNames(BusyFolderNames, folder, @[ name ], add);
  }
}

static BOOL IsBusyName(NSMutableDictionary *table, NSString *path)
{
  NSString *folder = nil, *name = nil;
  BusyLookups++;
  return SplitPath(path, &folder, &name) && [[table objectForKey:folder] containsObject:name];
}

/* Whether path is one of the busy items or inside one. */
static BOOL IsInBusyItem(NSString *path)
{
  NSString *folder = nil, *name = nil;
  while ([BusyItemNames count] > 0 && SplitPath(path, &folder, &name)) {
    BusyLookups++;
    if ([[BusyItemNames objectForKey:folder] containsObject:name]) {
      return YES;
    }
    path = folder;
  }
  return NO;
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
    case GWOperationKindAlias:
      /* Make Alias is the link the user makes from the menu. */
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

+ (BOOL)pathIsBusy:(NSString *)path
{
  if ([BusyOperations count] == 0) {
    return NO;
  }
  path = [path stringByStandardizingPath];
  return IsBusyName(BusyFolderNames, path) || IsInBusyItem(path);
}

+ (NSSet *)busyNamesInFolder:(NSString *)folder allBusy:(BOOL *)allBusy
{
  BOOL all = [BusyOperations count] > 0 && IsInBusyItem(folder);
  if (allBusy != NULL) {
    *allBusy = all;
  }
  if (all || [BusyOperations count] == 0) {
    return nil;
  }
  BusyLookups++;
  NSSet *items = [BusyItemNames objectForKey:folder];
  NSSet *folders = [BusyFolderNames objectForKey:folder];
  if ([folders count] == 0) {
    return items;
  }
  return items != nil ? [items setByAddingObjectsFromSet:folders] : folders;
}

+ (NSUInteger)busyLookupCount
{
  return BusyLookups;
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
  /* The Confirmation box of the operation, read the way the preferences
   * show it, so a ticked box asks and an untouched one has the default
   * the pane shows: only what cannot be undone (S-OPS-008, S-PREF-108). */
  NSString *key = ConfirmKey(kind);
  GWSettingDescription *setting =
      key != nil ? [GWPreferencesDescriptions descriptionForKey:key] : nil;
  return setting != nil && [[GWPreferencesDescriptions valueOf:setting in:defaults] boolValue];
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

#pragma mark Facts

- (GWRequestFacts *)factsForRequest:(GWOperationRequest *)request asksAdministrator:(BOOL)asks
{
  GWRequestFacts *facts = [[GWRequestFacts alloc] init];
  GWOperationKind kind = request.kind;
  NSString *source = request.source;
  facts.sourceIsFolder = IsFolder(source);
  facts.destinationIsFolder = IsFolder(request.destination);
  BOOL transfers =
      kind == GWOperationKindCopy || kind == GWOperationKindMove || kind == GWOperationKindLink;
  if (transfers) {
    /* Links in the folders are resolved, not in the items: a link is moved
     * as the link (S-OPS-006). */
    facts.resolvedSource = [source stringByResolvingSymlinksInPath];
    facts.resolvedDestination = [request.destination stringByResolvingSymlinksInPath];
  }
  /* An Option-drag into the items' own folder duplicates them (S-OPS-006). */
  if (kind == GWOperationKindCopy && request.duplicatesInPlace &&
      [facts.resolvedSource isEqual:facts.resolvedDestination]) {
    facts.request = [request copyWithKind:GWOperationKindDuplicate];
  }
  else {
    facts.request = request;
  }
  BOOL creates = kind == GWOperationKindNewFolder || kind == GWOperationKindNewFile;
  NSMutableArray *missing = [NSMutableArray array];
  NSMutableSet *volumes = [NSMutableSet set];
  NSMutableArray *originals = [NSMutableArray array];
  for (NSString *name in kind == GWOperationKindEmptyTrash ? @[] : request.names) {
    NSString *path = [source stringByAppendingPathComponent:name];
    struct stat st;
    if (!creates && lstat([path fileSystemRepresentation], &st) != 0) {
      [missing addObject:name];
    }
    if (kind == GWOperationKindTrash && IsMountPoint(path)) {
      [volumes addObject:path];
    }
    if (kind == GWOperationKindPutBack) {
      NSString *original = [_trash originalPathForName:name];
      if (original != nil) {
        [originals addObject:original];
      }
    }
  }
  facts.missing = missing;
  facts.volumes = volumes;
  facts.originals = originals;

  unsigned long long from = 0;
  unsigned long long to = 0;
  NSString *standard = [source stringByStandardizingPath];
  GWDeviceOfPath(standard ?: _trash.path, &from);
  NSString *target = kind == GWOperationKindTrash
                         ? _trash.path
                         : ([request.destination stringByStandardizingPath] ?: standard);
  if (!GWDeviceOfPath(target, &to)) {
    to = from;
  }
  facts.volumeKey = [NSString stringWithFormat:@"%llu:%llu", from, to];
  if (asks) {
    facts.needsAdministrator = GWPathNeedingAdministrator(facts.request, _trash);
  }
  return facts;
}

/* Whether the administrator may be asked for request (S-OPS-012). */
- (BOOL)asksAdministratorFor:(GWOperationRequest *)request
                    delegate:(id<GWOperationDelegate>)delegate
{
  return _administratorCommand != nil && !request.asAdministrator &&
         [delegate respondsToSelector:@selector(operation:authenticateForPath:reply:)];
}

- (BOOL)validateRequest:(GWOperationRequest *)request error:(NSError **)error
{
  return [self validateFacts:[self factsForRequest:request asksAdministrator:NO]
                    original:request
                       error:error];
}

- (BOOL)validateFacts:(GWRequestFacts *)facts
             original:(GWOperationRequest *)request
                error:(NSError **)error
{
  GWOperationKind kind = request.kind;
  NSString *source = request.source;
  if (kind == GWOperationKindEmptyTrash) {
    return YES;
  }
  if (source == nil || [request.names count] == 0) {
    return Refuse(error, GWOperationErrorMissingItem, source,
                  GWLocalized(@"the request names no items", @"reason, made a sentence"));
  }
  if (!facts.sourceIsFolder) {
    return Refuse(error, GWOperationErrorMissingItem, source,
                  GWLocalized(@"the folder does not exist", @"reason, made a sentence"));
  }
  if ([facts.missing count] > 0) {
    [self announceMissing:facts.missing inFolder:source];
    return Refuse(error, GWOperationErrorMissingItem,
                  [source stringByAppendingPathComponent:[facts.missing firstObject]],
                  GWLocalized(@"the item does not exist", @"reason, made a sentence"));
  }

  BOOL takesAway = kind == GWOperationKindMove || kind == GWOperationKindTrash ||
                   kind == GWOperationKindDelete || kind == GWOperationKindRename;
  /* Nobody can change a read-only volume: one refusal up front, rather than
   * a progress row and an error for every item (S-OPS-012). */
  if (takesAway && _readOnlyVolume(source)) {
    return Refuse(error, GWOperationErrorReadOnlyVolume, source,
                  GWLocalized(@"the volume is read-only", @"reason, made a sentence"));
  }
  for (NSString *name in request.names) {
    NSString *path = [source stringByAppendingPathComponent:name];
    if (takesAway && [self isProtected:path]) {
      return Refuse(error, GWOperationErrorProtectedFolder, path,
                    GWLocalized(@"the folder is protected", @"reason, made a sentence"));
    }
    /* Every client of the queue is refused, not only the window that
     * keeps the name field closed (S-CORE-079). */
    NSString *inTrash = kind == GWOperationKindRename ? [_trash renameRefusalForPath:path] : nil;
    if (inTrash != nil) {
      return Refuse(error, GWOperationErrorInTrash, path, inTrash);
    }
    /* Volumes are ejected, not trashed (S-OPS-407). */
    if ([facts.volumes containsObject:path]) {
      return Refuse(error, GWOperationErrorIsVolume, path,
                    GWLocalized(@"the item is a volume", @"reason, made a sentence"));
    }
  }

  BOOL transfers =
      kind == GWOperationKindCopy || kind == GWOperationKindMove || kind == GWOperationKindLink;
  if (transfers) {
    if (!facts.destinationIsFolder) {
      return Refuse(
          error, GWOperationErrorMissingItem, request.destination,
          GWLocalized(@"the destination folder does not exist", @"reason, made a sentence"));
    }
    NSString *from = facts.resolvedSource;
    NSString *to = facts.resolvedDestination;
    if ([from isEqual:to] && !(kind == GWOperationKindCopy && request.duplicatesInPlace) &&
        [request.targetNames count] == 0) {
      return Refuse(
          error, GWOperationErrorAlreadyInFolder, request.destination,
          GWLocalized(@"the items are already in this folder", @"reason, made a sentence"));
    }
    for (NSString *name in request.names) {
      NSString *item = [from stringByAppendingPathComponent:name];
      if ([to isEqual:item] || [to hasPrefix:[item stringByAppendingString:@"/"]]) {
        return Refuse(
            error, GWOperationErrorIntoItself, item,
            GWLocalized(@"the item cannot be put into itself", @"reason, made a sentence"));
      }
    }
  }
  if (kind == GWOperationKindAlias && request.destination != nil && !facts.destinationIsFolder) {
    return Refuse(
        error, GWOperationErrorMissingItem, request.destination,
        GWLocalized(@"the destination folder does not exist", @"reason, made a sentence"));
  }
  if ((kind == GWOperationKindCompress || kind == GWOperationKindExtract) &&
      !facts.destinationIsFolder) {
    return Refuse(
        error, GWOperationErrorMissingItem, request.destination,
        GWLocalized(@"the destination folder does not exist", @"reason, made a sentence"));
  }
  if (kind == GWOperationKindRename && !facts.destinationIsFolder) {
    return Refuse(
        error, GWOperationErrorMissingItem, request.destination,
        GWLocalized(@"the destination folder does not exist", @"reason, made a sentence"));
  }
  return YES;
}

#pragma mark Locks

- (void)assignLocks:(GWOperation *)op facts:(GWRequestFacts *)facts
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
      [exclusive addObjectsFromArray:facts.originals];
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
    case GWOperationKindCompress:
    case GWOperationKindExtract:
      /* Read while a new name appears beside them (S-OPS-701). */
      shared = items;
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
  [self assignBusyItems:op items:items facts:facts];

  op.volumeKey = facts.volumeKey;
  op.needsAdministrator = facts.needsAdministrator;
}

/* The items the user sees taking part (S-OPS-007a): those the operation
 * reads or takes away, the new ones whose names are known before it runs,
 * and the folder they go into.  A duplicate, an archive and an alias
 * beside its original find their new names only while they run. */
- (void)assignBusyItems:(GWOperation *)op items:(NSArray *)items facts:(GWRequestFacts *)facts
{
  GWOperationRequest *request = op.request;
  NSString *source = [request.source stringByStandardizingPath];
  NSString *destination = [request.destination stringByStandardizingPath];
  /* The items by their folder, as the request names them; what is busy
   * elsewhere as paths. */
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  NSArray *sourceNames = request.kind == GWOperationKindEmptyTrash ? @[] : request.names;
  if (source != nil && [sourceNames count] > 0) {
    [names setObject:sourceNames forKey:source];
  }
  NSMutableArray *busy = [NSMutableArray array];
  NSString *folder = nil;
  switch (request.kind) {
    case GWOperationKindCopy:
    case GWOperationKindMove:
    case GWOperationKindLink:
    case GWOperationKindAlias:
      if (destination != nil && ![destination isEqual:source]) {
        folder = destination;
        [names setObject:request.targetNames ?: request.names ?: @[] forKey:destination];
      }
      break;
    case GWOperationKindTrash:
      folder = [_trash.path stringByStandardizingPath];
      break;
    case GWOperationKindPutBack:
      [busy addObjectsFromArray:facts.originals];
      break;
    case GWOperationKindEmptyTrash:
      [busy addObject:[_trash.path stringByStandardizingPath]];
      break;
    case GWOperationKindRename:
      [busy
          addObject:[destination stringByAppendingPathComponent:[request.targetNames firstObject]]];
      break;
    default:
      break;
  }
  op.busyNames = names;
  op.busyItems = busy;
  op.busyFolder = folder;
}

- (void)announceBusyItems:(GWOperation *)op
{
  if (![_operations containsObject:op]) {
    return;
  }
  if (BusyOperations == nil) {
    BusyOperations = [NSMutableArray array];
  }
  [BusyOperations addObject:op];
  CountBusyOperation(op, YES);
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWOperationBusyItemsDidChangeNotification
                    object:self];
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
  BOOL asks = [self asksAdministratorFor:request delegate:delegate];
  return [self addFacts:[self factsForRequest:request asksAdministrator:asks]
               original:request
               delegate:delegate
                  error:error];
}

- (GWOperation *)addFacts:(GWRequestFacts *)facts
                 original:(GWOperationRequest *)original
                 delegate:(id<GWOperationDelegate>)delegate
                    error:(NSError **)error
{
  if (![self validateFacts:facts original:original error:error]) {
    return nil;
  }
  GWOperationRequest *request = facts.request;
  GWOperation *op = [[GWOperation alloc] initWithRequest:request
                                              identifier:_nextIdentifier++
                                                   queue:self
                                                   trash:_trash];
  op.delegate = delegate;
  op.group = _currentGroup;
  op.treatsMovesAsCrossVolume = _treatsMovesAsCrossVolume;
  [self assignLocks:op facts:facts];
  if ([self operationIsBlocked:op]) {
    Refuse(error, GWOperationErrorInUse, request.source,
           GWLocalized(@"some files are in use by another operation", @"reason, made a sentence"));
    return nil;
  }
  [_operations addObject:op];
  [self performSelector:@selector(announceBusyItems:)
             withObject:op
             afterDelay:GWOperationNoticeDelay
                inModes:GWMainModes()];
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
  NSString *blocked = op.needsAdministrator;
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
  NSMutableArray *facts = [NSMutableArray array];
  for (GWOperationRequest *request in requests) {
    BOOL asks = [self asksAdministratorFor:request delegate:delegate];
    [facts addObject:[self factsForRequest:request asksAdministrator:asks]];
  }
  return [self addRequests:requests facts:facts delegate:delegate error:error];
}

- (NSArray *)addRequests:(NSArray *)requests
                   facts:(NSArray *)facts
                delegate:(id<GWOperationDelegate>)delegate
                   error:(NSError **)error
{
  for (NSUInteger i = 0; i < [requests count]; i++) {
    if (![self validateFacts:[facts objectAtIndex:i]
                    original:[requests objectAtIndex:i]
                       error:error]) {
      return nil;
    }
  }
  NSMutableArray *ops = [NSMutableArray array];
  NSUInteger outer = _currentGroup;
  _currentGroup = _nextGroup++;
  for (NSUInteger i = 0; i < [requests count]; i++) {
    GWOperation *op = [self addFacts:[facts objectAtIndex:i]
                            original:[requests objectAtIndex:i]
                            delegate:delegate
                               error:error];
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

- (void)addRequests:(NSArray *)requests
           delegate:(id<GWOperationDelegate>)delegate
               done:(void (^)(NSArray *operations, NSError *error))done
{
  BOOL asks = [self asksAdministratorFor:[requests firstObject] delegate:delegate];
  NSMutableArray *facts = [NSMutableArray array];
  _submissions++;
  GWDetach(
      ^{
        for (GWOperationRequest *request in requests) {
          [facts addObject:[self factsForRequest:request asksAdministrator:asks]];
        }
      },
      ^{
        /* Counted only until the facts are in: what admission does next
         * (a distributed notification waits for its reply) can serve a
         * caller waiting for the queue to settle, which must then see the
         * operations, not a submission that never ends. */
        self->_submissions--;
        NSError *error = nil;
        NSArray *operations = [self addRequests:requests
                                          facts:facts
                                       delegate:delegate
                                          error:&error];
        done(operations, error);
      });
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
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(announceBusyItems:)
                                             object:operation];
  if ([BusyOperations containsObject:operation]) {
    [BusyOperations removeObjectIdenticalTo:operation];
    CountBusyOperation(operation, NO);
    [[NSNotificationCenter defaultCenter]
        postNotificationName:GWOperationBusyItemsDidChangeNotification
                      object:self];
  }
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
    [self assignLocks:probe facts:[self factsForRequest:request asksAdministrator:NO]];
    if ([self operationIsBlocked:probe]) {
      return Refuse(
          error, GWOperationErrorInUse, request.source,
          GWLocalized(@"some files are in use by another operation", @"reason, made a sentence"));
    }
  }
  return YES;
}

- (NSArray *)undoWithDelegate:(id<GWOperationDelegate>)delegate error:(NSError **)error
{
  GWUndoRecord *record = _undoStack.undoRecord;
  if (record == nil) {
    Refuse(error, GWOperationErrorNothingToUndo, nil,
           GWLocalized(@"there is nothing to undo", @"reason, made a sentence"));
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
    Refuse(error, GWOperationErrorNothingToUndo, nil,
           GWLocalized(@"there is nothing to redo", @"reason, made a sentence"));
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
