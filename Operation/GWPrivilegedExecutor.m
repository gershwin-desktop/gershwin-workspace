/*
 * GWPrivilegedExecutor.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWPrivilegedExecutor.h"
#import "GWPrivilegedChannel.h"

/* The argument at index of message if it is of class cls, else nil: the
 * root side is trusted, but a message cut short must not crash Workspace. */
static id argumentOfClass(NSArray *message, NSUInteger index, Class cls)
{
  id argument = [message count] > index ? [message objectAtIndex:index] : nil;

  return [argument isKindOfClass:cls] ? argument : nil;
}

@implementation GWPrivilegedExecutor

+ (NSArray *)commandForHelperExecutable:(NSString *)executable
{
  /* No -E: the root side would keep the user's HOME and could leave files
   * of root's in the user's home folder. sudo itself reads SUDO_ASKPASS. */
  return [NSArray arrayWithObjects:@"sudo", @"-A", executable,
                                   [NSString stringWithUTF8String:GWFileOperationHelperFlag], nil];
}

- (id)initWithOwner:(id<GWPrivilegedExecutorOwner>)owner control:(FileOpControl *)control
{
  self = [super init];
  if (self != nil) {
    _owner = [(id)owner retain];
    _control = [control retain];
    _buffer = [NSMutableData new];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [(id)_owner release];
  [_control release];
  [_task release];
  [_input release];
  [_output release];
  [_errorPipe release];
  [_buffer release];
  [_operation release];
  [super dealloc];
}

- (BOOL)launchCommand:(NSArray *)command
          environment:(NSDictionary *)environment
            operation:(NSData *)opinfo
{
  NSPipe *inputPipe = [NSPipe pipe];
  NSPipe *outputPipe = [NSPipe pipe];

  if ([command count] == 0 || inputPipe == nil || outputPipe == nil) {
    return NO;
  }
  ASSIGN(_operation, opinfo);
  _errorPipe = [[NSPipe pipe] retain];
  _task = [NSTask new];
  [_task setLaunchPath:[command objectAtIndex:0]];
  [_task setArguments:[command subarrayWithRange:NSMakeRange(1, [command count] - 1)]];
  if (environment != nil) {
    [_task setEnvironment:environment];
  }
  [_task setStandardInput:inputPipe];
  [_task setStandardOutput:outputPipe];
  [_task setStandardError:_errorPipe];
  @try {
    [_task launch];
  }
  @catch (NSException *e) {
    return NO;
  }
  _input = [[inputPipe fileHandleForWriting] retain];
  _output = [[outputPipe fileHandleForReading] retain];
  /* Only the child keeps the other ends, so its end is seen. */
  [[inputPipe fileHandleForReading] closeFile];
  [[outputPipe fileHandleForWriting] closeFile];
  [[_errorPipe fileHandleForWriting] closeFile];

  [_control setObserver:self];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(outputDidArrive:)
                                               name:NSFileHandleReadCompletionNotification
                                             object:_output];
  [_output readInBackgroundAndNotify];
  /* Released when the root side has ended, whoever else lets go. */
  [self retain];
  return YES;
}

- (void)send:(NSArray *)message
{
  NSData *frame;

  if (_closed || _input == nil) {
    return;
  }
  frame = GWPrivilegedEncodeMessage(message);
  @try {
    [_input writeData:frame];
  }
  @catch (NSException *e) {
    /* The root side is gone; its end of output reports it. */
  }
}

- (void)close
{
  if (_closed) {
    return;
  }
  _closed = YES;
  [_control setObserver:nil];
  [_input closeFile];
}

- (void)rootSideDidEnd
{
  NSString *errorText;
  NSData *errorData;

  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSFileHandleReadCompletionNotification
                                                object:_output];
  [_control setObserver:nil];
  /* The process has closed its output, so this does not wait long. */
  errorData = [[_errorPipe fileHandleForReading] readDataToEndOfFile];
  errorText = [[[NSString alloc] initWithData:errorData encoding:NSUTF8StringEncoding] autorelease];
  if (_closed == NO) {
    _closed = YES;
    [_input closeFile];
    [_owner privilegedExecutor:self
        didEndUnexpectedlyWhenAuthorized:_authorized
                               errorText:errorText];
  }
  /* The retain of -launchCommand:environment:operation:. */
  [self release];
}

