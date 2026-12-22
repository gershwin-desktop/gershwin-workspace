/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-901 to S-OPS-904: the FSFileOperation calls, written from their
 * documented behaviour: copy, cancel, an error, run-loop delivery and the
 * final report. */

#import "FSFileOperation.h"
#import "GWOperationQueue.h"
#import "GWTrash.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

typedef struct {
  int calls;
  int finals;
  BOOL onMainThread;
  BOOL stagesForward;
  FSFileOperationStage lastStage;
  OSStatus finalError;
  NSDictionary *finalStatus;
} Seen;

static void Callback(FSFileOperationRef op, const char *item, FSFileOperationStage stage,
                     OSStatus error, CFDictionaryRef status, void *info)
{
  Seen *seen = info;
  seen->calls++;
  seen->onMainThread = [NSThread isMainThread];
  seen->stagesForward = seen->stagesForward && stage >= seen->lastStage;
  seen->lastStage = stage;
  if (stage == kFSOperationStageComplete) {
    seen->finals++;
    seen->finalError = error;
    seen->finalStatus = [status retain];
  }
}

static Seen RunOp(OSStatus (^start)(FSFileOperationRef, FSFileOperationClientContext *),
                  OSStatus *startStatus, BOOL cancel)
{
  Seen seen = { 0, 0, NO, YES, kFSOperationStageUndefined, 0, nil };
  FSFileOperationClientContext ctx = { 0, &seen, NULL, NULL, NULL };
  FSFileOperationRef op = FSFileOperationCreate(NULL);
  FSFileOperationScheduleWithRunLoop(op, [NSRunLoop currentRunLoop], NSDefaultRunLoopMode);
  *startStatus = start(op, &ctx);
  if (cancel && *startStatus == noErr) {
    FSFileOperationCancel(op);
  }
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:15];
  while (*startStatus == noErr && seen.finals == 0 && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  FSFileOperationRelease(op);
  return seen;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsop-%d", getpid()]];
  NSString *src = [root stringByAppendingPathComponent:@"src"];
  NSString *dst = [root stringByAppendingPathComponent:@"dst"];
  [files createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
  [files createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];
  NSData *blob = [NSMutableData dataWithLength:256 * 1024];
  for (int i = 0; i < 3; i++) {
    [blob writeToFile:[src stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", i]]
           atomically:NO];
  }
  const char *csrc = [src fileSystemRepresentation];
  const char *cdst = [dst fileSystemRepresentation];

  OSStatus start;
  START_SET("S-OPS-901 S-OPS-902 S-OPS-904 copy of a folder with files")
  Seen seen = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathCopyObjectAsync(op, csrc, cdst, NULL, kFSFileOperationDefaultOptions, Callback,
                                     0.0, ctx);
      },
      &start, NO);
  PASS(start == noErr && seen.finals == 1, "started, and the end was reported once");
  PASS(seen.finalError == noErr && seen.lastStage == kFSOperationStageComplete,
       "no error, final stage complete");
  PASS(seen.onMainThread && seen.stagesForward, "reported on the run loop, stages only forward");
  PASS([files fileExistsAtPath:[dst stringByAppendingPathComponent:@"src/f2"]],
       "the files were copied");
  PASS([[seen.finalStatus objectForKey:kFSOperationObjectsCompleteKey] integerValue] >= 3 &&
           [[seen.finalStatus objectForKey:kFSOperationBytesCompleteKey] longLongValue] ==
               3 * 256 * 1024,
       "the status dictionary has the documented counters");
  END_SET("S-OPS-901 S-OPS-902 S-OPS-904 copy of a folder with files")

  START_SET("S-OPS-902 the new name")
  Seen named = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathCopyObjectAsync(op, csrc, cdst, @"renamed", kFSFileOperationDefaultOptions,
                                     Callback, 0.0, ctx);
      },
      &start, NO);
  PASS(named.finals == 1 &&
           [files fileExistsAtPath:[dst stringByAppendingPathComponent:@"renamed/f0"]],
       "the copy has the given name");
  END_SET("S-OPS-902 the new name")

  START_SET("S-OPS-906 S-OPS-904 an existing target without overwrite is an error")
  Seen clash = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathCopyObjectAsync(op, csrc, cdst, NULL, kFSFileOperationDefaultOptions, Callback,
                                     0.0, ctx);
      },
      &start, NO);
  PASS(clash.finals == 1 && clash.finalError == dupFNErr, "the final report says it exists");
  END_SET("S-OPS-906 S-OPS-904 an existing target without overwrite is an error")

  START_SET("S-OPS-901 a missing source is refused at the start")
  const char *missing = [[root stringByAppendingPathComponent:@"none"] fileSystemRepresentation];
  RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathCopyObjectAsync(op, missing, cdst, NULL, 0, Callback, 0.0, ctx);
      },
      &start, NO);
  PASS(start == fnfErr, "fnfErr");
  END_SET("S-OPS-901 a missing source is refused at the start")

  START_SET("S-OPS-902 a move takes the item away and gives it the new name")
  NSString *moving = [root stringByAppendingPathComponent:@"moving.txt"];
  [blob writeToFile:moving atomically:NO];
  const char *cmoving = [moving fileSystemRepresentation];
  Seen moved = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathMoveObjectAsync(op, cmoving, cdst, @"moved.txt",
                                     kFSFileOperationDefaultOptions, Callback, 0.0, ctx);
      },
      &start, NO);
  PASS(start == noErr && moved.finals == 1 && moved.finalError == noErr,
       "started, and ended once without an error");
  PASS(![files fileExistsAtPath:moving] &&
           [files fileExistsAtPath:[dst stringByAppendingPathComponent:@"moved.txt"]],
       "the item is in the destination under the new name, and gone from its folder");
  END_SET("S-OPS-902 a move takes the item away and gives it the new name")

  START_SET("S-OPS-902 moving to the Trash records where the item came from")
  /* The calls use the user's Trash (S-OPS-401); a name of this run only, so
   * nothing the user has there is touched, and it is taken out again. */
  GWTrash *trash = [[GWOperationQueue sharedQueue] trash];
  NSString *trashName = [NSString stringWithFormat:@"fsop-trash-%d.txt", getpid()];
  NSString *trashed = [root stringByAppendingPathComponent:trashName];
  [blob writeToFile:trashed atomically:NO];
  const char *ctrashed = [trashed fileSystemRepresentation];
  Seen binned = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathMoveObjectToTrashAsync(op, ctrashed, kFSFileOperationDefaultOptions, Callback,
                                            0.0, ctx);
      },
      &start, NO);
  PASS(start == noErr && binned.finals == 1 && binned.finalError == noErr,
       "started, and ended once without an error");
  PASS(![files fileExistsAtPath:trashed] &&
           [files fileExistsAtPath:[trash.path stringByAppendingPathComponent:trashName]],
       "the item is in the Trash under its own name");
  PASS_EQUAL([trash originalPathForName:trashName], trashed, "and the Trash knows its origin")
  [files removeItemAtPath:[trash.path stringByAppendingPathComponent:trashName] error:NULL];
  [trash pruneOrigins];
  END_SET("S-OPS-902 moving to the Trash records where the item came from")

  START_SET("S-OPS-901 a start without a scheduled run loop is refused")
  FSFileOperationRef bare = FSFileOperationCreate(NULL);
  PASS(FSPathCopyObjectAsync(bare, csrc, cdst, NULL, 0, Callback, 0.0, NULL) == paramErr,
       "paramErr");
  FSFileOperationRelease(bare);
  END_SET("S-OPS-901 a start without a scheduled run loop is refused")

  START_SET("S-OPS-903 cancel ends the operation with the cancelled error")
  NSString *big = [root stringByAppendingPathComponent:@"big"];
  [files createDirectoryAtPath:big withIntermediateDirectories:YES attributes:nil error:NULL];
  for (int i = 0; i < 1000; i++) {
    [blob writeToFile:[big stringByAppendingPathComponent:[NSString stringWithFormat:@"f%04d", i]]
           atomically:NO];
  }
  const char *cbig = [big fileSystemRepresentation];
  Seen cancelled = RunOp(
      ^OSStatus(FSFileOperationRef op, FSFileOperationClientContext *ctx) {
        return FSPathCopyObjectAsync(op, cbig, cdst, @"bigcopy", 0, Callback, 0.0, ctx);
      },
      &start, YES);
  PASS(cancelled.finals == 1 && cancelled.finalError == userCanceledErr &&
           cancelled.lastStage == kFSOperationStageComplete,
       "final report: complete stage, user-cancelled error");
  END_SET("S-OPS-903 cancel ends the operation with the cancelled error")

  START_SET("S-OPS-904 a report still waiting at the end is not a second end")
  /* A short operation can end before the loop has delivered its start
   * report; that report must not arrive as a second end. */
  enum { Runs = 100 };
  Seen late[Runs];
  FSFileOperationClientContext lateContext[Runs];
  const char *lateSource = [[src stringByAppendingPathComponent:@"f0"] fileSystemRepresentation];
  int heardOnce = 0;
  for (int run = 0; run < Runs; run++) {
    late[run] = (Seen){ 0, 0, NO, YES, kFSOperationStageUndefined, 0, nil };
    lateContext[run] = (FSFileOperationClientContext){ 0, &late[run], NULL, NULL, NULL };
    FSFileOperationRef lateOp = FSFileOperationCreate(NULL);
    FSFileOperationScheduleWithRunLoop(lateOp, [NSRunLoop currentRunLoop], NSDefaultRunLoopMode);
    NSString *name = [NSString stringWithFormat:@"late%d", run];
    if (FSPathCopyObjectAsync(lateOp, lateSource, cdst, name, 0, Callback, 0.0,
                              &lateContext[run]) == noErr) {
      NSDate *until = [NSDate dateWithTimeIntervalSinceNow:15];
      while (late[run].finals == 0 && [until timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
      }
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    FSFileOperationRelease(lateOp);
    heardOnce += late[run].finals == 1 ? 1 : 0;
  }
  PASS(heardOnce == Runs, "the complete stage is heard once by every operation");
  END_SET("S-OPS-904 a report still waiting at the end is not a second end")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
