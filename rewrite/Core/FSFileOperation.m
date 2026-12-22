/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "FSFileOperation.h"
#import "GWOperationQueue.h"

@interface GWFileOperation : NSObject <GWOperationDelegate> {
  NSRunLoop *_loop;
  NSMutableArray *_modes;
  GWOperation *_operation;
  GWFileOperation *_selfRetain; /* alive until the end is reported */
  FSFileOperationStatusProcPtr _callback;
  FSFileOperationClientContext _context;
  NSTimeInterval _interval;
  NSTimeInterval _lastReport;
  BOOL _cancelled;
  BOOL _reported; /* the end has been sent */
  BOOL _conflicted;
}
- (OSStatus)schedule:(NSRunLoop *)loop mode:(NSString *)mode add:(BOOL)add;
- (OSStatus)startKind:(GWOperationKind)kind
               source:(const char *)source
          destination:(const char *)destination
                 name:(NSString *)name
                flags:(OptionBits)flags
             callback:(FSFileOperationStatusProcPtr)callback
             interval:(CFTimeInterval)interval
              context:(FSFileOperationClientContext *)context;
- (OSStatus)cancel;
- (OSStatus)copyStatus:(NSString **)item
                 stage:(FSFileOperationStage *)stage
                 error:(OSStatus *)error
                status:(NSDictionary **)status;
@end

/* The documented codes for what the engine says. */
static OSStatus StatusOfError(NSError *error, BOOL clash)
{
  if (error == nil) {
    return noErr;
  }
  /* The engine stops at a clash when nobody answers (S-OPS-907); the
   * documented answer is the "exists" error (S-OPS-906). */
  if (clash) {
    return dupFNErr;
  }
  switch ((GWOperationErrorCode)[error code]) {
    case GWOperationErrorUserCancelled:
      return userCanceledErr;
    case GWOperationErrorExists:
    case GWOperationErrorNameTaken:
      return dupFNErr;
    case GWOperationErrorMissingItem:
    case GWOperationErrorItemGone:
      return fnfErr;
    case GWOperationErrorCrossVolume:
      return diffVolErr;
    default:
      return ioErr;
  }
}

@implementation GWFileOperation

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _modes = [NSMutableArray array];
  }
  return self;
}

- (OSStatus)schedule:(NSRunLoop *)loop mode:(NSString *)mode add:(BOOL)add
{
  if (loop == nil || mode == nil || (_loop != nil && _loop != loop)) {
    return paramErr;
  }
  if (add) {
    _loop = loop;
    if (![_modes containsObject:mode]) {
      [_modes addObject:mode];
    }
  }
  else {
    [_modes removeObject:mode];
    _loop = [_modes count] > 0 ? _loop : nil;
  }
  return noErr;
}

- (OSStatus)startKind:(GWOperationKind)kind
               source:(const char *)source
          destination:(const char *)destination
                 name:(NSString *)name
                flags:(OptionBits)flags
             callback:(FSFileOperationStatusProcPtr)callback
             interval:(CFTimeInterval)interval
              context:(FSFileOperationClientContext *)context
{
  if (_loop == nil || _operation != nil || source == NULL || callback == NULL) {
    return paramErr;
  }
  NSString *path =
      [[NSFileManager defaultManager] stringWithFileSystemRepresentation:source
                                                                  length:strlen(source)];
  NSString *folder =
      destination == NULL
          ? nil
          : [[NSFileManager defaultManager] stringWithFileSystemRepresentation:destination
                                                                        length:strlen(destination)];
  GWOperationRequest *request =
      [GWOperationRequest requestWithKind:kind
                                   source:[path stringByDeletingLastPathComponent]
                              destination:folder
                                    names:@[ [path lastPathComponent] ]];
  request.options = (GWOperationOptions)flags;
  request.confirmed = YES; /* the caller is a program; nobody is asked */
  if (name != nil) {
    request.targetNames = @[ name ];
  }
  NSError *error = nil;
  GWOperation *operation = [[GWOperationQueue sharedQueue] addRequest:request
                                                             delegate:self
                                                                error:&error];
  if (operation == nil) {
    return StatusOfError(error, NO);
  }
  _operation = operation;
  _callback = callback;
  _interval = interval;
  if (context != NULL) {
    _context = *context;
    if (_context.retain != NULL && _context.info != NULL) {
      _context.info = (void *)_context.retain(_context.info);
    }
  }
  _selfRetain = self;
  return noErr;
}

- (OSStatus)cancel
{
  if (_operation == nil) {
    return paramErr;
  }
  _cancelled = YES;
  [_operation stop];
  return noErr;
}

- (OSStatus)copyStatus:(NSString **)item
                 stage:(FSFileOperationStage *)stage
                 error:(OSStatus *)error
                status:(NSDictionary **)status
{
  if (_operation == nil) {
    return paramErr;
  }
  if (item != NULL) {
    *item = _operation.currentPath;
  }
  if (stage != NULL) {
    *stage = (FSFileOperationStage)_operation.stage;
  }
  if (error != NULL) {
    *error = StatusOfError(_operation.error, _conflicted && !_cancelled);
  }
  if (status != NULL) {
    *status = [_operation status];
  }
  return noErr;
}

