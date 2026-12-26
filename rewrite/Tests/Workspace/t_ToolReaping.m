/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A helper program run on a worker thread (previews, printing) may be
 * collected by another thread's run loop after the worker has ended
 * (S-OPS-708).  TaskReaping.h makes that interleaving happen on every
 * run; the end must raise nothing. */

#import "../TaskReaping.h"
#import "GWExternalTool.h"
#import "Testing.h"

@interface ToolWorker : NSObject
@property (nonatomic, copy) NSString *tool;
@property (atomic) BOOL done;
@property (atomic) BOOL succeeded;
@end

@implementation ToolWorker

- (void)run
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  [[NSThread currentThread] setName:@"ToolWorker"];
  self.succeeded = GWRunTool(self.tool, @[], 30);
  self.done = YES;
  [pool release];
}

- (void)dealloc
{
  [_tool release];
  [super dealloc];
}

@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-708 a helper program collected after its worker ended")
  NSString *tool = GWFindTool(@"true");
  if (tool == nil) {
    SKIP("true is not installed")
  }
  if (!ReapingInstall(@"ToolWorker")) {
    SKIP("this Foundation hands task ends over in another way")
  }
  const NSUInteger runs = 10;
  NSUInteger succeeded = 0;
  NSString *failure = nil;
  for (NSUInteger i = 0; i < runs && failure == nil; i++) {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    ReapingNextRun();
    ToolWorker *worker = [[ToolWorker new] autorelease];
    worker.tool = tool;
    [NSThread detachNewThreadSelector:@selector(run) toTarget:worker withObject:nil];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:60];
    @try {
      /* Until the hand-over came, which is after the worker ended. */
      while ((!worker.done || Interleavings + Timeouts <= i) && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
      }
    }
    @catch (NSException *exception) {
      failure = [[NSString alloc] initWithFormat:@"%@: %@", [exception name], [exception reason]];
    }
    if (worker.succeeded) {
      succeeded++;
    }
    [inner release];
  }
  PASS(failure == nil, "collecting a helper after its worker ended raises nothing (%s)",
       [failure UTF8String]);
  PASS(succeeded == runs || failure != nil, "every run reports success (%lu of %lu)",
       (unsigned long)succeeded, (unsigned long)runs);
  PASS(CollectedElsewhere == runs || failure != nil,
       "every helper was collected by another thread while its worker waited (%lu of %lu)",
       (unsigned long)CollectedElsewhere, (unsigned long)runs);
  PASS(Interleavings == runs || failure != nil,
       "every hand-over came after the worker ended (%lu of %lu)", (unsigned long)Interleavings,
       (unsigned long)runs);
  PASS(Timeouts == 0, "no hold ran into its deadline (%lu)", (unsigned long)Timeouts);
  END_SET("S-OPS-708 a helper program collected after its worker ended")

  [pool release];
  return 0;
}
