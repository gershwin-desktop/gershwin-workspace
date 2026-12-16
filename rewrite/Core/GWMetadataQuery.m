/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWMetadataQuery.h"

#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <unistd.h>

/* The helper's first word; until it arrives the search is not running. */
static NSString *const HelperHello = @"searchtool-ready";
/* A batch goes to the main thread after this long or this many paths, so
 * thousands of results do not redraw the list one by one (S-SRCH-401). */
static const int BatchMilliseconds = 100;
static const NSUInteger BatchSize = 256;

static NSString *HelperPath;

#pragma mark - Items

@implementation GWMetadataItem

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
  }
  return self;
}

- (NSArray *)attributes
{
  return @[
    NSMetadataItemPathKey, NSMetadataItemFSNameKey, NSMetadataItemDisplayNameKey,
    NSMetadataItemFSSizeKey, NSMetadataItemFSContentChangeDateKey, NSMetadataItemFSCreationDateKey
  ];
}

- (id)valueForAttribute:(NSString *)key
{
  if ([key isEqualToString:NSMetadataItemPathKey]) {
    return _path;
  }
  if ([key isEqualToString:NSMetadataItemFSNameKey]) {
    return [_path lastPathComponent];
  }
  if ([key isEqualToString:NSMetadataItemDisplayNameKey]) {
    return [[NSFileManager defaultManager] displayNameAtPath:_path];
  }
  NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:_path
                                                                              error:NULL];
  if ([key isEqualToString:NSMetadataItemFSSizeKey]) {
    return [attributes objectForKey:NSFileSize];
  }
  if ([key isEqualToString:NSMetadataItemFSContentChangeDateKey]) {
    return [attributes objectForKey:NSFileModificationDate];
  }
  if ([key isEqualToString:NSMetadataItemFSCreationDateKey]) {
    return [attributes objectForKey:NSFileCreationDate];
  }
  return nil;
}

- (NSDictionary *)valuesForAttributes:(NSArray *)keys
{
  NSMutableDictionary *values = [NSMutableDictionary dictionary];
  for (NSString *key in keys) {
    id value = [self valueForAttribute:key];
    if (value != nil) {
      [values setObject:value forKey:key];
    }
  }
  return values;
}

/* Sort descriptors name attributes, so key-value coding answers them. */
- (id)valueForKey:(NSString *)key
{
  return [self valueForAttribute:key];
}

- (BOOL)isEqual:(id)other
{
  return [other isKindOfClass:[GWMetadataItem class]] &&
         [_path isEqualToString:[(GWMetadataItem *)other path]];
}

- (NSUInteger)hash
{
  return [_path hash];
}

@end

#pragma mark - Reader

/* Reads the helper's output on a thread of its own, so a long walk never
 * stalls the main thread, and hands complete batches to the query. */
@interface GWSearchPipeReader : NSObject
@property (nonatomic) int fd;
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) id target;
@end

@interface GWMetadataQuery ()
- (void)readerDidAnnounce:(NSNumber *)generation;
- (void)readerDidFind:(NSArray *)batch;
- (void)readerDidFinish:(NSNumber *)generation;
@end

@implementation GWSearchPipeReader

- (void)flush:(NSMutableArray *)batch
{
  if ([batch count] == 0) {
    return;
  }
  [_target performSelectorOnMainThread:@selector(readerDidFind:)
                            withObject:@[ @(_generation), [batch copy] ]
                         waitUntilDone:NO];
  [batch removeAllObjects];
}

- (void)run
{
  @autoreleasepool {
    NSMutableData *pending = [NSMutableData data];
    NSMutableArray *batch = [NSMutableArray array];
    NSDate *batchStart = [NSDate date];
    BOOL announced = NO;
    char buffer[8192];
    for (;;) {
      struct pollfd p = { .fd = _fd, .events = POLLIN };
      int ready = poll(&p, 1, BatchMilliseconds);
      if (ready < 0 && errno == EINTR) {
        continue;
      }
      if (ready > 0) {
        ssize_t got = read(_fd, buffer, sizeof(buffer));
        if (got < 0 && errno == EINTR) {
          continue;
        }
        if (got <= 0) {
          break;
        }
        [pending appendBytes:buffer length:(NSUInteger)got];
        /* Paths are separated by NUL, the one byte no path holds. */
        const char *bytes = [pending bytes];
        NSUInteger start = 0;
        for (NSUInteger i = 0; i < [pending length]; i++) {
          if (bytes[i] != '\0') {
            continue;
          }
          NSString *path =
              [[NSFileManager defaultManager] stringWithFileSystemRepresentation:bytes + start
                                                                          length:i - start];
          start = i + 1;
          if (!announced) {
            announced = [path isEqualToString:HelperHello];
            if (announced) {
              [_target performSelectorOnMainThread:@selector(readerDidAnnounce:)
                                        withObject:@(_generation)
                                     waitUntilDone:NO];
            }
            continue;
          }
          if (path != nil) {
            [batch addObject:path];
          }
        }
        [pending replaceBytesInRange:NSMakeRange(0, start) withBytes:NULL length:0];
      }
      if ([batch count] >= BatchSize ||
          ([batch count] > 0 && -[batchStart timeIntervalSinceNow] * 1000 >= BatchMilliseconds)) {
        [self flush:batch];
        batchStart = [NSDate date];
      }
    }
    [self flush:batch];
    close(_fd);
    [_target performSelectorOnMainThread:@selector(readerDidFinish:)
                              withObject:@(_generation)
                           waitUntilDone:NO];
    _target = nil;
  }
}