/* The engine reports on the main thread; the client hears on its own loop. */
- (void)report:(BOOL)final
{
  /* The engine's last progress report can come just before its end: the
   * client hears the complete stage once, from the end (S-OPS-904). */
  if (_reported || (!final && _operation.stage == GWOperationStageComplete)) {
    return;
  }
  _reported = final;
  if (_loop == nil) {
    _selfRetain = nil; /* nobody to tell */
    return;
  }
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  if (!final && now - _lastReport < _interval) {
    return;
  }
  _lastReport = now;
  [_loop performSelector:@selector(deliver:) target:self argument:@(final) order:0 modes:_modes];
}

- (void)deliver:(NSNumber *)final
{
  NSString *item = nil;
  FSFileOperationStage stage;
  OSStatus error;
  NSDictionary *status = nil;
  [self copyStatus:&item stage:&stage error:&error status:&status];
  /* A progress report still queued when the engine ends would read the
   * complete stage and be heard as a second end (S-OPS-904).  The engine
   * moves on in its own thread, so the stage is judged from the one reading
   * that is reported. */
  if (![final boolValue] && stage == kFSOperationStageComplete) {
    return;
  }
  _callback((__bridge FSFileOperationRef)self, [item fileSystemRepresentation], stage, error,
            GW_CF_DICT(status), _context.info);
  if ([final boolValue]) {
    if (_context.release != NULL && _context.info != NULL) {
      _context.release(_context.info);
    }
    _selfRetain = nil;
  }
}

- (void)operation:(GWOperation *)operation
    resolveConflict:(GWOperationConflict *)conflict
              reply:(void (^)(GWConflictChoice choice, BOOL applyToAll))reply
{
  _conflicted = YES;
  reply(GWConflictChoiceStop, NO);
}

- (void)operationDidStart:(GWOperation *)operation
{
  [self report:NO];
}

- (void)operationDidUpdateProgress:(GWOperation *)operation
{
  [self report:NO];
}

- (void)operationDidFinish:(GWOperation *)operation
{
  [self report:YES];
}

@end

static GWFileOperation *OperationOf(FSFileOperationRef ref)
{
  return (__bridge GWFileOperation *)ref;
}

FSFileOperationRef FSFileOperationCreate(CFAllocatorRef allocator)
{
  return (__bridge_retained FSFileOperationRef)[[GWFileOperation alloc] init];
}

void FSFileOperationRetain(FSFileOperationRef fileOp)
{
  (void)(__bridge_retained void *)OperationOf(fileOp);
}

void FSFileOperationRelease(FSFileOperationRef fileOp)
{
  (void)(__bridge_transfer id)fileOp;
}

OSStatus FSFileOperationScheduleWithRunLoop(FSFileOperationRef fileOp, CFRunLoopRef runLoop,
                                            CFStringRef runLoopMode)
{
  return [OperationOf(fileOp) schedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode) add:YES];
}

OSStatus FSFileOperationUnscheduleFromRunLoop(FSFileOperationRef fileOp, CFRunLoopRef runLoop,
                                              CFStringRef runLoopMode)
{
  return [OperationOf(fileOp) schedule:GW_NS_RUNLOOP(runLoop) mode:GW_NS_STRING(runLoopMode) add:NO];
}

OSStatus FSPathCopyObjectAsync(FSFileOperationRef fileOp, const char *sourcePath,
                               const char *destDirPath, CFStringRef destName, OptionBits flags,
                               FSFileOperationStatusProcPtr callback,
                               CFTimeInterval statusChangeInterval,
                               FSFileOperationClientContext *clientContext)
{
  return [OperationOf(fileOp) startKind:GWOperationKindCopy
                                 source:sourcePath
                            destination:destDirPath
                                   name:GW_NS_STRING(destName)
                                  flags:flags
                               callback:callback
                               interval:statusChangeInterval
                                context:clientContext];
}

OSStatus FSPathMoveObjectAsync(FSFileOperationRef fileOp, const char *sourcePath,
                               const char *destDirPath, CFStringRef destName, OptionBits flags,
                               FSFileOperationStatusProcPtr callback,
                               CFTimeInterval statusChangeInterval,
                               FSFileOperationClientContext *clientContext)
{
  return [OperationOf(fileOp) startKind:GWOperationKindMove
                                 source:sourcePath
                            destination:destDirPath
                                   name:GW_NS_STRING(destName)
                                  flags:flags
                               callback:callback
                               interval:statusChangeInterval
                                context:clientContext];
}

OSStatus FSPathMoveObjectToTrashAsync(FSFileOperationRef fileOp, const char *sourcePath,
                                      OptionBits flags, FSFileOperationStatusProcPtr callback,
                                      CFTimeInterval statusChangeInterval,
                                      FSFileOperationClientContext *clientContext)
{
  return [OperationOf(fileOp) startKind:GWOperationKindTrash
                                 source:sourcePath
                            destination:NULL
                                   name:nil
                                  flags:flags
                               callback:callback
                               interval:statusChangeInterval
                                context:clientContext];
}

OSStatus FSFileOperationCancel(FSFileOperationRef fileOp)
{
  return [OperationOf(fileOp) cancel];
}

OSStatus FSFileOperationCopyStatus(FSFileOperationRef fileOp, NSString **currentItem,
                                   FSFileOperationStage *stage, OSStatus *error,
                                   CFDictionaryRef *statusDictionary)
{
  NSDictionary *status = nil;
  OSStatus result = [OperationOf(fileOp) copyStatus:currentItem
                                              stage:stage
                                              error:error
                                             status:&status];
  if (statusDictionary != NULL) {
    *statusDictionary = GW_CF_DICT(status);
  }
  return result;
}