- (void)answer:(NSInteger)value
{
  [self
      send:[NSArray arrayWithObjects:GWPrivilegedAnswer, [NSNumber numberWithInteger:value], nil]];
}

- (void)takeMessage:(NSArray *)message
{
  NSString *name = [message objectAtIndex:0];
  NSNumber *first = argumentOfClass(message, 1, [NSNumber class]);
  NSNumber *second = argumentOfClass(message, 2, [NSNumber class]);

  if ([name isEqual:GWPrivilegedReady]) {
    _authorized = YES;
    [self send:[NSArray arrayWithObjects:GWPrivilegedOperation, _operation, nil]];
  }
  else if ([name isEqual:GWPrivilegedRegistered]) {
    [_owner registerExecutor:self];
  }
  else if ([name isEqual:GWPrivilegedProgressItems]) {
    [_owner setProgressItems:[first doubleValue] bytes:[second doubleValue]];
  }
  else if ([name isEqual:GWPrivilegedProgressDone]) {
    [_owner setProgressItemsDone:[first doubleValue] bytesDone:[second doubleValue]];
  }
  else if ([name isEqual:GWPrivilegedStatusText]) {
    [_owner setStatusText:argumentOfClass(message, 1, [NSString class])];
  }
  else if ([name isEqual:GWPrivilegedHideProgress]) {
    [_owner hideProgress];
  }
  else if ([name isEqual:GWPrivilegedProcessedFiles]) {
    [_owner cacheProcessedFiles:argumentOfClass(message, 1, [NSData class])];
  }
  else if ([name isEqual:GWPrivilegedCompletedItems]) {
    [_owner cacheCompletedItems:argumentOfClass(message, 1, [NSData class])];
  }
  else if ([name isEqual:GWPrivilegedDidChange]) {
    [_owner sendDidChangeNotification];
  }
  else if ([name isEqual:GWPrivilegedEndOperation]) {
    [_owner endOperation];
  }
  else if ([name isEqual:GWPrivilegedCleanUp]) {
    [_owner cleanUpExecutor];
  }
  else if ([name isEqual:GWPrivilegedAskToSkip]) {
    [self answer:[_owner askToSkipItem:argumentOfClass(message, 1, [NSString class])
                            afterError:argumentOfClass(message, 2, [NSString class])]];
  }
  else if ([name isEqual:GWPrivilegedAskConflict]) {
    NSNumber *kind = argumentOfClass(message, 2, [NSNumber class]);

    /* A kind that is not one would offer the wrong choices. */
    if (kind == nil || [kind integerValue] < FileOpConflictItems ||
        [kind integerValue] > FileOpConflictFolderAndItem) {
      [self answer:FileOpConflictStop];
    }
    else {
      [self answer:[_owner answerForConflictWithItem:argumentOfClass(message, 1, [NSString class])
                                                kind:(FileOpConflictKind)[kind integerValue]]];
    }
  }
  else if ([name isEqual:GWPrivilegedErrorAlert]) {
    [self answer:[_owner showErrorAlertWithMessage:argumentOfClass(message, 1, [NSString class])]];
  }
}

- (void)outputDidArrive:(NSNotification *)notification
{
  NSData *data = [[notification userInfo] objectForKey:NSFileHandleNotificationDataItem];
  NSEnumerator *e;
  NSArray *message;
  BOOL malformed = NO;

  /* The owner may let go of this executor while it handles a message. */
  [[self retain] autorelease];
  if ([data length] == 0) {
    [self rootSideDidEnd];
    return;
  }
  [_buffer appendData:data];
  e = [GWPrivilegedTakeMessages(_buffer, &malformed) objectEnumerator];
  while ((message = [e nextObject]) != nil) {
    [self takeMessage:message];
  }
  if (malformed) {
    /* Nothing after it can be read: the end of output follows. */
    [_task terminate];
  }
  [_output readInBackgroundAndNotify];
}

/* FileOpExecutorProtocol */

- (BOOL)setOperation:(NSData *)opinfo
{
  /* The root side has it already: it registered only once it had it. */
  return YES;
}

- (oneway void)calculateNumFiles
{
  [self send:[NSArray arrayWithObject:GWPrivilegedStart]];
}

/* FileOpControlObserver */

- (void)controlDidChangeStopped:(FileOpControl *)control
{
  [self send:[NSArray arrayWithObjects:GWPrivilegedStop,
                                       [NSNumber numberWithBool:[control isStopped]], nil]];
}

@end
