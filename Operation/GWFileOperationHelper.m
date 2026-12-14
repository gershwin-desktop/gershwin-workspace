/*
 * GWFileOperationHelper.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWFileOperationHelper.h"
#import "FileOpInfo.h"
#import "GWPrivilegedChannel.h"

#include <errno.h>
#include <unistd.h>

/* Stands in for the operation's FileOpInfo in Workspace: what the executor
 * tells it goes over the channel, and where the executor needs an answer
 * it waits for the one the user gave in Workspace. A thread of its own
 * reads the channel, so Stop arrives while the executor is busy. */
@interface GWRemoteFileOp : NSObject <FileOpInfoProtocol> {
  int _inFd;
  int _outFd;
  FileOpControl *_control;
  NSCondition *_condition;
  /* What the main thread is to do: the operation, then its start. */
  NSMutableArray *_commands;
  NSNumber *_answer;
  BOOL _inputClosed;
}

- (id)initWithInput:(int)inFd output:(int)outFd control:(FileOpControl *)control;

- (void)startReading;

/* The next message for the main thread; nil once Workspace closed the
 * channel. */
- (NSArray *)nextCommand;

- (void)send:(NSArray *)message;

@end

@implementation GWRemoteFileOp

- (id)initWithInput:(int)inFd output:(int)outFd control:(FileOpControl *)control
{
  self = [super init];
  if (self != nil) {
    _inFd = inFd;
    _outFd = outFd;
    _control = [control retain];
    _condition = [NSCondition new];
    _commands = [NSMutableArray new];
  }
  return self;
}

- (void)dealloc
{
  [_control release];
  [_condition release];
  [_commands release];
  [_answer release];
  [super dealloc];
}

- (void)startReading
{
  /* The thread keeps this object until the channel closes. */
  [NSThread detachNewThreadSelector:@selector(readChannel) toTarget:self withObject:nil];
}

- (void)takeMessage:(NSArray *)message
{
  NSString *name = [message objectAtIndex:0];
  id argument = [message count] > 1 ? [message objectAtIndex:1] : nil;

  if ([name isEqual:GWPrivilegedStop]) {
    [_control setStopped:[argument boolValue]];
    return;
  }
  [_condition lock];
  if ([name isEqual:GWPrivilegedAnswer]) {
    ASSIGN(_answer, ([argument isKindOfClass:[NSNumber class]] ? argument : nil));
  }
  else {
    [_commands addObject:message];
  }
  [_condition broadcast];
  [_condition unlock];
}

- (void)readChannel
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableData *buffer = [NSMutableData data];
  char chunk[16384];
  BOOL malformed = NO;

  while (malformed == NO) {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    ssize_t n = read(_inFd, chunk, sizeof(chunk));
    NSEnumerator *e;
    NSArray *message;

    if (n < 0 && errno == EINTR) {
      [inner release];
      continue;
    }
    if (n <= 0) {
      [inner release];
      break;
    }
    [buffer appendBytes:chunk length:(NSUInteger)n];
    e = [GWPrivilegedTakeMessages(buffer, &malformed) objectEnumerator];
    while ((message = [e nextObject]) != nil) {
      [self takeMessage:message];
    }
    [inner release];
  }

  /* Workspace is gone or done with the operation: nobody is left to
   * answer, so the executor stops at the next item. */
  [_control setStopped:YES];
  [_condition lock];
  _inputClosed = YES;
  [_condition broadcast];
  [_condition unlock];
  [pool release];
}

- (NSArray *)nextCommand
{
  NSArray *command = nil;

  [_condition lock];
  while ([_commands count] == 0 && _inputClosed == NO) {
    [_condition wait];
  }
  if ([_commands count] > 0) {
    command = [[[_commands objectAtIndex:0] retain] autorelease];
    [_commands removeObjectAtIndex:0];
  }
  [_condition unlock];
  return command;
}

- (void)send:(NSArray *)message
{
  NSData *frame = GWPrivilegedEncodeMessage(message);

  if (frame == nil || GWPrivilegedWriteAll(_outFd, frame) == NO) {
    /* Nobody reads what the operation does any more. */
    [_control setStopped:YES];
  }
}

/* Sends a question and waits for its answer; unanswered, the channel
 * closed, it is unanswered. */
