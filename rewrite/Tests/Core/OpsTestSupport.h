/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Fixtures for the operations tests: a queue over a Trash in a temporary
 * folder, a delegate that answers from a script and records what it was
 * asked, and a helper that runs one request to its end. */

#import "CoreTestSupport.h"
#import "GWOperation.h"
#import "GWOperationQueue.h"
#import "GWTrash.h"
#import "GWUndoStack.h"
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

@interface ScriptedDelegate : NSObject <GWOperationDelegate>
@property (nonatomic) BOOL confirmAnswer;
@property (nonatomic) NSUInteger confirmCount;
@property (nonatomic, retain) NSMutableArray *conflictAnswers; /* @[choice, applyToAll] */
@property (nonatomic, retain) NSMutableArray *conflicts;
@property (nonatomic, retain) NSMutableArray *errorAnswers; /* choice */
@property (nonatomic, retain) NSMutableArray *errors;
@property (nonatomic) NSUInteger startCount;
@property (nonatomic) NSUInteger progressCount;
@property (nonatomic) NSUInteger finishCount;
@property (nonatomic) BOOL stopAtFirstProgress;
@property (nonatomic, retain) NSMutableArray *progressValues;
@property (nonatomic) BOOL holdConfirmation; /* keep the reply for later */
@property (nonatomic, copy) void (^heldReply)(BOOL);
@property (nonatomic) BOOL holdConflict; /* keep the conflict reply for later */
@property (nonatomic, copy) void (^heldConflictReply)(GWConflictChoice, BOOL);
@end

@implementation ScriptedDelegate
@synthesize confirmAnswer, confirmCount, conflictAnswers, conflicts, errorAnswers, errors;
@synthesize startCount, progressCount, finishCount, stopAtFirstProgress, progressValues;
@synthesize holdConfirmation, heldReply, holdConflict, heldConflictReply;

- (id)init
{
  self = [super init];
  if (self != nil) {
    confirmAnswer = YES;
    conflictAnswers = [NSMutableArray new];
    conflicts = [NSMutableArray new];
    errorAnswers = [NSMutableArray new];
    errors = [NSMutableArray new];
    progressValues = [NSMutableArray new];
  }
  return self;
}

- (void)operation:(GWOperation *)operation confirmWithReply:(void (^)(BOOL))reply
{
  confirmCount++;
  if (holdConfirmation) {
    self.heldReply = reply;
    return;
  }
  reply(confirmAnswer);
}

- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice, BOOL))reply
{
  [conflicts addObject:conflict];
  if (holdConflict) {
    self.heldConflictReply = reply;
    return;
  }
  if ([conflictAnswers count] == 0) {
    reply(GWConflictChoiceStop, NO);
    return;
  }
  NSArray *answer = [[[conflictAnswers objectAtIndex:0] retain] autorelease];
  [conflictAnswers removeObjectAtIndex:0];
  reply((GWConflictChoice)[[answer objectAtIndex:0] integerValue],
        [[answer objectAtIndex:1] boolValue]);
}

- (void)operation:(GWOperation *)operation
      handleError:(NSError *)error
            reply:(void (^)(GWErrorChoice))reply
{
  [errors addObject:error];
  if ([errorAnswers count] == 0) {
    reply(GWErrorChoiceSkip);
    return;
  }
  GWErrorChoice choice = (GWErrorChoice)[[errorAnswers objectAtIndex:0] integerValue];
  [errorAnswers removeObjectAtIndex:0];
  reply(choice);
}

- (void)operationDidStart:(GWOperation *)operation
{
  startCount++;
}

- (void)operationDidUpdateProgress:(GWOperation *)operation
{
  progressCount++;
  [progressValues addObject:[[operation status] objectForKey:GWOperationProgressKey]];
  if (stopAtFirstProgress) {
    [operation stop];
  }
}

- (void)operationDidFinish:(GWOperation *)operation
{
  finishCount++;
}

@end

static inline BOOL OpEnded(GWOperation *op)
{
  return op.state == GWOperationStateDone || op.state == GWOperationStateFailed;
}

static inline void SpinUntilDone(NSArray *ops, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([end timeIntervalSinceNow] > 0) {
    BOOL all = YES;
    for (GWOperation *op in ops) {
      if (!OpEnded(op)) {
        all = NO;
      }
    }
    if (all) {
      /* One more turn so the end's notifications have been delivered. */
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      return;
    }
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

static inline GWOperationQueue *MakeQueue(NSString *root)
{
  NSString *trashPath = [root stringByAppendingPathComponent:@"Trash"];
  GWTrash *trash = [[[GWTrash alloc] initWithPath:trashPath] autorelease];
  GWOperationQueue *queue = [[[GWOperationQueue alloc] initWithTrash:trash] autorelease];
  queue.protectedPaths = @[];
  queue.postsDistributedNotifications = NO;
  queue.defaults = [[[NSUserDefaults alloc] init] autorelease];
  return queue;
}

/* Runs one request to its end; nil when the queue refused it. */
static inline GWOperation *RunRequest(GWOperationQueue *queue, GWOperationRequest *request,
                                      id<GWOperationDelegate> delegate, NSError **error)
{
  GWOperation *op = [queue addRequest:request delegate:delegate error:error];
  if (op != nil) {
    SpinUntilDone(@[ op ], 15);
  }
  return op;
}

static inline GWOperation *Run(GWOperationQueue *queue, GWOperationKind kind, NSString *source,
                               NSString *destination, NSArray *names,
                               id<GWOperationDelegate> delegate)
{
  return RunRequest(queue,
                    [GWOperationRequest requestWithKind:kind
                                                 source:source
                                            destination:destination
                                                  names:names],
                    delegate, NULL);
}

static inline NSString *P(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent:name];
}

static inline BOOL Exists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

static inline NSString *ReadText(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

static inline void WriteText(NSString *path, NSString *text)
{
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static inline unsigned long long InodeOf(NSString *path)
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return 0;
  }
  return (unsigned long long)st.st_ino;
}

static inline NSArray *Answer(GWConflictChoice choice, BOOL all)
{
  return @[ @(choice), @(all) ];
}

/* lstat of path, zeroed when it fails. */
static inline struct stat StatOf(NSString *path)
{
  struct stat st;
  memset(&st, 0, sizeof(st));
  lstat([path fileSystemRepresentation], &st);
  return st;
}

/* Access and modification date of path itself, never of what a link names. */
static inline void SetDate(NSString *path, time_t seconds, long nanoseconds)
{
  struct timespec times[2] = { { seconds, nanoseconds }, { seconds, nanoseconds } };
  utimensat(AT_FDCWD, [path fileSystemRepresentation], times, AT_SYMLINK_NOFOLLOW);
}

/* Whether a and b have the same modification date to the nanosecond. */
static inline BOOL SameDate(NSString *a, NSString *b)
{
  struct stat sa = StatOf(a);
  struct stat sb = StatOf(b);
#if defined(__linux__)
  return sa.st_mtim.tv_sec == sb.st_mtim.tv_sec && sa.st_mtim.tv_nsec == sb.st_mtim.tv_nsec;
#else
  return sa.st_mtimespec.tv_sec == sb.st_mtimespec.tv_sec &&
         sa.st_mtimespec.tv_nsec == sb.st_mtimespec.tv_nsec;
#endif
}
