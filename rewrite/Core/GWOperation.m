/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOperation.h"
#import "GWAdministrator.h"
#import "GWAlias.h"
#import "GWClassicFile.h"
#import "GWDestination.h"
#import "GWExtendedAttributes.h"
#import "GWFileCopier.h"
#import "GWItem.h"
#import "GWItemInfo.h"
#import "GWLocalization.h"
#import "GWOperationPrivate.h"
#import "GWThumbnailStore.h"
#import "GWTrash.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#if defined(__linux__)
#define GW_MTIME_SEC(st) ((st).st_mtim.tv_sec)
#define GW_MTIME_NSEC(st) ((st).st_mtim.tv_nsec)
#else
#define GW_MTIME_SEC(st) ((st).st_mtimespec.tv_sec)
#define GW_MTIME_NSEC(st) ((st).st_mtimespec.tv_nsec)
#endif

NSString *const GWOperationErrorDomain = @"GWOperationErrorDomain";
NSString *const GWOperationErrorPathKey = @"GWOperationErrorPath";

NSString *const GWOperationTotalBytesKey = @"TotalBytes";
NSString *const GWOperationBytesCompleteKey = @"BytesComplete";
NSString *const GWOperationBytesRemainingKey = @"BytesRemaining";
NSString *const GWOperationTotalObjectsKey = @"TotalObjects";
NSString *const GWOperationObjectsCompleteKey = @"ObjectsComplete";
NSString *const GWOperationObjectsRemainingKey = @"ObjectsRemaining";
NSString *const GWOperationTotalUserVisibleObjectsKey = @"TotalUserVisibleObjects";
NSString *const GWOperationUserVisibleObjectsCompleteKey = @"UserVisibleObjectsComplete";
NSString *const GWOperationUserVisibleObjectsRemainingKey = @"UserVisibleObjectsRemaining";
NSString *const GWOperationThroughputKey = @"Throughput";
NSString *const GWOperationProgressKey = @"Progress";

NSString *const GWFileSystemWillChangeNotification = @"GWFileSystemWillChangeNotification";
NSString *const GWFileSystemDidChangeNotification = @"GWFileSystemDidChangeNotification";
NSString *const GWFileSystemOperationKey = @"operation";
NSString *const GWFileSystemSourceKey = @"source";
NSString *const GWFileSystemDestinationKey = @"destination";
NSString *const GWFileSystemFilesKey = @"files";
NSString *const GWFileSystemOrigFilesKey = @"origfiles";

NSString *const GWOperationDidFinishNotification = @"GWOperationDidFinishNotification";

/* What one item counts beside its bytes in the progress fraction
 * (S-OPS-206): a small file still takes a create, a write and a close. */
static const double GWBytesPerObject = 16384.0;
/* Progress reports wait for the main thread, so they are spaced
 * (S-OPS-208). */
static const double GWReportInterval = 0.1;
/* The throughput is sampled over at least this long, so a burst into the
 * page cache does not count, and smoothed (S-OPS-207). */
static const double GWRateSampleInterval = 0.5;
static const double GWRateNewestWeight = 0.3;

/* The modes a hand-over to the main thread is served in: the common ones,
 * a modal panel's and a waiting connection's, so the end of an operation is
 * never held back by what the main thread is waiting for (S-OPS-801). */
NSArray *GWMainModes(void)
{
  static NSArray *modes;
  if (modes == nil) {
    modes = @[
      NSDefaultRunLoopMode, NSRunLoopCommonModes, NSConnectionReplyMode, @"NSModalPanelRunLoopMode",
      @"NSEventTrackingRunLoopMode"
    ];
  }
  return modes;
}

NSString *GWOperationNameForKind(GWOperationKind kind)
{
  switch (kind) {
    case GWOperationKindCopy:
      return @"copy";
    case GWOperationKindMove:
    case GWOperationKindPutBack:
      return @"move";
    case GWOperationKindLink:
    case GWOperationKindAlias:
      /* No public name for an alias exists; it is a link of its own kind. */
      return @"link";
    case GWOperationKindDuplicate:
      return @"duplicate";
    case GWOperationKindTrash:
      return @"recycle";
    case GWOperationKindDelete:
    case GWOperationKindEmptyTrash:
      return @"destroy";
    case GWOperationKindRename:
      return @"rename";
    case GWOperationKindNewFolder:
    case GWOperationKindNewFile:
    case GWOperationKindCompress:
    case GWOperationKindExtract:
      /* Their only change is the new archive or folder. */
      return @"create";
  }
  return @"unknown";
}

NSString *GWCopyName(NSString *name, BOOL (^isTaken)(NSString *candidate))
{
  return GWNumberedName(
      name, GWLocalized(@" copy", @"suffix of the name of a copy, as in a copy.txt"),
      GWLocalized(@" copy %lu", @"suffix of the name of a further copy, as in a copy 2.txt"),
      isTaken);
}

NSString *GWNumberedName(NSString *name, NSString *suffix, NSString *numberedSuffix,
                         BOOL (^isTaken)(NSString *candidate))
{
  NSString *base = name;
  NSString *extension = @"";
  NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
  /* A leading dot starts a hidden name, not an extension. */
  if (dot.location != NSNotFound && dot.location > 0 && dot.location + 1 < [name length]) {
    base = [name substringToIndex:dot.location];
    extension = [name substringFromIndex:dot.location];
  }
  for (NSUInteger n = 1;; n++) {
    NSString *candidate = [NSString
        stringWithFormat:@"%@%@%@", base,
                         n == 1 ? suffix
                                : [NSString stringWithFormat:numberedSuffix, (unsigned long)n],
                         extension];
    if (isTaken == nil || !isTaken(candidate)) {
      return candidate;
    }
  }
}

NSString *GWErrorSentence(NSString *reason)
{
  NSString *text = [reason stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  while ([text hasSuffix:@"!"]) {
    text = [text substringToIndex:[text length] - 1];
  }
  if ([text length] == 0) {
    return text;
  }
  text = [[[text substringToIndex:1] uppercaseString]
      stringByAppendingString:[text substringFromIndex:1]];
  if (![text hasSuffix:@"."]) {
    text = [text stringByAppendingString:@"."];
  }
  return text;
}

static NSError *OperationError(GWOperationErrorCode code, NSString *path, NSString *reason)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  if (path != nil) {
    [info setObject:path forKey:GWOperationErrorPathKey];
    [info setObject:path forKey:NSFilePathErrorKey];
  }
  if (reason != nil) {
    [info setObject:reason forKey:NSLocalizedDescriptionKey];
  }
  return [NSError errorWithDomain:GWOperationErrorDomain code:code userInfo:info];
}

static BOOL PathExists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

static GWItemIdentity *IdentityOf(NSString *path)
{
  struct stat st;
  if (path == nil || lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  return [GWItemIdentity identityWithDevice:(unsigned long long)st.st_dev
                                      inode:(unsigned long long)st.st_ino];
}

static NSArray *DirectoryNames(NSString *path)
{
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL];
  return [names sortedArrayUsingSelector:@selector(compare:)];
}

/* What a copy found beside the items of a folder when it first looked
 * there: the "._" sidecars and whether the folder has classic helper
 * folders.  A folder of ten thousand plain files then costs one listing,
 * not half a dozen questions about files that are not there for each
 * item.  The facts are those of one operation and of the folder as that
 * operation met it, as its list of items is; what the operation itself
 * adds there, it notes. */
@interface GWFolderFacts : NSObject {
@public
  NSMutableSet *_sidecars; /* the names that start with "._" */
  BOOL _helpers;           /* a classic helper folder is there */
}
@end

@implementation GWFolderFacts
@end

static GWFolderFacts *ReadFolderFacts(NSString *folder)
{
  DIR *directory = opendir([folder fileSystemRepresentation]);
  if (directory == NULL) {
    return nil;
  }
  GWFolderFacts *facts = [[GWFolderFacts alloc] init];
  facts->_sidecars = [NSMutableSet set];
  struct dirent *entry;
  while ((entry = readdir(directory)) != NULL) {
    const char *raw = entry->d_name;
    if (raw[0] != '.') {
      continue;
    }
    if (raw[1] == '_') {
      NSString *name = [[NSString alloc] initWithBytes:raw
                                                length:strlen(raw)
                                              encoding:NSUTF8StringEncoding];
      if (name == nil) {
        /* A name that cannot be compared: nothing is known of this folder. */
        closedir(directory);
        return nil;
      }
      [facts->_sidecars addObject:name];
    }
    else if (strcmp(raw, ".finf") == 0 || strcmp(raw, ".rsrc") == 0) {
      facts->_helpers = YES;
    }
  }
  closedir(directory);
  return facts;
}

static NSUInteger CompanionProbes;

/* Whether path is folder, a slash and one name: told without making the
 * strings the path methods make, which a copy would do for every item. */
static BOOL IsEntryOf(NSString *path, NSString *folder)
{
  enum { Longest = 300 };
  unichar tail[Longest];
  NSUInteger f = [folder length], p = [path length];
  if (f <= 1 || p <= f + 1 || p - f > Longest || ![path hasPrefix:folder]) {
    return NO;
  }
  [path getCharacters:tail range:NSMakeRange(f, p - f)];
  if (tail[0] != '/') {
    return NO;
  }
  for (NSUInteger i = 1; i < p - f; i++) {
    if (tail[i] == '/') {
      return NO;
    }
  }
  return YES;
}

/* folder, a slash and name, for a folder and a name that need no
 * tidying: what the path method makes, at a fraction of its cost. */
static NSString *EntryPath(NSString *folder, NSString *name)
{
  NSUInteger f = [folder length], n = [name length];
  if (f <= 1 || n == 0 || [folder characterAtIndex:f - 1] == '/' ||
      [name characterAtIndex:0] == '/' || [name characterAtIndex:n - 1] == '/') {
    return [folder stringByAppendingPathComponent:name];
  }
  return [[folder stringByAppendingString:@"/"] stringByAppendingString:name];
}

/* Helpers in a merged folder that belong to no item go along, unless the
 * destination has one of that name; then the emptied helper folders go. */
static void MoveOrphanedHelpers(NSString *source, NSString *destination)
{
  for (NSString *kind in GWClassicHelperNames()) {
    NSString *folder = [source stringByAppendingPathComponent:kind];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder
                                                                               error:NULL]) {
      NSString *from = [source stringByAppendingPathComponent:name];
      NSString *to = [destination stringByAppendingPathComponent:name];
      struct stat st;
      if (lstat([from fileSystemRepresentation], &st) != 0 &&
          lstat([GWClassicHelperPath(to, kind) fileSystemRepresentation], &st) != 0) {
        (void)GWCarryClassicHelpers(from, to, YES);
      }
    }
    rmdir([folder fileSystemRepresentation]);
  }
}

