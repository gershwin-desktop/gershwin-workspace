/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A submission reads the file system away from the main thread, so a hung
 * volume holds up no one (S-OPS-011): paste into it returns at once. */

#import "OpsTestSupport.h"
#import "Testing.h"

static BOOL LookedOnMain;
static NSTimeInterval Delay;

/* Stands for a volume that answers late. */
@interface SlowQueue : GWOperationQueue
@end

@interface GWOperationQueue (Slow)
- (id)factsForRequest:(GWOperationRequest *)request asksAdministrator:(BOOL)asks;
@end

@implementation SlowQueue
- (id)factsForRequest:(GWOperationRequest *)request asksAdministrator:(BOOL)asks
{
  LookedOnMain = LookedOnMain || [NSThread isMainThread];
  [NSThread sleepForTimeInterval:Delay];
  return [super factsForRequest:request asksAdministrator:asks];
}
@end

static void SpinUntil(BOOL *done)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (!*done && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *source = P(root, @"source");
  NSString *destination = P(root, @"destination");
  [[NSFileManager defaultManager] createDirectoryAtPath:source
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:destination
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"x" writeToFile:P(source, @"a") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWTrash *trash = [[[GWTrash alloc] initWithPath:P(root, @"trash")] autorelease];
  SlowQueue *queue = [[[SlowQueue alloc] initWithTrash:trash] autorelease];
  Delay = 1.0;

  START_SET("S-OPS-011 a submission to a slow volume does not wait")
  {
    __block BOOL done = NO;
    __block NSUInteger count = 0;
    __block NSUInteger submitting = NSNotFound;
    NSDate *start = [NSDate date];
    GWOperationRequest *request = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                               source:source
                                                          destination:destination
                                                                names:@[ @"a" ]];
    [queue addRequests:@[ request ]
              delegate:nil
                  done:^(NSArray *operations, NSError *error) {
                    count = [operations count];
                    submitting = queue.submissions;
                    done = YES;
                  }];
    PASS(-[start timeIntervalSinceNow] < 0.1, "the call returns at once");
    PASS(!done && [[queue operations] count] == 0, "nothing is admitted yet");
    PASS(queue.submissions == 1, "the submission is counted while it is looked at");
    SpinUntil(&done);
    PASS(done && count == 1, "the operation is admitted once the volume answers");
    PASS(!LookedOnMain, "the file system was not read on the main thread");
    /* Admission can serve a caller waiting for the queue to settle: it
     * must see the operations then, not a submission still out. */
    PASS(submitting == 0, "the count ends before the operations are admitted");
  }
  END_SET("S-OPS-011 a submission to a slow volume does not wait")

  START_SET("S-OPS-004 a refusal comes back through the same answer")
  {
    __block BOOL done = NO;
    __block NSInteger code = 0;
    Delay = 0;
    GWOperationRequest *request = [GWOperationRequest requestWithKind:GWOperationKindCopy
                                                               source:source
                                                          destination:P(root, @"missing")
                                                                names:@[ @"a" ]];
    [queue addRequests:@[ request ]
              delegate:nil
                  done:^(NSArray *operations, NSError *error) {
                    code = operations == nil ? [error code] : 0;
                    done = YES;
                  }];
    SpinUntil(&done);
    PASS(code == GWOperationErrorMissingItem, "a missing destination is refused");
  }
  END_SET("S-OPS-004 a refusal comes back through the same answer")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