@end

#pragma mark - Query

@implementation GWMetadataQuery {
  NSPredicate *_predicate;
  NSArray *_scopes;
  NSArray *_sortDescriptors;
  NSMutableArray *_results;
  NSMutableSet *_known;
  NSMutableArray *_held; /* batches that arrived while updates were off */
  NSUInteger _disabled;
  NSUInteger _generation;
  NSTask *_task;
  NSFileHandle *_toHelper;
  NSTimer *_announceTimer;
  BOOL _started, _gathering, _stopped;
}

+ (void)initialize
{
  /* Writing to a helper that has just ended must fail with an error, not
   * end this process. */
  signal(SIGPIPE, SIG_IGN);
}

+ (void)setHelperPath:(NSString *)path
{
  HelperPath = [path copy];
}

+ (NSString *)helperPath
{
  return HelperPath;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _results = [NSMutableArray array];
    _known = [NSMutableSet set];
    _held = [NSMutableArray array];
    _announceTimeout = 5.0;
    _stopped = YES;
  }
  return self;
}

- (void)dealloc
{
  [self endHelper];
}

#pragma mark Configuration

- (void)setSpec:(GWSearchSpec *)spec
{
  _spec = [spec copy];
  _predicate = [_spec predicateAtDate:[NSDate date]];
  _scopes = [_spec.scope isEqualToString:GWSearchScopeComputer]
                ? @[ NSMetadataQueryLocalComputerScope ]
                : @[ _spec.scope ];
}

- (void)setPredicate:(NSPredicate *)predicate
{
  _predicate = predicate;
}

- (NSPredicate *)predicate
{
  return _predicate;
}

- (void)setSearchScopes:(NSArray *)scopes
{
  _scopes = [scopes copy];
}

- (NSArray *)searchScopes
{
  return _scopes;
}

- (void)setSortDescriptors:(NSArray *)descriptors
{
  _sortDescriptors = [descriptors copy];
  if ([_sortDescriptors count] > 0) {
    [_results sortUsingDescriptors:_sortDescriptors];
  }
}

- (NSArray *)sortDescriptors
{
  return _sortDescriptors;
}

#pragma mark State

- (BOOL)isStarted
{
  return _started;
}

- (BOOL)isGathering
{
  return _gathering;
}

- (BOOL)isStopped
{
  return _stopped;
}

- (NSUInteger)resultCount
{
  return [_results count];
}

- (id)resultAtIndex:(NSUInteger)index
{
  return [_results objectAtIndex:index];
}

- (NSArray *)results
{
  return [_results copy];
}

- (NSUInteger)indexOfResult:(id)result
{
  return [_results indexOfObject:result];
}

- (id)valueOfAttribute:(id)attribute forResultAtIndex:(NSUInteger)index
{
  return [[_results objectAtIndex:index] valueForAttribute:attribute];
}

- (void)disableUpdates
{
  _disabled++;
}

- (void)enableUpdates
{
  if (_disabled > 0) {
    _disabled--;
  }
  if (_disabled == 0 && [_held count] > 0) {
    NSArray *held = [_held copy];
    [_held removeAllObjects];
    for (NSArray *batch in held) {
      [self addPaths:batch];
    }
  }
}

#pragma mark Running