/* A "._name" entry whose item is beside it travels with that item. */
static BOOL IsCompanionSidecar(NSString *name, NSArray *siblings)
{
  return [name hasPrefix:@"._"] && [siblings containsObject:[name substringFromIndex:2]];
}

#pragma mark - Request

@implementation GWOperationRequest

+ (instancetype)requestWithKind:(GWOperationKind)kind
                         source:(NSString *)source
                    destination:(NSString *)destination
                          names:(NSArray *)names
{
  GWOperationRequest *request = [[self alloc] init];
  request->_kind = kind;
  request->_source = [source copy];
  request->_destination = [destination copy];
  request->_names = [names copy];
  return request;
}

+ (instancetype)renameRequestFrom:(NSString *)oldPath to:(NSString *)newPath
{
  GWOperationRequest *request = [self requestWithKind:GWOperationKindRename
                                               source:[oldPath stringByDeletingLastPathComponent]
                                          destination:[newPath stringByDeletingLastPathComponent]
                                                names:@[ [oldPath lastPathComponent] ]];
  request.targetNames = @[ [newPath lastPathComponent] ];
  return request;
}

+ (instancetype)requestToCreate:(GWOperationKind)kind
                       inFolder:(NSString *)folder
                           name:(NSString *)name
{
  return [self requestWithKind:kind source:folder destination:folder names:@[ name ]];
}

+ (instancetype)requestWithWorkspaceOperation:(NSString *)operation
                                       source:(NSString *)source
                                  destination:(NSString *)destination
                                        files:(NSArray *)files
{
  NSDictionary *kinds = @{
    @"move" : @(GWOperationKindMove),
    @"copy" : @(GWOperationKindCopy),
    @"link" : @(GWOperationKindLink),
    @"destroy" : @(GWOperationKindDelete),
    @"duplicate" : @(GWOperationKindDuplicate),
    @"recycle" : @(GWOperationKindTrash)
  };
  NSNumber *kind = [kinds objectForKey:operation];
  if (kind == nil) {
    return nil;
  }
  GWOperationKind k = (GWOperationKind)[kind integerValue];
  /* The documented call gives the folder as both for delete and duplicate. */
  if (k == GWOperationKindDelete || k == GWOperationKindDuplicate || k == GWOperationKindTrash) {
    destination = k == GWOperationKindDuplicate ? source : nil;
  }
  return [self requestWithKind:k source:source destination:destination names:files];
}

- (id)copyWithZone:(NSZone *)zone
{
  return [self copyWithKind:_kind];
}

- (instancetype)copyWithKind:(GWOperationKind)kind
{
  GWOperationRequest *copy = [GWOperationRequest requestWithKind:kind
                                                          source:_source
                                                     destination:_destination
                                                           names:_names];
  copy.targetNames = _targetNames;
  copy.confirmed = _confirmed;
  copy.options = _options;
  copy.undoRole = _undoRole;
  copy.duplicatesInPlace = _duplicatesInPlace;
  copy.asAdministrator = _asAdministrator;
  return copy;
}

@end

#pragma mark - Conflict and item

@implementation GWOperationConflict

- (instancetype)initWithType:(GWConflictType)type
                      source:(NSString *)source
                 destination:(NSString *)destination
                  allowMerge:(BOOL)merge
                      isCopy:(BOOL)isCopy
{
  self = [super init];
  if (self != nil) {
    _type = type;
    _sourcePath = [source copy];
    _destinationPath = [destination copy];
    _isCopy = isCopy;
    /* Replace deletes what is there: never the default, never beside it
     * (S-OPS-101). */
    if (merge) {
      _choices = @[
        @(GWConflictChoiceMerge), @(GWConflictChoiceKeepBoth), @(GWConflictChoiceSkip),
        @(GWConflictChoiceReplace), @(GWConflictChoiceStop)
      ];
    }
    else {
      _choices = @[
        @(GWConflictChoiceKeepBoth), @(GWConflictChoiceSkip), @(GWConflictChoiceReplace),
        @(GWConflictChoiceStop)
      ];
    }
    _defaultChoice = (GWConflictChoice)[[_choices firstObject] integerValue];
  }
  return self;
}

@end

@implementation GWOperationItem

- (instancetype)initWithFrom:(NSString *)from to:(NSString *)to identity:(GWItemIdentity *)identity
{
  self = [super init];
  if (self != nil) {
    _fromPath = [from copy];
    _toPath = [to copy];
    _identity = identity;
  }
  return self;
}

@end

#pragma mark - Operation

/* The outcome of one step: done, failed but go on, or end the operation. */
typedef NS_ENUM(NSInteger, GWStep) { GWStepDone = 0, GWStepFailed, GWStepStop };

/* (T-036) The run as the administrator hears the other side through the
 * worker thread (S-OPS-012). */
@interface GWOperation () <GWAdministratorRelay>
@end

@implementation GWOperation {
  __weak GWOperationQueue *_queue;
  GWTrash *_trash;

  /* Guards the counters, the lists and the answer of a question. */
  NSCondition *_condition;
  GWOperationState _state;
  GWOperationStage _stage;
  BOOL _stopFlag;
  BOOL _ended;
  NSString *_currentPath;
  NSError *_error;

  unsigned long long _totalBytes;
  unsigned long long _doneBytes;
  unsigned long long _totalObjects;
  unsigned long long _doneObjects;
  unsigned long long _totalVisible;
  unsigned long long _doneVisible;
  double _throughput;
  double _sampleTime;
  unsigned long long _sampleBytes;
  double _progress;

  NSMutableArray *_completed;
  NSMutableArray *_skipped;
  NSMutableArray *_removedFolders;
  NSMutableDictionary *_removedModes;
  NSMutableDictionary *_origins; /* trash name -> original path */

  /* Answers held for the rest of the operation (S-OPS-104, S-OPS-109). */
  NSMutableDictionary *_applyToAll; /* NSNumber type -> NSNumber choice */
  BOOL _skipAllErrors;
  BOOL _dataMoves;

  /* The question being asked. */
  BOOL _answered;
  NSInteger _answer;
  BOOL _answerApplyToAll;

  /* Removable and network destinations (S-OPS-307, S-OPS-309). */
  GWWriteThrough *_writeThrough;
  BOOL _defersRemoval;
  /* What the status line says instead of the byte count (S-OPS-210);
   * _flushing while the flush to the device cannot be cut short. */
  NSString *_note;
  BOOL _flushing;
  NSMutableArray *_takenAway; /* old paths of items moved or deleted */
  NSString *_resolvedSource;
  NSMutableArray *_snapshots; /* sources copied, in the order copied */
  /* Sidecars written from attributes (S-OPS-302); a source sidecar copied
   * later must not replace one, which already holds it. */
  NSMutableSet *_writtenSidecars;
  /* "device:inode" of each source with more than one name, to the path of
   * its first copy: its other names become links to that (S-OPS-315). */
  NSMutableDictionary *_linkedCopies;
  NSString *_sidecarFolder;
  BOOL _sidecarFolderAnswer;
  /* The facts of the folders a copy read from and wrote to last. */
  NSMutableDictionary *_folderFacts;
  GWFolderFacts *_factsFrom, *_factsTo;
  NSString *_factsFromFolder, *_factsToFolder;
  /* What -transfer: just read of the source it hands on, so the copy does
   * not ask again. */
  struct stat _handedStat;
  NSString *_handedSource;
  /* What the copy of the file made last learned of it and of its source
   * (S-OPS-321): the two are not asked again by path. */
  GWCopyFacts _copiedFacts;
  NSString *_copiedSource;
  NSString *_copiedDestination;
  /* Destination folder to {name: comment} of copied items, written into
   * the folder's store once its items are all there (S-OPS-320). */
  NSMutableDictionary *_commentRecords;

  /* (T-036) What the administrator question names. */
  NSString *_blockedPath;

  double _lastReport;
  BOOL _reportPending;
  NSUInteger _postedItems;
  double _lastNotice;
}

- (instancetype)initWithRequest:(GWOperationRequest *)request
                     identifier:(NSUInteger)identifier
                          queue:(GWOperationQueue *)queue
                          trash:(GWTrash *)trash
{
  self = [super init];
  if (self != nil) {
    _request = [request copy];
    _kind = request.kind;
    _identifier = identifier;
    _queue = queue;
    _trash = trash;
    _condition = [[NSCondition alloc] init];
    _completed = [NSMutableArray array];
    _takenAway = [NSMutableArray array];
    _skipped = [NSMutableArray array];
    _removedFolders = [NSMutableArray array];
    _removedModes = [NSMutableDictionary dictionary];
    _origins = [NSMutableDictionary dictionary];
    _applyToAll = [NSMutableDictionary dictionary];
    _lastReport = -1;
  }
  return self;
}

#pragma mark Thread-safe accessors

- (GWOperationState)state
{
  [_condition lock];
  GWOperationState state = _state;
  [_condition unlock];
  return state;
}

- (void)setState:(GWOperationState)state
{
  [_condition lock];
  _state = state;
  [_condition unlock];
}

- (GWOperationStage)stage
{
  [_condition lock];
  GWOperationStage stage = _stage;
  [_condition unlock];
  return stage;
}

- (void)setStage:(GWOperationStage)stage
{
  [_condition lock];
  _stage = stage;
  [_condition unlock];
}

- (BOOL)isStopped
{
  [_condition lock];
  BOOL stopped = _stopFlag;
  [_condition unlock];
  return stopped;
}

- (NSString *)statusNote
{
  [_condition lock];
  NSString *note = _note;
  [_condition unlock];
  return note;
}

- (void)setNote:(NSString *)note flushing:(BOOL)flushing
{
  [_condition lock];
  _note = [note copy];
  _flushing = flushing;
  [_condition unlock];
  [self noteProgress];
}

- (BOOL)needsConfirmation
{
  return [GWOperationQueue kindNeedsConfirmation:_kind defaults:_queue.defaults] &&
         !_request.confirmed && _request.undoRole == GWUndoRoleNone;
}

- (NSString *)currentPath
{
  [_condition lock];
  NSString *path = _currentPath;
  [_condition unlock];
  return path;
}

- (void)setCurrentPath:(NSString *)path
{
  [_condition lock];
  _currentPath = [path copy];
  [_condition unlock];
}

- (NSError *)error
{
  [_condition lock];
  NSError *error = _error;
  [_condition unlock];
  return error;
}

- (NSArray *)completedItems
{
  [_condition lock];
  NSArray *items = [_completed copy];
  [_condition unlock];
  return items;
}

- (NSArray *)skippedPaths
{
  [_condition lock];
  NSArray *paths = [_skipped copy];
  [_condition unlock];
  return paths;
}

- (NSArray *)removedSourceFolders
{
  [_condition lock];
  NSArray *folders = [_removedFolders copy];
  [_condition unlock];
  return folders;
}

- (NSDictionary *)removedSourceFolderModes
{
  [_condition lock];
  NSDictionary *modes = [_removedModes copy];
  [_condition unlock];
  return modes;
}

