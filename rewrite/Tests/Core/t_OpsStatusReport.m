/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-OPS-904, the engine's side: what an operation reports to its observer.
 * The stages only move forward and end complete, a status dictionary with
 * the documented counters goes with every report, reports are spaced by the
 * interval, and the end is told once.  (The FSFileOperation call shape that
 * would carry this to a client is not built yet.) */

#import "OpsTestSupport.h"
#import "Testing.h"

@interface StageRecorder : NSObject <GWOperationDelegate>
@property (nonatomic, retain) NSMutableArray *stages;
@property (nonatomic, retain) NSMutableArray *times;
@property (nonatomic, retain) NSDictionary *finalStatus;
@property (nonatomic) NSUInteger finishes;
@property (nonatomic) GWOperationStage stageAtFinish;
@end

@implementation StageRecorder
@synthesize stages, times, finalStatus, finishes, stageAtFinish;
- (id)init
{
  self = [super init];
  if (self != nil) {
    stages = [NSMutableArray new];
    times = [NSMutableArray new];
  }
  return self;
}
- (void)operationDidStart:(GWOperation *)operation
{
  [stages addObject:@(operation.stage)];
}
- (void)operationDidUpdateProgress:(GWOperation *)operation
{
  [stages addObject:@(operation.stage)];
  [times addObject:@([NSDate timeIntervalSinceReferenceDate])];
}
- (void)operationDidFinish:(GWOperation *)operation
{
  finishes++;
  stageAtFinish = operation.stage;
  self.finalStatus = [operation status];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:src withIntermediateDirectories:YES attributes:nil error:NULL];
  [files createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableArray *names = [NSMutableArray array];
  for (int i = 0; i < 60; i++) {
    NSString *name = [NSString stringWithFormat:@"f%02d", i];
    WriteFile(src, name, 256 * 1024);
    [names addObject:name];
  }

  START_SET("S-OPS-904 stages, counters and the single end of a copy")
  StageRecorder *recorder = [[StageRecorder new] autorelease];
  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, names, recorder);
  PASS(op != nil && OpEnded(op), "the copy ran to its end");
  BOOL forward = YES;
  NSInteger last = -1;
  for (NSNumber *stage in recorder.stages) {
    if ([stage integerValue] < last) {
      forward = NO;
    }
    last = [stage integerValue];
  }
  PASS(forward, "the stages reported only move forward");
  PASS(recorder.finishes == 1 && recorder.stageAtFinish == GWOperationStageComplete,
       "the end is told once, with the stage complete");
  NSDictionary *status = recorder.finalStatus;
  PASS([[status objectForKey:GWOperationTotalObjectsKey] unsignedLongLongValue] == 60 &&
           [[status objectForKey:GWOperationObjectsCompleteKey] unsignedLongLongValue] == 60 &&
           [[status objectForKey:GWOperationObjectsRemainingKey] unsignedLongLongValue] == 0,
       "the final status counts the 60 objects");
  PASS([status objectForKey:GWOperationTotalBytesKey] != nil &&
           [status objectForKey:GWOperationBytesCompleteKey] != nil &&
           [status objectForKey:GWOperationBytesRemainingKey] != nil &&
           [status objectForKey:GWOperationThroughputKey] != nil,
       "and carries the byte counters and the throughput");
  BOOL spaced = YES;
  for (NSUInteger i = 1; i < [recorder.times count]; i++) {
    if ([[recorder.times objectAtIndex:i] doubleValue] -
            [[recorder.times objectAtIndex:i - 1] doubleValue] <
        0.05) {
      spaced = NO;
    }
  }
  PASS(spaced, "progress reports are spaced by the interval");
  END_SET("S-OPS-904 stages, counters and the single end of a copy")

  RemoveFolder(root);
  [pool drain];
  return 0;
}
