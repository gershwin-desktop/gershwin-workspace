/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A tool an archive operation runs may be collected by another thread's
 * run loop after the operation's thread has ended (S-OPS-708).  GNUstep
 * then hands the termination notice to the thread that launched the
 * task: it checks that the thread still runs and then queues the notice
 * on it, and when the thread ends between the two the collecting thread
 * gets an exception.  TaskReaping.h makes that interleaving happen on
 * every run. */

#import "../TaskReaping.h"
#import "GWArchiving.h"
#import "OpsTestSupport.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];

  START_SET("S-OPS-708 a tool collected after its operation's thread ended")
  NSString *gz = P(root, @"gz");
  MakeFolder(root, @"gz");
  WriteText(P(gz, @"notes.txt"), @"compressed");
  if (RunShell([NSString stringWithFormat:@"cd '%@' && gzip notes.txt", gz]) != 0) {
    SKIP("gzip is not installed")
  }
  if (!ReapingInstall(@"GWOperation")) {
    SKIP("this Foundation hands task ends over in another way")
  }
  const NSUInteger runs = 10;
  NSUInteger extracted = 0;
  NSString *failure = nil;
  for (NSUInteger i = 0; i < runs && failure == nil; i++) {
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    ReapingNextRun();
    @try {
      GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindExtract
                                                                       source:gz
                                                                  destination:gz
                                                                        names:@[ @"notes.txt.gz" ]]
                                 delegate:delegate
                                    error:NULL];
      SpinUntilDone(@[ op ], 120);
      if (op.state == GWOperationStateDone) {
        extracted++;
      }
    }
    @catch (NSException *exception) {
      failure = [[NSString alloc] initWithFormat:@"%@: %@", [exception name], [exception reason]];
    }
    [inner release];
  }
  PASS(failure == nil, "collecting a tool after its operation's thread ended raises nothing (%s)",
       [failure UTF8String]);
  PASS(extracted == runs || failure != nil, "every extraction ends done (%lu of %lu)",
       (unsigned long)extracted, (unsigned long)runs);
  PASS(CollectedElsewhere == runs,
       "every tool was collected by another thread while its operation's thread waited "
       "(%lu of %lu)",
       (unsigned long)CollectedElsewhere, (unsigned long)runs);
  PASS(Interleavings == runs || failure != nil,
       "every hand-over came after the operation's thread ended (%lu of %lu)",
       (unsigned long)Interleavings, (unsigned long)runs);
  PASS(Timeouts == 0, "no hold ran into its deadline (%lu)", (unsigned long)Timeouts);
  END_SET("S-OPS-708 a tool collected after its operation's thread ended")

  [pool release];
  return 0;
}