- (NSDictionary *)status
{
  [_condition lock];
  unsigned long long bytesLeft = _totalBytes > _doneBytes ? _totalBytes - _doneBytes : 0;
  unsigned long long objectsLeft = _totalObjects > _doneObjects ? _totalObjects - _doneObjects : 0;
  unsigned long long visibleLeft = _totalVisible > _doneVisible ? _totalVisible - _doneVisible : 0;
  NSDictionary *status = @{
    GWOperationTotalBytesKey : @(_totalBytes),
    GWOperationBytesCompleteKey : @(MIN(_doneBytes, _totalBytes)),
    GWOperationBytesRemainingKey : @(bytesLeft),
    GWOperationTotalObjectsKey : @(_totalObjects),
    GWOperationObjectsCompleteKey : @(MIN(_doneObjects, _totalObjects)),
    GWOperationObjectsRemainingKey : @(objectsLeft),
    GWOperationTotalUserVisibleObjectsKey : @(_totalVisible),
    GWOperationUserVisibleObjectsCompleteKey : @(MIN(_doneVisible, _totalVisible)),
    GWOperationUserVisibleObjectsRemainingKey : @(visibleLeft),
    GWOperationThroughputKey : @(_throughput),
    GWOperationProgressKey : @(_progress)
  };
  [_condition unlock];
  return status;
}

/* Called with the lock held.  The bar never moves back (S-OPS-208). */
- (void)updateProgressLocked
{
  double fraction = 0;
  if (_totalBytes > 0) {
    double total = (double)_totalBytes + GWBytesPerObject * (double)_totalObjects;
    double done = (double)MIN(_doneBytes, _totalBytes) +
                  GWBytesPerObject * (double)MIN(_doneObjects, _totalObjects);
    fraction = done / total;
  }
  else if (_totalObjects > 0) {
    fraction = (double)MIN(_doneObjects, _totalObjects) / (double)_totalObjects;
  }
  if (fraction > 1) {
    fraction = 1;
  }
  if (fraction > _progress) {
    _progress = fraction;
  }
}

- (void)addBytes:(unsigned long long)bytes
{
  double now = GWMonotonicNow();
  [_condition lock];
  _doneBytes += bytes;
  if (_sampleTime == 0) {
    _sampleTime = now;
    _sampleBytes = _doneBytes - bytes;
  }
  else if (now - _sampleTime >= GWRateSampleInterval) {
    double rate = (double)(_doneBytes - _sampleBytes) / (now - _sampleTime);
    _throughput = _throughput == 0
                      ? rate
                      : GWRateNewestWeight * rate + (1 - GWRateNewestWeight) * _throughput;
    _sampleTime = now;
    _sampleBytes = _doneBytes;
  }
  [self updateProgressLocked];
  [_condition unlock];
  [self noteProgress];
}

- (void)addObjects:(unsigned long long)objects visible:(unsigned long long)visible
{
  [_condition lock];
  _doneObjects += objects;
  _doneVisible += visible;
  [self updateProgressLocked];
  [_condition unlock];
  [self noteProgress];
}

- (void)recordFrom:(NSString *)from to:(NSString *)to
{
  [self recordFrom:from to:to identity:IdentityOf(to)];
}

- (void)recordFrom:(NSString *)from to:(NSString *)to identity:(GWItemIdentity *)identity
{
  GWOperationItem *item = [[GWOperationItem alloc] initWithFrom:from to:to identity:identity];
  [_condition lock];
  [_completed addObject:item];
  [_condition unlock];
  /* A path the operation took away loses its thumbnail entries at the end,
   * in one pass over the store; a copy keeps them (S-LOOK-408). */
  if (from != nil && (to == nil || [self isMoveKind] || _kind == GWOperationKindRename)) {
    [_takenAway addObject:from];
  }
}

- (void)setTotalObjects:(unsigned long long)objects bytes:(unsigned long long)bytes
{
  [_condition lock];
  _totalObjects = objects;
  _totalVisible = objects;
  _totalBytes = bytes;
  [self updateProgressLocked];
  [_condition unlock];
  [self noteProgress];
}

- (void)setFinalError:(NSError *)error
{
  [_condition lock];
  _error = error;
  [_condition unlock];
}

- (void)recordSkipped:(NSString *)path
{
  [_condition lock];
  [_skipped addObject:path];
  [_condition unlock];
}

#pragma mark Counting

/* Counts the entries below and including path, and the bytes of its regular
 * files.  Stops at once when Stop is pressed (S-OPS-206). */
- (void)countPath:(NSString *)path
          objects:(unsigned long long *)objects
          visible:(unsigned long long *)visible
            bytes:(unsigned long long *)bytes
{
  if (self.isStopped) {
    return;
  }
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return;
  }
  *objects += 1;
  if (![[path lastPathComponent] hasPrefix:@"."]) {
    *visible += 1;
  }
  if (S_ISREG(st.st_mode)) {
    *bytes += (unsigned long long)st.st_size;
  }
  else if (S_ISDIR(st.st_mode)) {
    for (NSString *name in DirectoryNames(path)) {
      [self countPath:[path stringByAppendingPathComponent:name]
              objects:objects
              visible:visible
                bytes:bytes];
    }
  }
}

- (void)countDoneAtPath:(NSString *)path
{
  unsigned long long objects = 0;
  unsigned long long visible = 0;
  unsigned long long bytes = 0;
  [self countPath:path objects:&objects visible:&visible bytes:&bytes];
  [self addObjects:objects visible:visible];
  if (_dataMoves) {
    [self addBytes:bytes];
  }
}

- (BOOL)movesAcrossVolumesFrom:(NSString *)source toFolder:(NSString *)folder
{
  if (_treatsMovesAsCrossVolume) {
    return YES;
  }
  unsigned long long a = 0;
  unsigned long long b = 0;
  if (!GWDeviceOfPath(source, &a) || !GWDeviceOfPath(folder, &b)) {
    return NO;
  }
  return a != b;
}

- (NSArray *)sourcePaths
{
  NSMutableArray *paths = [NSMutableArray array];
  NSArray *names = _kind == GWOperationKindEmptyTrash ? [_trash visibleNames] : _request.names;
  NSString *folder = _kind == GWOperationKindEmptyTrash ? _trash.path : _request.source;
  for (NSString *name in names) {
    [paths addObject:EntryPath(folder, name)];
  }
  return paths;
}

- (void)preflight
{
  switch (_kind) {
    case GWOperationKindCopy:
    case GWOperationKindDuplicate:
    case GWOperationKindCompress:
      _dataMoves = YES;
      break;
    case GWOperationKindExtract:
      /* The archive's listing gives the totals, once it is read. */
      return;
    case GWOperationKindMove:
      _dataMoves = [self movesAcrossVolumesFrom:_request.source toFolder:_request.destination];
      break;
    case GWOperationKindTrash:
      _dataMoves = [self movesAcrossVolumesFrom:_request.source toFolder:_trash.path];
      break;
    default:
      _dataMoves = NO;
  }
  if (_request.options & GWOperationOptionSkipPreflight) {
    return;
  }
  unsigned long long objects = 0;
  unsigned long long visible = 0;
  unsigned long long bytes = 0;
  if (_kind == GWOperationKindNewFolder || _kind == GWOperationKindNewFile) {
    objects = visible = 1;
  }
  else if (_kind == GWOperationKindAlias) {
    /* One small record per item, whatever a folder holds (S-OPS-311). */
    objects = visible = [_request.names count];
  }
  else {
    for (NSString *path in [self sourcePaths]) {
      [self countPath:path objects:&objects visible:&visible bytes:&bytes];
    }
  }
  [_condition lock];
  _totalObjects = objects;
  _totalVisible = visible;
  _totalBytes = _dataMoves ? bytes : 0;
  [_condition unlock];
}

#pragma mark Main-thread hand-over

- (void)noteProgress
{
  double now = GWMonotonicNow();
  [_condition lock];
  BOOL due = !_reportPending && (_lastReport < 0 || now - _lastReport >= GWReportInterval);
  if (due) {
    _reportPending = YES;
    _lastReport = now;
  }
  [_condition unlock];
  if (due) {
    [self performSelectorOnMainThread:@selector(deliverProgress)
                           withObject:nil
                        waitUntilDone:NO
                                modes:GWMainModes()];
  }
}

- (void)deliverProgress
{
  [_condition lock];
  _reportPending = NO;
  BOOL ended = _ended;
  [_condition unlock];
  if (ended) {
    return;
  }
  id<GWOperationDelegate> delegate = self.delegate;
  if ([delegate respondsToSelector:@selector(operationDidUpdateProgress:)]) {
    [delegate operationDidUpdateProgress:self];
  }
  /* Views learn of results as they come, not only at the end (S-OPS-601),
   * but at most once a second. */
  double now = GWMonotonicNow();
  if (now - _lastNotice >= 1.0) {
    [self postDidChangeForNewItems];
  }
}

/* Waits for the answer of a question put to the main thread.  Stop answers
 * it (S-OPS-108).  Returns NO when stopped. */
- (BOOL)waitForAnswer
{
  [_condition lock];
  while (!_answered && !_stopFlag) {
    [_condition wait];
  }
  BOOL answered = _answered && !_stopFlag;
  _state = GWOperationStateRunning;
  [_condition unlock];
  return answered;
}

- (void)beginQuestion
{
  /* The user may pull the device while the question is up (S-OPS-310). */
  [_writeThrough flushAll];
  [_condition lock];
  _answered = NO;
  _state = GWOperationStateWaiting;
  [_condition unlock];
}

- (void)answer:(NSInteger)answer applyToAll:(BOOL)all
{
  [_condition lock];
  if (!_answered) {
    _answered = YES;
    _answer = answer;
    _answerApplyToAll = all;
    [_condition broadcast];
  }
  [_condition unlock];
}

- (void)askConflictOnMain:(GWOperationConflict *)conflict
{
  id<GWOperationDelegate> delegate = self.delegate;
  if (![delegate respondsToSelector:@selector(operation:resolveConflict:reply:)]) {
    /* Headless: a conflict stops the operation (S-OPS-907). */
    [self answer:GWConflictChoiceStop applyToAll:NO];
    return;
  }
  __weak GWOperation *weakSelf = self;
  [delegate operation:self
      resolveConflict:conflict
                reply:^(GWConflictChoice choice, BOOL all) {
                  [weakSelf answer:choice applyToAll:all];
                }];
}

- (void)askErrorOnMain:(NSError *)error
{
  id<GWOperationDelegate> delegate = self.delegate;
  if (![delegate respondsToSelector:@selector(operation:handleError:reply:)]) {
    /* Headless: errors are skipped (S-OPS-907). */
    [self answer:GWErrorChoiceSkip applyToAll:NO];
    return;
  }
  __weak GWOperation *weakSelf = self;
  [delegate operation:self
          handleError:error
                reply:^(GWErrorChoice choice) {
                  [weakSelf answer:choice applyToAll:NO];
                }];
}