- (void)post:(NSString *)name
{
  [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}

- (BOOL)startQuery
{
  if (_started && !_stopped) {
    return NO;
  }
  [self endHelper];
  _generation++;
  [_results removeAllObjects];
  [_known removeAllObjects];
  [_held removeAllObjects];
  _started = YES;
  _stopped = NO;
  _gathering = YES;
  [self post:NSMetadataQueryDidStartGatheringNotification];
  /* Relative dates mean the day the search runs (S-SRCH-507). */
  if (_spec != nil) {
    _predicate = [_spec predicateAtDate:[NSDate date]];
  }
  if (_spec == nil || ![_spec hasSomethingToFind] || ![self launchHelper]) {
    /* Nothing to look for shows nothing, never every file (S-SRCH-200). */
    [self finishGathering];
  }
  return YES;
}

- (BOOL)launchHelper
{
  NSString *helper = HelperPath;
  if ([helper length] == 0 || ![[NSFileManager defaultManager] isExecutableFileAtPath:helper]) {
    NSLog(@"search: no search helper at %@", helper);
    return NO;
  }
  NSData *query = [NSPropertyListSerialization dataWithPropertyList:[_spec propertyList]
                                                             format:NSPropertyListXMLFormat_v1_0
                                                            options:0
                                                              error:NULL];
  if (query == nil) {
    return NO;
  }
  NSPipe *input = [NSPipe pipe];
  NSPipe *output = [NSPipe pipe];
  _task = [[NSTask alloc] init];
  [_task setLaunchPath:helper];
  [_task setArguments:@[]];
  [_task setStandardInput:input];
  [_task setStandardOutput:output];
  @try {
    [_task launch];
  }
  @catch (NSException *e) {
    NSLog(@"search: the helper did not start: %@", [e reason]);
    _task = nil;
    return NO;
  }
  /* Only the helper holds these ends now; its exit must read as the end
   * of the output. */
  [[output fileHandleForWriting] closeFile];
  [[input fileHandleForReading] closeFile];
  /* The query, then a NUL; the pipe stays open while the search runs and
   * its end tells the helper to stop. */
  _toHelper = [input fileHandleForWriting];
  NSMutableData *message = [query mutableCopy];
  [message appendBytes:"" length:1];
  @try {
    [_toHelper writeData:message];
  }
  @catch (NSException *e) {
    [self endHelper];
    return NO;
  }
  GWSearchPipeReader *reader = [[GWSearchPipeReader alloc] init];
  reader.fd = dup([[output fileHandleForReading] fileDescriptor]);
  reader.generation = _generation;
  reader.target = self;
  [[output fileHandleForReading] closeFile];
  [NSThread detachNewThreadSelector:@selector(run) toTarget:reader withObject:nil];
  _announceTimer = [NSTimer scheduledTimerWithTimeInterval:_announceTimeout
                                                    target:self
                                                  selector:@selector(announceTimedOut:)
                                                  userInfo:nil
                                                   repeats:NO];
  return YES;
}

- (void)endHelper
{
  [_announceTimer invalidate];
  _announceTimer = nil;
  if (_toHelper != nil) {
    [_toHelper closeFile];
    _toHelper = nil;
  }
  if (_task != nil) {
    /* Closing the pipe already ends it; this is for a helper stuck in the
     * kernel, which a signal still reaches once it returns. */
    if ([_task isRunning]) {
      [_task terminate];
    }
    _task = nil;
  }
}

- (void)announceTimedOut:(NSTimer *)timer
{
  _announceTimer = nil;
  NSLog(@"search: the helper did not answer in time");
  [self endHelper];
  [self finishGathering];
}

- (void)finishGathering
{
  if (!_gathering) {
    return;
  }
  _gathering = NO;
  [self post:NSMetadataQueryDidFinishGatheringNotification];
}

- (void)stopQuery
{
  if (_stopped) {
    return;
  }
  /* A stopped query posts nothing more (S-SRCH-602): later batches carry
   * an old generation and are dropped. */
  _generation++;
  [self endHelper];
  _gathering = NO;
  _stopped = YES;
}

#pragma mark Reader callbacks (main thread)

- (void)readerDidAnnounce:(NSNumber *)generation
{
  if ([generation unsignedIntegerValue] != _generation) {
    return;
  }
  [_announceTimer invalidate];
  _announceTimer = nil;
}

- (void)addPaths:(NSArray *)paths
{
  NSUInteger before = [_results count];
  for (NSString *path in paths) {
    /* A path already listed is not added twice (S-SRCH-401). */
    if ([_known containsObject:path]) {
      continue;
    }
    [_known addObject:path];
    [_results addObject:[[GWMetadataItem alloc] initWithPath:path]];
  }
  if ([_results count] == before) {
    return;
  }
  if ([_sortDescriptors count] > 0) {
    [_results sortUsingDescriptors:_sortDescriptors];
  }
  [self post:NSMetadataQueryGatheringProgressNotification];
}

- (void)readerDidFind:(NSArray *)message
{
  if ([[message objectAtIndex:0] unsignedIntegerValue] != _generation || _stopped) {
    return;
  }
  NSArray *paths = [message objectAtIndex:1];
  if (_disabled > 0) {
    [_held addObject:paths];
    return;
  }
  [self addPaths:paths];
}

- (void)readerDidFinish:(NSNumber *)generation
{
  if ([generation unsignedIntegerValue] != _generation) {
    return;
  }
  [self endHelper];
  [self finishGathering];
}

@end
