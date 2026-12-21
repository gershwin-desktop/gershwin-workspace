/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The asynchronous file operation calls of the 10.5 public API, path-based
 * forms only (S-OPS-901 to S-OPS-906), over the operations engine.  They live
 * in GWCore rather than GWCoreServices because the engine is here and GWCore
 * already links GWCoreServices; a client imports this one header.  The
 * status callback runs on the scheduled run loop, never on the engine's
 * thread.  An operation is used from the thread that created it. */

#import "GWOperation.h"
#import <GWCoreServices/GWCFTypes.h>

typedef struct __FSFileOperation *FSFileOperationRef;
typedef int32_t OSStatus;
typedef UInt32 OptionBits;

typedef NS_ENUM(UInt32, FSFileOperationStage) {
  kFSOperationStageUndefined = GWOperationStageUndefined,
  kFSOperationStagePreflighting = GWOperationStagePreflighting,
  kFSOperationStageRunning = GWOperationStageRunning,
  kFSOperationStageComplete = GWOperationStageComplete
};

enum {
  kFSFileOperationDefaultOptions = GWOperationOptionNone,
  kFSFileOperationOverwrite = GWOperationOptionOverwrite,
  kFSFileOperationSkipSourcePermissionErrors = GWOperationOptionSkipPermissionErrors,
  kFSFileOperationDoNotMoveAcrossVolumes = GWOperationOptionDoNotMoveAcrossVolumes,
  kFSFileOperationSkipPreflight = GWOperationOptionSkipPreflight
};

/* The status dictionary keys are the engine's (S-OPS-905). */
#define kFSOperationTotalBytesKey GWOperationTotalBytesKey
#define kFSOperationBytesCompleteKey GWOperationBytesCompleteKey
#define kFSOperationBytesRemainingKey GWOperationBytesRemainingKey
#define kFSOperationTotalObjectsKey GWOperationTotalObjectsKey
#define kFSOperationObjectsCompleteKey GWOperationObjectsCompleteKey
#define kFSOperationObjectsRemainingKey GWOperationObjectsRemainingKey
#define kFSOperationTotalUserVisibleObjectsKey GWOperationTotalUserVisibleObjectsKey
#define kFSOperationUserVisibleObjectsCompleteKey GWOperationUserVisibleObjectsCompleteKey
#define kFSOperationUserVisibleObjectsRemainingKey GWOperationUserVisibleObjectsRemainingKey
#define kFSOperationThroughputKey GWOperationThroughputKey

/* Result codes: the documented classic ones the engine's errors map to. */
enum {
  noErr = 0,
  paramErr = -50,
  userCanceledErr = -128,
  ioErr = -36,
  fnfErr = -43,
  dupFNErr = -48,
  diffVolErr = -1303
};

typedef struct FSFileOperationClientContext {
  CFIndex version;
  void *info;
  CFAllocatorRetainCallBack retain;
  CFAllocatorReleaseCallBack release;
  CFAllocatorCopyDescriptionCallBack copyDescription;
} FSFileOperationClientContext;

/* currentItem is the path being worked on; error is zero when none.  Called
 * at most once per interval and once at the end (stage complete). */
typedef void (*FSFileOperationStatusProcPtr)(FSFileOperationRef fileOp, const char *currentItem,
                                             FSFileOperationStage stage, OSStatus error,
                                             CFDictionaryRef statusDictionary, void *info);

/* The new operation has a retain count of one. */
FSFileOperationRef FSFileOperationCreate(CFAllocatorRef allocator);
void FSFileOperationRetain(FSFileOperationRef fileOp);
void FSFileOperationRelease(FSFileOperationRef fileOp);

OSStatus FSFileOperationScheduleWithRunLoop(FSFileOperationRef fileOp, CFRunLoopRef runLoop,
                                            CFStringRef runLoopMode);
OSStatus FSFileOperationUnscheduleFromRunLoop(FSFileOperationRef fileOp, CFRunLoopRef runLoop,
                                              CFStringRef runLoopMode);

/* Each start call needs the operation scheduled and not yet started (else
 * paramErr).  destName may be NULL to keep the source's name.  A refusal of
 * the request (a missing source, a move into itself) is returned here. */
OSStatus FSPathCopyObjectAsync(FSFileOperationRef fileOp, const char *sourcePath,
                               const char *destDirPath, CFStringRef destName, OptionBits flags,
                               FSFileOperationStatusProcPtr callback,
                               CFTimeInterval statusChangeInterval,
                               FSFileOperationClientContext *clientContext);
OSStatus FSPathMoveObjectAsync(FSFileOperationRef fileOp, const char *sourcePath,
                               const char *destDirPath, CFStringRef destName, OptionBits flags,
                               FSFileOperationStatusProcPtr callback,
                               CFTimeInterval statusChangeInterval,
                               FSFileOperationClientContext *clientContext);
OSStatus FSPathMoveObjectToTrashAsync(FSFileOperationRef fileOp, const char *sourcePath,
                                      OptionBits flags, FSFileOperationStatusProcPtr callback,
                                      CFTimeInterval statusChangeInterval,
                                      FSFileOperationClientContext *clientContext);

/* Stops as the Stop button does; the callback then gets the final report
 * with userCanceledErr (S-OPS-903). */
OSStatus FSFileOperationCancel(FSFileOperationRef fileOp);

/* The same information as a callback, at any time (S-OPS-905); each out
 * parameter may be NULL.  currentItem is an autoreleased path string. */
OSStatus FSFileOperationCopyStatus(FSFileOperationRef fileOp, NSString **currentItem,
                                   FSFileOperationStage *stage, OSStatus *error,
                                   CFDictionaryRef *statusDictionary);