#pragma mark Questions from the worker

- (GWConflictChoice)resolveConflictFrom:(NSString *)source
                                     to:(NSString *)destination
                              sourceDir:(BOOL)sourceDir
                         destinationDir:(BOOL)destinationDir
{
  GWConflictType type = GWConflictTypeMixed;
  if (sourceDir && destinationDir) {
    type = GWConflictTypeFolders;
  }
  else if (!sourceDir && !destinationDir) {
    type = GWConflictTypeFiles;
  }
  NSNumber *held = [_applyToAll objectForKey:@(type)];
  if (held != nil) {
    return (GWConflictChoice)[held integerValue];
  }
  /* The documented overwrite flag replaces files only, never folders
   * (S-OPS-906). */
  if ((_request.options & GWOperationOptionOverwrite) && type == GWConflictTypeFiles) {
    return GWConflictChoiceReplace;
  }
  BOOL merge = type == GWConflictTypeFolders &&
               (_kind == GWOperationKindCopy || _kind == GWOperationKindMove);
  GWOperationConflict *conflict =
      [[GWOperationConflict alloc] initWithType:type
                                         source:source
                                    destination:destination
                                     allowMerge:merge
                                         isCopy:_kind != GWOperationKindMove];
  [self beginQuestion];
  [self performSelectorOnMainThread:@selector(askConflictOnMain:)
                         withObject:conflict
                      waitUntilDone:NO
                              modes:GWMainModes()];
  if (![self waitForAnswer]) {
    return GWConflictChoiceStop;
  }
  [_condition lock];
  NSInteger answer = _answer;
  BOOL all = _answerApplyToAll;
  [_condition unlock];
  /* An answer that was not offered ends the operation (S-OPS-108). */
  if (![conflict.choices containsObject:@(answer)]) {
    return GWConflictChoiceStop;
  }
  if (all) {
    [_applyToAll setObject:@(answer) forKey:@(type)];
  }
  return (GWConflictChoice)answer;
}

/* An error with one item (S-OPS-109).  Returns the step to take. */
- (GWStep)itemError:(NSError *)error path:(NSString *)path
{
  [self recordSkipped:path];
  NSMutableDictionary *info = [[error userInfo] mutableCopy] ?: [NSMutableDictionary dictionary];
  [info setObject:path forKey:GWOperationErrorPathKey];
  NSString *reason = [error localizedDescription];
  if (reason != nil) {
    [info setObject:GWErrorSentence(reason) forKey:NSLocalizedFailureReasonErrorKey];
  }
  NSError *full = [NSError errorWithDomain:[error domain] code:[error code] userInfo:info];
  if (_skipAllErrors) {
    return GWStepFailed;
  }
  BOOL permission = [[error domain] isEqual:NSPOSIXErrorDomain] &&
                    ([error code] == EACCES || [error code] == EPERM);
  if (permission && (_request.options & GWOperationOptionSkipPermissionErrors)) {
    return GWStepFailed;
  }
  return [self askError:full];
}

/* Puts error to the delegate and waits for the answer. */
- (GWStep)askError:(NSError *)full
{
  [self beginQuestion];
  [self performSelectorOnMainThread:@selector(askErrorOnMain:)
                         withObject:full
                      waitUntilDone:NO
                              modes:GWMainModes()];
  if (![self waitForAnswer]) {
    return GWStepStop;
  }
  [_condition lock];
  NSInteger answer = _answer;
  [_condition unlock];
  switch (answer) {
    case GWErrorChoiceSkip:
      return GWStepFailed;
    case GWErrorChoiceSkipAll:
      _skipAllErrors = YES;
      return GWStepFailed;
    default:
      [self stopFromWorker];
      return GWStepStop;
  }
}

- (GWStep)posixError:(int)code path:(NSString *)path
{
  return [self itemError:GWPOSIXError(code, path) path:path];
}

- (void)stopFromWorker
{
  [_condition lock];
  _stopFlag = YES;
  [_condition broadcast];
  [_condition unlock];
}

#pragma mark Primitives

/* Copies the tree at source to destination, which does not exist.
 * complete is cleared when anything inside was lost (S-OPS-110). */
- (GWStep)copyTree:(NSString *)source to:(NSString *)destination complete:(BOOL *)complete
{
  if (self.isStopped) {
    *complete = NO;
    return GWStepStop;
  }
  self.currentPath = source;
  const char *src = [source fileSystemRepresentation];
  const char *dst = [destination fileSystemRepresentation];
  struct stat st;
  if (source == _handedSource) {
    st = _handedStat;
    _handedSource = nil;
  }
  else if (lstat(src, &st) != 0) {
    *complete = NO;
    return [self posixError:errno path:source];
  }
  BOOL visible = ![[source lastPathComponent] hasPrefix:@"."];
  GWStep step = GWStepDone;
  if (S_ISDIR(st.st_mode)) {
    /* Private until filled, then given the source's permissions. */
    if (mkdir(dst, 0700) != 0) {
      *complete = NO;
      return [self posixError:errno path:destination];
    }
    for (NSString *name in DirectoryNames(source)) {
      GWStep inner = [self copyTree:EntryPath(source, name)
                                 to:EntryPath(destination, name)
                           complete:complete];
      if (inner == GWStepStop) {
        return GWStepStop;
      }
    }
    /* After the items, so the folder's own store, copied among them,
     * is not in the way of a record. */
    [self writeCommentRecordsIn:destination];
    BOOL carried = GWCopyFolderMetadata(source, destination);
    if (!carried || [self keepsMetadataInSidecarAt:destination]) {
      carried = [self moveMetadataOf:source toSidecarOf:destination];
    }
    if (!carried) {
      *complete = NO;
      step = [self posixError:ENOTSUP path:source];
    }
  }
  else if (S_ISLNK(st.st_mode)) {
    char target[4096];
    ssize_t length = readlink(src, target, sizeof(target) - 1);
    if (length < 0) {
      *complete = NO;
      return [self posixError:errno path:source];
    }
    target[length] = '\0';
    if (symlink(target, dst) != 0) {
      *complete = NO;
      return [self posixError:errno path:destination];
    }
    GWCopyFolderMetadata(source, destination);
  }
  else if (S_ISREG(st.st_mode)) {
    if ([_writtenSidecars containsObject:destination]) {
      /* Its content is in the sidecar written from the attributes. */
      [self addObjects:1 visible:0];
      return GWStepDone;
    }
    /* A file with several names in the copied items keeps them as names
     * of one file (S-OPS-315); where no link can be made, it is copied. */
    NSString *identity = nil;
    if (st.st_nlink > 1) {
      identity = [NSString stringWithFormat:@"%llu:%llu", (unsigned long long)st.st_dev,
                                            (unsigned long long)st.st_ino];
      NSString *first = [_linkedCopies objectForKey:identity];
      BOOL linked = first != nil && link([first fileSystemRepresentation], dst) == 0;
      if (first != nil && !linked && errno == EPERM) {
        /* An immutable file takes no new name until it is unlocked. */
        unsigned long flags = GWUnlockItem(first);
        linked = link([first fileSystemRepresentation], dst) == 0;
        GWRelockItem(first, flags);
      }
      if (linked) {
        [self addBytes:(unsigned long long)st.st_size];
        [self noteCopiedSource:source stat:&st];
        [self noteCommentOf:source at:destination];
        [self addObjects:1 visible:visible ? 1 : 0];
        return GWStepDone;
      }
    }
    NSError *error = nil;
    BOOL attributesFailed = NO;
    __weak GWOperation *weakSelf = self;
    GWCopyFacts facts;
    _copiedSource = nil;
    _copiedDestination = nil;
    BOOL ok = GWCopyFileDataNoting(
        source, destination,
        ^BOOL {
          return weakSelf.isStopped;
        },
        ^(unsigned long long bytes) {
          [weakSelf addBytes:bytes];
        },
        _writeThrough, &attributesFailed, &facts, &error);
    if (ok && !attributesFailed) {
      _copiedFacts = facts;
      _copiedSource = source;
      _copiedDestination = destination;
    }
    if (!ok) {
      *complete = NO;
      if (self.isStopped) {
        return GWStepStop;
      }
      return [self itemError:error path:source];
    }
    /* Where attributes are refused, or the volume shows sidecars only, the
     * metadata goes into the sidecar (S-OPS-302). */
    if (attributesFailed || [self keepsMetadataInSidecarAt:destination]) {
      attributesFailed = ![self moveMetadataOf:source toSidecarOf:destination];
    }
    if (attributesFailed) {
      /* The copy exists, but its metadata did not travel (S-OPS-302). */
      *complete = NO;
      step = [self posixError:ENOTSUP path:source];
    }
    else if (identity != nil) {
      if (_linkedCopies == nil) {
        _linkedCopies = [NSMutableDictionary dictionary];
      }
      [_linkedCopies setObject:destination forKey:identity];
    }
  }
  else if (S_ISFIFO(st.st_mode)) {
    if (mkfifo(dst, st.st_mode & 07777) != 0) {
      *complete = NO;
      return [self posixError:errno path:destination];
    }
    GWCopyFolderMetadata(source, destination);
  }
  else if ((S_ISCHR(st.st_mode) || S_ISBLK(st.st_mode)) && geteuid() == 0) {
    /* Only the superuser makes device nodes (S-OPS-315). */
    if (mknod(dst, st.st_mode, st.st_rdev) != 0) {
      *complete = NO;
      return [self posixError:errno path:destination];
    }
    GWCopyFolderMetadata(source, destination);
  }
  else {
    /* Sockets, and devices for anyone but the superuser, are not copied. */
    *complete = NO;
    return [self posixError:ENOTSUP path:source];
  }
  if (step == GWStepDone) {
    [self noteCopiedSource:source stat:&st];
    [self noteCommentOf:source at:destination];
  }
  [self addObjects:1 visible:visible ? 1 : 0];
  return step;
}

#pragma mark Comment records (S-OPS-320)

+ (NSUInteger)companionProbeCount
{
  return CompanionProbes;
}

/* The facts of folder for this copy, or nil when each item has to be
 * asked about: an operation that takes items away or writes where it
 * reads changes the folder as it goes. */
- (GWFolderFacts *)factsOfFolder:(NSString *)folder
{
  if (_kind != GWOperationKindCopy || folder == nil) {
    return nil;
  }
  id facts = [_folderFacts objectForKey:folder];
  if (facts == nil) {
    if (_folderFacts == nil || [_folderFacts count] >= 8) {
      /* A deep tree passes through many folders and comes back to few. */
      _folderFacts = [NSMutableDictionary dictionary];
      _factsFrom = _factsTo = nil;
    }
    facts = ReadFolderFacts(folder) ?: (id)[NSNull null];
    [_folderFacts setObject:facts forKey:folder];
  }
  return facts == [NSNull null] ? nil : facts;
}

