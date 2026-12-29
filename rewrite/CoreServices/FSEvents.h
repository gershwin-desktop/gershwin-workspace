/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change events stream, with the names, types and documented behaviour
 * of the 10.5 public API.  Scope of this implementation:
 *
 *  - events carry the path of the directory in which something changed
 *    (the per-file flags of later releases are not defined);
 *  - sinceWhen is accepted but only kFSEventStreamEventIdSinceNow is
 *    honoured: no history is kept, so nothing is replayed;
 *  - kFSEventStreamCreateFlagIgnoreSelf is accepted and has no effect;
 *  - the callback runs on the thread of the scheduled run loop;
 *  - a stream is not thread safe; use it from the thread that created it.
 */

#import "GWCFTypes.h"

typedef struct __FSEventStream *FSEventStreamRef;
typedef const struct __FSEventStream *ConstFSEventStreamRef;

typedef UInt64 FSEventStreamEventId;
typedef UInt32 FSEventStreamCreateFlags;
typedef UInt32 FSEventStreamEventFlags;

#define kFSEventStreamEventIdSinceNow 0xFFFFFFFFFFFFFFFFULL

enum {
  kFSEventStreamCreateFlagNone = 0x00000000,
  kFSEventStreamCreateFlagUseCFTypes = 0x00000001,
  kFSEventStreamCreateFlagNoDefer = 0x00000002,
  kFSEventStreamCreateFlagWatchRoot = 0x00000004,
  kFSEventStreamCreateFlagIgnoreSelf = 0x00000008,
  /* Events name the entry that changed, with one of the item flags below,
   * where the system's service tells (inotify does); elsewhere they name
   * the folder as without the flag. */
  kFSEventStreamCreateFlagFileEvents = 0x00000010
};

enum {
  kFSEventStreamEventFlagNone = 0x00000000,
  kFSEventStreamEventFlagMustScanSubDirs = 0x00000001,
  kFSEventStreamEventFlagUserDropped = 0x00000002,
  kFSEventStreamEventFlagKernelDropped = 0x00000004,
  kFSEventStreamEventFlagEventIdsWrapped = 0x00000008,
  kFSEventStreamEventFlagHistoryDone = 0x00000010,
  kFSEventStreamEventFlagRootChanged = 0x00000020,
  kFSEventStreamEventFlagMount = 0x00000040,
  kFSEventStreamEventFlagUnmount = 0x00000080,
  kFSEventStreamEventFlagItemCreated = 0x00000100,
  kFSEventStreamEventFlagItemRemoved = 0x00000200,
  kFSEventStreamEventFlagItemInodeMetaMod = 0x00000400,
  kFSEventStreamEventFlagItemRenamed = 0x00000800,
  kFSEventStreamEventFlagItemModified = 0x00001000
};

/* eventPaths is a CFArrayRef of strings when the stream was created with
 * kFSEventStreamCreateFlagUseCFTypes, otherwise a char ** of numEvents
 * C strings.  Both live only for the duration of the call. */
typedef void (*FSEventStreamCallback)(ConstFSEventStreamRef streamRef, void *clientCallBackInfo,
                                      size_t numEvents, void *eventPaths,
                                      const FSEventStreamEventFlags eventFlags[],
                                      const FSEventStreamEventId eventIds[]);

typedef struct FSEventStreamContext {
  CFIndex version;
  void *info;
  CFAllocatorRetainCallBack retain;
  CFAllocatorReleaseCallBack release;
  CFAllocatorCopyDescriptionCallBack copyDescription;
} FSEventStreamContext;

/* The new stream has a retain count of one.  Returns NULL when the paths
 * are not a non-empty array of strings. */
FSEventStreamRef FSEventStreamCreate(CFAllocatorRef allocator, FSEventStreamCallback callback,
                                     FSEventStreamContext *context, CFArrayRef pathsToWatch,
                                     FSEventStreamEventId sinceWhen, CFTimeInterval latency,
                                     FSEventStreamCreateFlags flags);

void FSEventStreamRetain(FSEventStreamRef streamRef);
void FSEventStreamRelease(FSEventStreamRef streamRef);

void FSEventStreamScheduleWithRunLoop(FSEventStreamRef streamRef, CFRunLoopRef runLoop,
                                      CFStringRef runLoopMode);
void FSEventStreamUnscheduleFromRunLoop(FSEventStreamRef streamRef, CFRunLoopRef runLoop,
                                        CFStringRef runLoopMode);

/* Start returns false when the stream is not scheduled on a run loop or the
 * system cannot watch one of the paths. */
Boolean FSEventStreamStart(FSEventStreamRef streamRef);
void FSEventStreamStop(FSEventStreamRef streamRef);
void FSEventStreamInvalidate(FSEventStreamRef streamRef);

/* Delivers what has happened so far at once, without waiting for the
 * latency to pass. */
void FSEventStreamFlushSync(FSEventStreamRef streamRef);
FSEventStreamEventId FSEventStreamFlushAsync(FSEventStreamRef streamRef);

FSEventStreamEventId FSEventStreamGetLatestEventId(ConstFSEventStreamRef streamRef);
CFArrayRef FSEventStreamCopyPathsBeingWatched(ConstFSEventStreamRef streamRef);
FSEventStreamEventId FSEventsGetCurrentEventId(void);