- (NSNumber *)ask:(NSArray *)question
{
  NSNumber *answer;

  [_condition lock];
  DESTROY(_answer);
  [_condition unlock];
  [self send:question];
  [_condition lock];
  while (_answer == nil && _inputClosed == NO) {
    [_condition wait];
  }
  answer = [[_answer retain] autorelease];
  [_condition unlock];
  return answer;
}

- (void)registerExecutor:(id)anObject
{
  /* GWFileOperationHelperMain tells Workspace the executor is registered,
   * once it has the operation. */
}

- (FileOpErrorAnswer)askToSkipItem:(NSString *)name afterError:(NSString *)error
{
  NSNumber *answer = [self ask:[NSArray arrayWithObjects:GWPrivilegedAskToSkip, name, error, nil]];

  if (answer == nil) {
    return FileOpErrorAnswerStop;
  }
  switch ([answer integerValue]) {
    case FileOpErrorAnswerSkip:
      return FileOpErrorAnswerSkip;
    case FileOpErrorAnswerSkipAll:
      return FileOpErrorAnswerSkipAll;
    default:
      return FileOpErrorAnswerStop;
  }
}

- (NSInteger)answerForConflictWithItem:(NSString *)name kind:(FileOpConflictKind)kind
{
  NSNumber *answer = [self ask:[NSArray arrayWithObjects:GWPrivilegedAskConflict, name,
                                                         [NSNumber numberWithInteger:kind], nil]];

  /* Nobody left to answer: nothing in the way may be touched. */
  return answer == nil ? FileOpConflictStop : [answer integerValue];
}

- (NSInteger)showErrorAlertWithMessage:(NSString *)message
{
  return [[self ask:[NSArray arrayWithObjects:GWPrivilegedErrorAlert, message, nil]] integerValue];
}

- (void)setProgressItems:(double)items bytes:(double)bytes
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedProgressItems, [NSNumber numberWithDouble:items],
                                       [NSNumber numberWithDouble:bytes], nil]];
}

- (void)setProgressItemsDone:(double)items bytesDone:(double)bytes
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedProgressDone, [NSNumber numberWithDouble:items],
                                       [NSNumber numberWithDouble:bytes], nil]];
}

- (void)setStatusText:(NSString *)text
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedStatusText, text, nil]];
}

- (void)hideProgress
{
  [self send:[NSArray arrayWithObject:GWPrivilegedHideProgress]];
}

- (void)sendDidChangeNotification
{
  [self send:[NSArray arrayWithObject:GWPrivilegedDidChange]];
}

- (void)cacheProcessedFiles:(NSData *)data
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedProcessedFiles, data, nil]];
}

- (void)cacheCompletedItems:(NSData *)data
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedCompletedItems, data, nil]];
}

- (void)cleanUpExecutor
{
  [self send:[NSArray arrayWithObject:GWPrivilegedCleanUp]];
}

- (void)endOperation
{
  [self send:[NSArray arrayWithObject:GWPrivilegedEndOperation]];
}

@end

int GWFileOperationHelperMain(int inFd, int outFd)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  FileOpControl *control = [[FileOpControl new] autorelease];
  GWRemoteFileOp *remote = [[[GWRemoteFileOp alloc] initWithInput:inFd output:outFd
                                                          control:control] autorelease];
  FileOpExecutor *executor = nil;
  NSArray *command;
  int status = 1;

  [remote startReading];
  [remote send:[NSArray arrayWithObject:GWPrivilegedReady]];
  while ((command = [remote nextCommand]) != nil) {
    NSString *name = [command objectAtIndex:0];
    id argument = [command count] > 1 ? [command objectAtIndex:1] : nil;

    if ([name isEqual:GWPrivilegedOperation] && executor == nil &&
        [argument isKindOfClass:[NSData class]]) {
      executor = [[[FileOpExecutor alloc] initWithFileOp:remote control:control] autorelease];
      [executor setOperation:argument];
      [remote send:[NSArray arrayWithObject:GWPrivilegedRegistered]];
    }
    else if ([name isEqual:GWPrivilegedStart] && executor != nil) {
      /* Runs the whole operation, ending with its cleanUp message. */
      [executor calculateNumFiles];
      status = 0;
      break;
    }
    else {
      break;
    }
  }
  [pool release];
  return status;
}