/* The facts of the folders of source and destination, when both are known
 * and the two are not one folder. */
- (BOOL)getFactsFrom:(GWFolderFacts **)from
                  to:(GWFolderFacts **)to
              source:(NSString *)source
         destination:(NSString *)destination
{
  /* Item after item comes from one folder and goes to one. */
  if (_factsFrom != nil && IsEntryOf(source, _factsFromFolder) &&
      IsEntryOf(destination, _factsToFolder)) {
    *from = _factsFrom;
    *to = _factsTo;
    return YES;
  }
  NSString *sourceFolder = [source stringByDeletingLastPathComponent];
  NSString *destinationFolder = [destination stringByDeletingLastPathComponent];
  if ([sourceFolder isEqualToString:destinationFolder]) {
    return NO;
  }
  *from = [self factsOfFolder:sourceFolder];
  *to = *from != nil ? [self factsOfFolder:destinationFolder] : nil;
  if (*to == nil) {
    return NO;
  }
  _factsFrom = *from;
  _factsTo = *to;
  _factsFromFolder = sourceFolder;
  _factsToFolder = destinationFolder;
  return YES;
}

/* Whether the folder of source has a "._" sidecar for it. */
static BOOL HasSidecar(GWFolderFacts *facts, NSString *source)
{
  return
      [facts->_sidecars count] > 0 &&
      [facts->_sidecars containsObject:[@"._" stringByAppendingString:[source lastPathComponent]]];
}

- (void)noteCommentOf:(NSString *)source at:(NSString *)destination
{
  /* A comment is kept in an attribute or in the sidecar: an item that has
   * neither has none, which one question tells. */
  GWFolderFacts *from = nil, *to = nil;
  if ([self getFactsFrom:&from to:&to source:source destination:destination] &&
      !HasSidecar(from, source)) {
    /* The copy of a file listed the attributes of its source already. */
    BOOL none = source == _copiedSource && _copiedFacts.attributesKnown
                    ? !_copiedFacts.sourceHasAttributes
                    : GWXattrList([source fileSystemRepresentation], NULL, 0) <= 0;
    if (none) {
      return;
    }
  }
  CompanionProbes++;
  NSString *comment = [GWItemInfo commentForPath:source];
  if ([comment length] == 0) {
    return;
  }
  NSString *folder = [destination stringByDeletingLastPathComponent];
  if (_commentRecords == nil) {
    _commentRecords = [NSMutableDictionary dictionary];
  }
  NSMutableDictionary *records = [_commentRecords objectForKey:folder];
  if (records == nil) {
    records = [NSMutableDictionary dictionary];
    [_commentRecords setObject:records forKey:folder];
  }
  [records setObject:comment forKey:[destination lastPathComponent]];
}

- (void)writeCommentRecordsIn:(NSString *)folder
{
  NSDictionary *records = [_commentRecords objectForKey:folder];
  if (records != nil) {
    [GWItemInfo setCommentRecords:records inFolder:folder];
    [_commentRecords removeObjectForKey:folder];
  }
}

/* An item that left source's folder takes its record along, and none
 * stays under its old name. */
- (void)moveCommentRecordFrom:(NSString *)source to:(NSString *)destination
{
  NSString *from = [source stringByDeletingLastPathComponent];
  NSString *to = [destination stringByDeletingLastPathComponent];
  NSMutableDictionary *records = [NSMutableDictionary dictionary];
  [records setObject:@"" forKey:[source lastPathComponent]];
  if (![from isEqualToString:to]) {
    [GWItemInfo setCommentRecords:records inFolder:from];
    [records removeAllObjects];
  }
  [records setObject:[GWItemInfo commentForPath:destination] ?: @""
              forKey:[destination lastPathComponent]];
  [GWItemInfo setCommentRecords:records inFolder:to];
}

#pragma mark Deferred removal (S-OPS-309)

/* What a source looked like when its copy started: it is deleted later
 * only if it still looks so. */
- (void)noteCopiedSource:(NSString *)source stat:(const struct stat *)st
{
  if (!_defersRemoval || _resolvedSource == nil) {
    return;
  }
  NSString *base = _request.source;
  NSString *relative = nil;
  if ([source hasPrefix:[base stringByAppendingString:@"/"]]) {
    relative = [source substringFromIndex:[base length] + 1];
  }
  if (relative == nil) {
    return;
  }
  [_snapshots addObject:@{
    @"path" : [_resolvedSource stringByAppendingPathComponent:relative],
    @"folder" : @(S_ISDIR(st->st_mode)),
    @"size" : @((unsigned long long)st->st_size),
    @"mtime" : @((long long)GW_MTIME_SEC(*st)),
    @"mtimeNsec" : @((long long)GW_MTIME_NSEC(*st))
  }];
}

/* The folder at path, opened one component inside the other without
 * following a link, so a link swapped in cannot lead elsewhere. */
static int OpenFolderNoFollow(NSString *path)
{
  int fd = open("/", O_RDONLY | O_DIRECTORY);
  for (NSString *component in [path pathComponents]) {
    if (fd < 0) {
      break;
    }
    if ([component isEqualToString:@"/"]) {
      continue;
    }
    int next =
        openat(fd, [component fileSystemRepresentation], O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    close(fd);
    fd = next;
  }
  return fd;
}

/* Deletes the copied sources once their data is on the device: files
 * first, then the folders that became empty.  A changed source stays and
 * is reported; a failed delete stops the rest. */
- (void)removeDeferredSources
{
  NSMutableArray *changed = [NSMutableArray array];
  for (int pass = 0; pass < 2; pass++) {
    BOOL folders = pass == 1;
    for (NSDictionary *snapshot in _snapshots) {
      if ([[snapshot objectForKey:@"folder"] boolValue] != folders) {
        continue;
      }
      NSString *path = [snapshot objectForKey:@"path"];
      NSString *name = [path lastPathComponent];
      [self setNote:[NSString stringWithFormat:GWLocalized(@"Deleting %@", @"progress"), name]
           flushing:NO];
      int fd = OpenFolderNoFollow([path stringByDeletingLastPathComponent]);
      if (fd < 0) {
        [self reportNotDeleted:path code:errno];
        return;
      }
      struct stat st;
      const char *cname = [name fileSystemRepresentation];
      if (fstatat(fd, cname, &st, AT_SYMLINK_NOFOLLOW) != 0) {
        close(fd);
        continue;
      }
      BOOL same =
          folders ||
          ((unsigned long long)st.st_size ==
               [[snapshot objectForKey:@"size"] unsignedLongLongValue] &&
           (long long)GW_MTIME_SEC(st) == [[snapshot objectForKey:@"mtime"] longLongValue] &&
           (long long)GW_MTIME_NSEC(st) == [[snapshot objectForKey:@"mtimeNsec"] longLongValue]);
      if (!same) {
        close(fd);
        [changed addObject:name];
        continue;
      }
      if (unlinkat(fd, cname, folders ? AT_REMOVEDIR : 0) != 0) {
        int code = errno;
        close(fd);
        if (folders && (code == ENOTEMPTY || code == EEXIST)) {
          /* It holds what stayed: a changed item or one never copied. */
          continue;
        }
        [self reportNotDeleted:path code:code];
        return;
      }
      NSString *sidecar = [@"._" stringByAppendingString:name];
      (void)unlinkat(fd, [sidecar fileSystemRepresentation], 0);
      close(fd);
      GWRemoveClassicHelpers(path);
    }
  }
  if ([changed count] > 0) {
    [self tellFinalError:OperationError(
                             GWOperationErrorSourceChanged, _request.source,
                             GWLocalized(@"These originals changed after they were copied and were "
                                         @"kept:",
                                         @"alert"))
                    text:[changed componentsJoinedByString:@"\n"]];
  }
}

/* One alert for a failure after the data was copied (S-OPS-210); the
 * alert has one button, so whatever it answers goes on. */
- (void)tellFinalError:(NSError *)error text:(NSString *)text
{
  NSMutableDictionary *info = [[error userInfo] mutableCopy];
  if (text != nil) {
    [info setObject:text forKey:NSLocalizedRecoverySuggestionErrorKey];
  }
  (void)[self askError:[NSError errorWithDomain:[error domain] code:[error code] userInfo:info]];
}

- (void)reportNotDeleted:(NSString *)path code:(int)code
{
  NSString *title =
      [NSString stringWithFormat:GWLocalized(@"%@ could not be deleted: %s", @"alert"),
                                 [path lastPathComponent], strerror(code)];
  [self tellFinalError:OperationError(GWOperationErrorSourceNotDeleted, path, title)
                  text:GWLocalized(@"The originals not deleted yet were kept.", @"alert")];
}

/* Called on the worker before the first item. */
- (void)prepareDestination:(NSString *)folder
{
  GWDestinationClass destinationClass = GWDestinationClassOfPath(folder);
  if (destinationClass == GWDestinationLocal) {
    return;
  }
  _writeThrough = [[GWWriteThrough alloc] initWithFolder:folder
                                                 network:destinationClass == GWDestinationNetwork];
  if (_kind == GWOperationKindMove && destinationClass == GWDestinationRemovable &&
      [self movesAcrossVolumesFrom:_request.source toFolder:folder]) {
    char resolved[PATH_MAX];
    if (realpath([_request.source fileSystemRepresentation], resolved) != NULL) {
      _defersRemoval = YES;
      _resolvedSource =
          [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                      length:strlen(resolved)];
      _snapshots = [NSMutableArray array];
    }
  }
}

/* Called on the worker after the last item, also after Stop: what was
 * written reaches the device before anything is deleted. */
- (void)finishDestination
{
  /* On a device the flush cannot be cut short, and Stop during it ends
   * the operation for the user while this thread waits for it. */
  BOOL device = _writeThrough != nil && !_writeThrough.network;
  if (device) {
    [self setNote:GWLocalized(@"Writing the copied data to the device...", @"progress")
         flushing:YES];
  }
  int failure = [_writeThrough flushAll];
  [self setNote:nil flushing:NO];
  if (failure != 0 && !self.isStopped) {
    NSString *title = [NSString
        stringWithFormat:GWLocalized(@"The copied data could not be written to the device: %s",
                                     @"alert"),
                         strerror(failure)];
    [self tellFinalError:OperationError(GWOperationErrorDeviceFlush, _request.destination, title)
                    text:_defersRemoval ? GWLocalized(@"The originals were kept.", @"alert") : nil];
  }
  if (_defersRemoval && failure == 0 && !self.isStopped) {
    [self removeDeferredSources];
    [self setNote:nil flushing:NO];
  }
}

/* Whether destination's folder keeps metadata in sidecars; asked once per
 * folder, as a tree is copied folder by folder. */
- (BOOL)keepsMetadataInSidecarAt:(NSString *)destination
{
  NSString *folder = [destination stringByDeletingLastPathComponent];
  if (![folder isEqualToString:_sidecarFolder]) {
    _sidecarFolder = [folder copy];
    _sidecarFolderAnswer = GWFolderKeepsMetadataInSidecars(folder);
  }
  return _sidecarFolderAnswer;
}

- (BOOL)moveMetadataOf:(NSString *)source toSidecarOf:(NSString *)destination
{
  if (!GWMoveMetadataToSidecar(source, destination)) {
    return NO;
  }
  NSString *sidecar = GWSidecarPath(destination);
  struct stat st;
  if (lstat([sidecar fileSystemRepresentation], &st) == 0) {
    if (_writtenSidecars == nil) {
      _writtenSidecars = [NSMutableSet set];
    }
    [_writtenSidecars addObject:sidecar];
  }
  return YES;
}

/* Brings the sidecar of source along to destination's sidecar. */
- (void)carrySidecarFrom:(NSString *)source to:(NSString *)destination move:(BOOL)move
{
  NSString *from = GWSidecarPath(source);
  if (!PathExists(from)) {
    return;
  }
  NSString *to = GWSidecarPath(destination);
  if ([_writtenSidecars containsObject:to]) {
    /* Already merged into the sidecar written from the attributes. */
    if (move) {
      unlink([from fileSystemRepresentation]);
    }
    return;
  }
  unlink([to fileSystemRepresentation]);
  if (move && rename([from fileSystemRepresentation], [to fileSystemRepresentation]) == 0) {
    return;
  }
  if (GWCopyFileData(from, to, nil, nil, NULL, NULL) && move) {
    unlink([from fileSystemRepresentation]);
  }
}

- (BOOL)isMoveKind
{
  return _kind == GWOperationKindMove || _kind == GWOperationKindTrash ||
         _kind == GWOperationKindPutBack;
}

/* Puts source at destination, which is free. */
- (GWStep)place:(NSString *)source at:(NSString *)destination
{
  self.currentPath = source;
  if (_kind == GWOperationKindLink) {
    if (symlink([source fileSystemRepresentation], [destination fileSystemRepresentation]) != 0) {
      return [self posixError:errno path:destination];
    }
    [self addObjects:1 visible:1];
    [self recordFrom:source to:destination];
    return GWStepDone;
  }
  if ([self isMoveKind]) {
    NSString *folder = [destination stringByDeletingLastPathComponent];
    BOOL across = [self movesAcrossVolumesFrom:source toFolder:folder];
    if (!across) {
      /* An item renamed in place never falls back to a copy (S-OPS-308). */
      if (rename([source fileSystemRepresentation], [destination fileSystemRepresentation]) != 0) {
        return [self posixError:errno path:source];
      }
      [self carrySidecarFrom:source to:destination move:YES];
      GWStep carried = GWStepDone;
      if (!GWCarryClassicHelpers(source, destination, YES)) {
        carried = [self posixError:errno path:source];
      }
      [self moveCommentRecordFrom:source to:destination];
      [self countDoneAtPath:destination];
      [self recordFrom:source to:destination];
      return carried;
    }
    if (_request.options & GWOperationOptionDoNotMoveAcrossVolumes) {
      return [self itemError:OperationError(GWOperationErrorCrossVolume, source,
                                            GWLocalized(@"the item is on another volume",
                                                        @"reason, made a sentence"))
                        path:source];
    }
  }
  BOOL complete = YES;
  GWStep step = [self copyTree:source to:destination complete:&complete];
  if (step == GWStepStop) {
    return step;
  }
  /* A file copied just now told who it is; anything else is asked. */
  GWItemIdentity *made =
      step == GWStepDone && destination == _copiedDestination && _copiedFacts.identityKnown
          ? [GWItemIdentity identityWithDevice:_copiedFacts.device inode:_copiedFacts.inode]
          : IdentityOf(destination);
  _copiedSource = nil;
  _copiedDestination = nil;
  if (made == nil) {
    return GWStepFailed;
  }
  /* The sidecar and the classic helpers of the item, unless the folders
   * are known to hold none for it. */
  GWFolderFacts *from = nil, *to = nil;
  BOOL known = [self getFactsFrom:&from to:&to source:source destination:destination];
  if (!known || HasSidecar(from, source)) {
    CompanionProbes++;
    [self carrySidecarFrom:source to:destination move:NO];
  }
  if (!known || from->_helpers || to->_helpers) {
    CompanionProbes++;
    if (known) {
      /* The helper folders this item brings are there from now on. */
      to->_helpers = YES;
    }
    if (!GWCarryClassicHelpers(source, destination, NO)) {
      complete = NO;
      if ([self posixError:errno path:source] == GWStepStop) {
        return GWStepStop;
      }
    }
  }
  if ([_commentRecords count] > 0) {
    [self writeCommentRecordsIn:[destination stringByDeletingLastPathComponent]];
  }
  [self recordFrom:source to:destination identity:made];
  if ([self isMoveKind]) {
    /* A source that lost anything stays: it would exist nowhere else
     * (S-OPS-110). */
    if (!complete) {
      return GWStepFailed;
    }
    if (_defersRemoval) {
      /* Deleted once all copied data is on the device (S-OPS-309). */
      return complete ? GWStepDone : GWStepFailed;
    }
    __weak GWOperation *weakSelf = self;
    BOOL removed = GWRemoveTree(source, ^BOOL(NSError *error) {
      return [weakSelf itemError:error path:source] != GWStepStop;
    });
    if (removed) {
      unlink([GWSidecarPath(source) fileSystemRepresentation]);
      GWRemoveClassicHelpers(source);
      [GWItemInfo setCommentRecords:@{ [source lastPathComponent] : @"" }
                           inFolder:[source stringByDeletingLastPathComponent]];
    }
  }
  return complete ? GWStepDone : GWStepFailed;
}

/* Replace (S-OPS-106): the existing item is set aside with its sidecar, and
 * deleted only once the new one is complete; otherwise it is put back. */
- (GWStep)replace:(NSString *)destination with:(NSString *)source
{
  NSString *folder = [destination stringByDeletingLastPathComponent];
  NSString *aside =
      [folder stringByAppendingPathComponent:[NSString stringWithFormat:@".gw-replace-%@",
                                                                        [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]];
  /* A locked item is unlocked to be replaced, and locked again if it
   * comes back (S-OPS-319). */
  unsigned long flags = 0;
  int moved = rename([destination fileSystemRepresentation], [aside fileSystemRepresentation]);
  if (moved != 0 && errno == EPERM) {
    flags = GWUnlockItem(destination);
    moved = rename([destination fileSystemRepresentation], [aside fileSystemRepresentation]);
  }
  if (moved != 0) {
    int code = errno;
    GWRelockItem(destination, flags);
    return [self posixError:code path:destination];
  }
  NSString *sidecar = GWSidecarPath(destination);
  BOOL hadSidecar = PathExists(sidecar);
  if (hadSidecar) {
    rename([sidecar fileSystemRepresentation], [GWSidecarPath(aside) fileSystemRepresentation]);
  }
  (void)GWCarryClassicHelpers(destination, aside, YES);
  GWStep step = [self place:source at:destination];
  if (step == GWStepDone) {
    GWRemoveClassicHelpers(aside);
    GWRemoveReplacedTree(aside);
    GWRemoveTree(GWSidecarPath(aside), nil);
    return step;
  }
  /* Whatever part of the new item arrived goes; the old one comes back. */
  GWRemoveReplacedTree(destination);
  rename([aside fileSystemRepresentation], [destination fileSystemRepresentation]);
  (void)GWCarryClassicHelpers(aside, destination, YES);
  GWRelockItem(destination, flags);
  if (hadSidecar) {
    rename([GWSidecarPath(aside) fileSystemRepresentation], [sidecar fileSystemRepresentation]);
  }
  return step;
}

/* Merging (S-OPS-105): the incoming folder's items go into the existing
 * one; folders found in both merge in turn without asking. */
- (GWStep)merge:(NSString *)source into:(NSString *)destination
{
  struct stat st;
  BOOL move = [self isMoveKind];
  BOOL stated = NO;
  if (move && lstat([source fileSystemRepresentation], &st) == 0) {
    stated = YES;
    /* Listed before its children, so the list is parents first. */
    [_condition lock];
    [_removedFolders addObject:source];
    [_removedModes setObject:@(st.st_mode & 07777) forKey:source];
    [_condition unlock];
  }
  [self addObjects:1 visible:[[source lastPathComponent] hasPrefix:@"."] ? 0 : 1];
  NSArray *names = DirectoryNames(source);
  for (NSString *name in names) {
    /* Helper files travel with their items. */
    if (IsCompanionSidecar(name, names) || GWIsClassicHelperName(name)) {
      continue;
    }
    GWStep step = [self transfer:[source stringByAppendingPathComponent:name]
                        toFolder:destination
                            name:name
                     insideMerge:YES];
    if (step == GWStepStop) {
      return step;
    }
  }
  if (move && _defersRemoval) {
    if (stated) {
      [self noteCopiedSource:source stat:&st];
    }
  }
  else if (move) {
    MoveOrphanedHelpers(source, destination);
    /* Emptied source folders go once all their items arrived. */
    if (rmdir([source fileSystemRepresentation]) == 0) {
      unlink([GWSidecarPath(source) fileSystemRepresentation]);
      /* The destination folder keeps its own. */
      GWRemoveClassicHelpers(source);
    }
    else {
      [_condition lock];
      [_removedFolders removeObject:source];
      [_removedModes removeObjectForKey:source];
      [_condition unlock];
    }
  }
  return GWStepDone;
}

/* One item of a copy, move, link or put back, with its name clash. */
- (GWStep)transfer:(NSString *)source
          toFolder:(NSString *)folder
              name:(NSString *)name
       insideMerge:(BOOL)insideMerge
{
  if (self.isStopped) {
    return GWStepStop;
  }
  self.currentPath = source;
  struct stat sst;
  struct stat dst;
  if (lstat([source fileSystemRepresentation], &sst) != 0) {
    return [self posixError:errno path:source];
  }
  NSString *destination = EntryPath(folder, name);
  if (lstat([destination fileSystemRepresentation], &dst) != 0) {
    _handedStat = sst;
    _handedSource = source;
    GWStep step = [self place:source at:destination];
    _handedSource = nil;
    return step;
  }
  /* The same item reached two ways is never merged or replaced
   * (S-OPS-107). */
  if (sst.st_dev == dst.st_dev && sst.st_ino == dst.st_ino) {
    return [self itemError:OperationError(GWOperationErrorSameItem, source,
                                          GWLocalized(@"the item is already at its destination",
                                                      @"reason, made a sentence"))
                      path:source];
  }
  BOOL sourceDir = S_ISDIR(sst.st_mode);
  BOOL destinationDir = S_ISDIR(dst.st_mode);
  BOOL mergeable = _kind == GWOperationKindCopy || _kind == GWOperationKindMove;
  GWConflictChoice choice;
  if (insideMerge && sourceDir && destinationDir && mergeable) {
    choice = GWConflictChoiceMerge;
  }
  else {
    choice = [self resolveConflictFrom:source
                                    to:destination
                             sourceDir:sourceDir
                        destinationDir:destinationDir];
  }
  switch (choice) {
    case GWConflictChoiceMerge:
      return [self merge:source into:destination];
    case GWConflictChoiceKeepBoth: {
      NSString *free = GWCopyName(name, ^BOOL(NSString *candidate) {
        return PathExists([folder stringByAppendingPathComponent:candidate]);
      });
      return [self place:source at:[folder stringByAppendingPathComponent:free]];
    }
    case GWConflictChoiceSkip:
      [self recordSkipped:source];
      [self countDoneAtPath:source];
      return GWStepFailed;
    case GWConflictChoiceReplace:
      return [self replace:destination with:source];
    default:
      [self stopFromWorker];
      return GWStepStop;
  }
}

#pragma mark The operations

- (void)runTransfer
{
  NSArray *names = _request.names;
  NSArray *targets = _request.targetNames;
  for (NSUInteger i = 0; i < [names count]; i++) {
    NSString *name = [names objectAtIndex:i];
    NSString *target = i < [targets count] ? [targets objectAtIndex:i] : name;
    NSString *source = EntryPath(_request.source, name);
    if ([self transfer:source toFolder:_request.destination name:target
            insideMerge:NO] == GWStepStop) {
      return;
    }
  }
}

- (void)runDuplicate
{
  NSString *folder = _request.source;
  NSArray *targets = _request.targetNames;
  NSArray *names = _request.names;
  for (NSUInteger i = 0; i < [names count]; i++) {
    NSString *name = [names objectAtIndex:i];
    NSString *target = i < [targets count] ? [targets objectAtIndex:i] : nil;
    if (target == nil || PathExists([folder stringByAppendingPathComponent:target])) {
      target = GWCopyName(name, ^BOOL(NSString *candidate) {
        return PathExists([folder stringByAppendingPathComponent:candidate]);
      });
    }
    if ([self place:[folder stringByAppendingPathComponent:name]
                 at:[folder stringByAppendingPathComponent:target]] == GWStepStop) {
      return;
    }
  }
}

- (void)runTrash
{
  NSError *error = nil;
  if (![_trash ensureExists:&error]) {
    [_condition lock];
    _error = error;
    [_condition unlock];
    return;
  }
  for (NSString *name in _request.names) {
    NSString *source = [_request.source stringByAppendingPathComponent:name];
    /* A name already in the Trash keeps both, without a question
     * (S-OPS-402). */
    NSString *trashName = [_trash freeNameForName:name];
    NSString *destination = [_trash.path stringByAppendingPathComponent:trashName];
    GWStep step = [self place:source at:destination];
    if (PathExists(destination)) {
      [_origins setObject:source forKey:trashName];
    }
    if (step == GWStepStop) {
      break;
    }
  }
  /* Origins are written whatever happened, so a put back works for every
   * item that arrived (S-OPS-403). */
  [_trash recordOrigins:_origins];
}

- (void)runPutBack
{
  NSArray *targets = _request.targetNames;
  NSArray *names = _request.names;
  for (NSUInteger i = 0; i < [names count]; i++) {
    NSString *name = [names objectAtIndex:i];
    NSString *source = [_request.source stringByAppendingPathComponent:name];
    NSString *original = [_trash originalPathForName:name];
    if (i < [targets count] && original != nil) {
      original = [[original stringByDeletingLastPathComponent]
          stringByAppendingPathComponent:[targets objectAtIndex:i]];
    }
    BOOL isDir = NO;
    GWStep step;
    if (original == nil) {
      step = [self itemError:OperationError(GWOperationErrorNoOrigin, source,
                                            GWLocalized(@"where the item came from is not known",
                                                        @"reason, made a sentence"))
                        path:source];
    }
    else if (![[NSFileManager defaultManager]
                 fileExistsAtPath:[original stringByDeletingLastPathComponent]
                      isDirectory:&isDir] ||
             !isDir) {
      step = [self itemError:OperationError(GWOperationErrorMissingItem, source,
                                            GWLocalized(@"the original folder no longer exists",
                                                        @"reason, made a sentence"))
                        path:source];
    }
    else if (PathExists(original)) {
      step = [self itemError:OperationError(GWOperationErrorExists, original,
                                            GWLocalized(@"an item with the original name exists",
                                                        @"reason, made a sentence"))
                        path:source];
    }
    else {
      step = [self place:source at:original];
    }
    if (step == GWStepStop) {
      break;
    }
  }
}

- (void)runDelete
{
  for (NSString *path in [self sourcePaths]) {
    if (self.isStopped) {
      return;
    }
    self.currentPath = path;
    unsigned long long objects = 0;
    unsigned long long visible = 0;
    unsigned long long bytes = 0;
    [self countPath:path objects:&objects visible:&visible bytes:&bytes];
    __block BOOL stop = NO;
    __weak GWOperation *weakSelf = self;
    BOOL removed = GWRemoveTree(path, ^BOOL(NSError *error) {
      GWStep step = [weakSelf itemError:error
                                   path:[error.userInfo objectForKey:NSFilePathErrorKey]];
      stop = step == GWStepStop;
      return !stop;
    });
    if (removed) {
      unlink([GWSidecarPath(path) fileSystemRepresentation]);
      GWRemoveClassicHelpers(path);
      [self recordFrom:path to:nil];
    }
    [self addObjects:objects visible:visible];
    if (stop) {
      return;
    }
  }
}

- (void)runRename
{
  NSString *source = [_request.source stringByAppendingPathComponent:[_request.names firstObject]];
  NSString *destination =
      [_request.destination stringByAppendingPathComponent:[_request.targetNames firstObject]];
  self.currentPath = source;
  struct stat a;
  struct stat b;
  /* A different item under the new name is never replaced; the same item
   * (a change of case on a folding file system) may be renamed. */
  if (lstat([destination fileSystemRepresentation], &b) == 0 &&
      (lstat([source fileSystemRepresentation], &a) != 0 || a.st_ino != b.st_ino ||
       a.st_dev != b.st_dev)) {
    [self posixError:EEXIST path:destination];
    return;
  }
  if (rename([source fileSystemRepresentation], [destination fileSystemRepresentation]) != 0) {
    [self posixError:errno path:source];
    return;
  }
  [self carrySidecarFrom:source to:destination move:YES];
  if (!GWCarryClassicHelpers(source, destination, YES)) {
    [self posixError:errno path:source];
  }
  [self moveCommentRecordFrom:source to:destination];
  [self recordFrom:source to:destination];
  [self addObjects:1 visible:1];
}

- (void)runCreate
{
  NSString *path = [_request.source stringByAppendingPathComponent:[_request.names firstObject]];
  self.currentPath = path;
  if (_kind == GWOperationKindNewFolder) {
    if (mkdir([path fileSystemRepresentation], 0777) != 0) {
      [self posixError:errno path:path];
      return;
    }
  }
  else {
    int fd = open([path fileSystemRepresentation], O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0666);
    if (fd < 0) {
      [self posixError:errno path:path];
      return;
    }
    close(fd);
  }
  [self recordFrom:nil to:path];
  [self addObjects:1 visible:1];
}

/* One alias per item, beside it or in the destination, under a free name
 * of its own; a redo asks for the names it had (S-ALIAS-201, 202). */
- (void)runAlias
{
  NSString *folder = _request.destination ?: _request.source;
  NSArray *names = _request.names;
  NSArray *targets = _request.targetNames;
  for (NSUInteger i = 0; i < [names count]; i++) {
    if (self.isStopped) {
      return;
    }
    NSString *source = [_request.source stringByAppendingPathComponent:[names objectAtIndex:i]];
    self.currentPath = source;
    NSString *target = i < [targets count] ? [targets objectAtIndex:i] : nil;
    if (target == nil || PathExists([folder stringByAppendingPathComponent:target])) {
      struct stat st;
      BOOL isFolder = stat([source fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
      target = GWAliasName([names objectAtIndex:i], isFolder, ^BOOL(NSString *candidate) {
        return PathExists([folder stringByAppendingPathComponent:candidate]);
      });
    }
    NSString *destination = [folder stringByAppendingPathComponent:target];
    NSError *error = nil;
    if (![GWAlias makeAliasOfPath:source atPath:destination error:&error]) {
      if ([self itemError:error path:source] == GWStepStop) {
        return;
      }
      continue;
    }
    [self addObjects:1 visible:1];
    [self recordFrom:source to:destination];
  }
}

#pragma mark Run as the administrator (T-036)

/* The whole operation runs on the other side; this thread relays its
 * questions and progress and takes over its results (S-OPS-012). */
- (void)runAsAdministrator
{
  NSError *failure = nil;
  /* Made here, so the Trash is the user's folder, not root's. */
  if (_kind == GWOperationKindTrash && ![_trash ensureExists:&failure]) {
    [_condition lock];
    _error = failure;
    [_condition unlock];
    return;
  }
  NSDictionary *end =
      GWRunAsAdministrator(_administratorCommand, _request, _trash.path, self, &failure);
  NSMutableDictionary *origins = [NSMutableDictionary dictionary];
  for (NSArray *pair in [end objectForKey:GWAdministratorCompletedKey]) {
    NSString *from = [[pair objectAtIndex:0] length] > 0 ? [pair objectAtIndex:0] : nil;
    NSString *to = [[pair objectAtIndex:1] length] > 0 ? [pair objectAtIndex:1] : nil;
    [self recordFrom:from to:to];
    if (_kind == GWOperationKindTrash && from != nil && [_trash containsPath:to]) {
      [origins setObject:from forKey:[to lastPathComponent]];
    }
  }
  /* The other side never writes the store, so it stays the user's file. */
  if ([origins count] > 0) {
    [_trash recordOrigins:origins];
  }
  [_condition lock];
  if (end != nil) {
    [_skipped setArray:[end objectForKey:GWAdministratorSkippedKey]];
    [_removedFolders setArray:[end objectForKey:GWAdministratorRemovedKey]];
    [_removedModes setDictionary:[end objectForKey:GWAdministratorModesKey]];
  }
  _error = end != nil ? [end objectForKey:GWAdministratorErrorKey] : failure;
  [_condition unlock];
}

- (void)administratorReportedStatus:(NSDictionary *)status currentPath:(NSString *)path
{
  self.stage = GWOperationStageRunning;
  self.currentPath = [path length] > 0 ? path : nil;
  [_condition lock];
  _totalBytes = [[status objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue];
  _doneBytes = [[status objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue];
  _totalObjects = [[status objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue];
  _doneObjects = [[status objectForKey:GWOperationObjectsCompleteKey] unsignedLongLongValue];
  _totalVisible =
      [[status objectForKey:GWOperationTotalUserVisibleObjectsKey] unsignedLongLongValue];
  _doneVisible =
      [[status objectForKey:GWOperationUserVisibleObjectsCompleteKey] unsignedLongLongValue];
  _throughput = [[status objectForKey:GWOperationThroughputKey] doubleValue];
  [self updateProgressLocked];
  [_condition unlock];
  [self noteProgress];
}

- (GWConflictChoice)administratorAsksConflict:(GWConflictType)type
                                       source:(NSString *)source
                                  destination:(NSString *)destination
                                   applyToAll:(BOOL *)all
{
  GWConflictChoice choice = [self resolveConflictFrom:source
                                                   to:destination
                                            sourceDir:type != GWConflictTypeFiles
                                       destinationDir:type == GWConflictTypeFolders];
  *all = [_applyToAll objectForKey:@(type)] != nil;
  return choice;
}

- (GWErrorChoice)administratorAsksAboutError:(NSError *)error
{
  NSString *path = [[error userInfo] objectForKey:GWOperationErrorPathKey] ?: @"";
  if ([self itemError:error path:path] == GWStepStop) {
    return GWErrorChoiceStop;
  }
  return _skipAllErrors ? GWErrorChoiceSkipAll : GWErrorChoiceSkip;
}

/* The operation's own work, in this process. */
- (void)runAsUser
{
  [self preflight];
  self.stage = GWOperationStageRunning;
  if (_kind == GWOperationKindCopy || _kind == GWOperationKindMove ||
      _kind == GWOperationKindPutBack) {
    [self prepareDestination:_request.destination];
  }
  else if (_kind == GWOperationKindDuplicate) {
    [self prepareDestination:_request.source];
  }
  if (!self.isStopped) {
    switch (_kind) {
      case GWOperationKindCopy:
      case GWOperationKindMove:
      case GWOperationKindLink:
        [self runTransfer];
        break;
      case GWOperationKindDuplicate:
        [self runDuplicate];
        break;
      case GWOperationKindTrash:
        [self runTrash];
        break;
      case GWOperationKindPutBack:
        [self runPutBack];
        break;
      case GWOperationKindDelete:
      case GWOperationKindEmptyTrash:
        [self runDelete];
        break;
      case GWOperationKindRename:
        [self runRename];
        break;
      case GWOperationKindNewFolder:
      case GWOperationKindNewFile:
        [self runCreate];
        break;
      case GWOperationKindAlias:
        [self runAlias];
        break;
      case GWOperationKindCompress:
        [self runCompress];
        break;
      case GWOperationKindExtract:
        [self runExtract];
        break;
    }
  }
  [self finishDestination];
}

- (void)threadMain
{
  @autoreleasepool {
    [[NSThread currentThread] setName:@"GWOperation"];
    self.stage = GWOperationStagePreflighting;
    if (_administratorCommand != nil) {
      [self runAsAdministrator];
    }
    else {
      [self runAsUser];
    }
    /* Only this thread adds to _takenAway; the store is told once. */
    [[GWThumbnailStore sharedStore] removeEntriesUnderPaths:_takenAway];
    /* Whatever left the Trash takes its record with it. */
    if ([_trash containsPath:_request.source] || _kind == GWOperationKindEmptyTrash) {
      [_trash pruneOrigins];
    }
    [_condition lock];
    if (!_stopFlag) {
      _doneObjects = _totalObjects;
      _doneVisible = _totalVisible;
      _doneBytes = _totalBytes;
      [self updateProgressLocked];
      if (_totalObjects == 0 && _totalBytes == 0) {
        _progress = 1;
      }
    }
    _stage = GWOperationStageComplete;
    [_condition unlock];
    [self performSelectorOnMainThread:@selector(finishOnMain)
                           withObject:nil
                        waitUntilDone:NO
                                modes:GWMainModes()];
  }
}

#pragma mark Start and end (main thread)

- (void)requestConfirmation:(void (^)(BOOL proceed))done
{
  [self ask:@selector(askConfirmation:) onNextTurn:done];
}

- (void)requestAuthenticationForPath:(NSString *)path done:(void (^)(BOOL authenticate))done
{
  _blockedPath = [path copy];
  [self ask:@selector(askAuthentication:) onNextTurn:done];
}

/* Asked on the next turn, so adding a request never runs a panel inside
 * the caller (S-OPS-011); an operation that ended meanwhile asks nothing,
 * and only the first answer counts. */
- (void)ask:(SEL)question onNextTurn:(void (^)(BOOL answer))done
{
  void (^handler)(BOOL) = [done copy];
  __weak GWOperation *weakSelf = self;
  __block BOOL once = NO;
  [[NSRunLoop mainRunLoop] performSelector:question
                                    target:self
                                  argument:^(BOOL answer) {
                                    GWOperation *strongSelf = weakSelf;
                                    if (once || strongSelf == nil || strongSelf->_ended) {
                                      return;
                                    }
                                    once = YES;
                                    handler(answer);
                                  }
                                     order:0
                                     modes:GWMainModes()];
}

- (void)askConfirmation:(void (^)(BOOL proceed))reply
{
  id<GWOperationDelegate> delegate = self.delegate;
  if (_ended) {
    return;
  }
  if (![delegate respondsToSelector:@selector(operation:confirmWithReply:)]) {
    reply(YES);
    return;
  }
  [delegate operation:self confirmWithReply:reply];
}

/* (T-036) S-OPS-012: a delegate that went away meanwhile cancels. */
- (void)askAuthentication:(void (^)(BOOL authenticate))reply
{
  id<GWOperationDelegate> delegate = self.delegate;
  if (_ended) {
    return;
  }
  if (![delegate respondsToSelector:@selector(operation:authenticateForPath:reply:)]) {
    reply(NO);
    return;
  }
  [delegate operation:self authenticateForPath:_blockedPath reply:reply];
}

- (NSString *)noticeDestination
{
  if (_kind == GWOperationKindTrash) {
    return _trash.path;
  }
  if (_kind == GWOperationKindDelete || _kind == GWOperationKindEmptyTrash ||
      _kind == GWOperationKindDuplicate || _request.destination == nil) {
    return _request.source;
  }
  return _request.destination;
}

- (void)start
{
  self.started = YES;
  self.state = GWOperationStateRunning;
  NSArray *names = _kind == GWOperationKindEmptyTrash ? [_trash visibleNames] : _request.names;
  NSString *source = _kind == GWOperationKindEmptyTrash ? _trash.path : _request.source;
  [_queue postChange:GWFileSystemWillChangeNotification
                info:@{
                  GWFileSystemOperationKey : GWOperationNameForKind(_kind),
                  GWFileSystemSourceKey : source ?: @"",
                  GWFileSystemDestinationKey : [self noticeDestination] ?: @"",
                  GWFileSystemFilesKey : names ?: @[],
                  GWFileSystemOrigFilesKey : names ?: @[]
                }];
  _lastNotice = GWMonotonicNow();
  id<GWOperationDelegate> delegate = self.delegate;
  if ([delegate respondsToSelector:@selector(operationDidStart:)]) {
    [delegate operationDidStart:self];
  }
  [NSThread detachNewThreadSelector:@selector(threadMain) toTarget:self withObject:nil];
}

/* Posts one notice per pair of folders for the items not yet announced. */
- (void)postDidChangeForNewItems
{
  NSArray *items = self.completedItems;
  if ([items count] <= _postedItems) {
    return;
  }
  NSArray *fresh =
      [items subarrayWithRange:NSMakeRange(_postedItems, [items count] - _postedItems)];
  _postedItems = [items count];
  _lastNotice = GWMonotonicNow();
  NSMutableArray *order = [NSMutableArray array];
  NSMutableDictionary *groups = [NSMutableDictionary dictionary];
  for (GWOperationItem *item in fresh) {
    NSString *from = item.fromPath != nil ? [item.fromPath stringByDeletingLastPathComponent]
                                          : [item.toPath stringByDeletingLastPathComponent];
    NSString *to = item.toPath != nil ? [item.toPath stringByDeletingLastPathComponent] : from;
    NSArray *key = @[ from, to ];
    NSMutableArray *group = [groups objectForKey:key];
    if (group == nil) {
      group = [NSMutableArray array];
      [groups setObject:group forKey:key];
      [order addObject:key];
    }
    [group addObject:item];
  }
  for (NSArray *key in order) {
    NSMutableArray *files = [NSMutableArray array];
    NSMutableArray *origfiles = [NSMutableArray array];
    for (GWOperationItem *item in [groups objectForKey:key]) {
      NSString *before = [(item.fromPath ?: item.toPath) lastPathComponent];
      NSString *after = [(item.toPath ?: item.fromPath) lastPathComponent];
      [origfiles addObject:before];
      [files addObject:after];
    }
    [_queue postChange:GWFileSystemDidChangeNotification
                  info:@{
                    GWFileSystemOperationKey : GWOperationNameForKind(_kind),
                    GWFileSystemSourceKey : [key objectAtIndex:0],
                    GWFileSystemDestinationKey : [key objectAtIndex:1],
                    GWFileSystemFilesKey : files,
                    GWFileSystemOrigFilesKey : origfiles
                  }];
  }
}

/* Every way an operation ends comes here, and only the first counts
 * (S-OPS-802). */
- (void)finishOnMain
{
  [_condition lock];
  if (_ended) {
    [_condition unlock];
    return;
  }
  _ended = YES;
  if (_stopFlag && _error == nil) {
    _error = OperationError(GWOperationErrorUserCancelled, nil,
                            GWLocalized(@"the operation was stopped", @"reason, made a sentence"));
  }
  _state = (_error != nil && !_stopFlag) ? GWOperationStateFailed : GWOperationStateDone;
  _stage = GWOperationStageComplete;
  [_condition unlock];
  [self postDidChangeForNewItems];
  [_queue operationDidEnd:self];
  id<GWOperationDelegate> delegate = self.delegate;
  if ([delegate respondsToSelector:@selector(operationDidFinish:)]) {
    [delegate operationDidFinish:self];
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:GWOperationDidFinishNotification
                                                      object:self];
}

- (void)endWithoutRunning
{
  [_condition lock];
  _stopFlag = YES;
  [_condition unlock];
  [self finishOnMain];
}

- (void)stop
{
  [_condition lock];
  _stopFlag = YES;
  [_condition broadcast];
  BOOL pending = _state == GWOperationStatePending && !_ended;
  BOOL flushing = _flushing && !_ended;
  [_condition unlock];
  if (flushing) {
    [self performSelectorOnMainThread:@selector(finishOnMain)
                           withObject:nil
                        waitUntilDone:NO
                                modes:GWMainModes()];
  }
  if (pending && !self.started) {
    GWOperationQueue *queue = _queue;
    [queue performSelectorOnMainThread:@selector(cancelPendingOperation:)
                            withObject:self
                         waitUntilDone:NO
                                 modes:GWMainModes()];
  }
}

@end
